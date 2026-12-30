import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import test from 'node:test';
import pg from 'pg';

const databaseUrl = String(process.env.R18_TEST_DATABASE_URL || '').trim();
const accountSecret = 'audit-registration-signing-secret';
const request = {
  requestId: 'audit-sec013-registration-request-01',
  username: 'auditowner',
  password: 'AuditRegistrationPassword123',
  fullName: 'Audit Owner',
  storeName: 'audit-registration-shop',
  trialDays: 14,
};

function scopedDatabaseUrl(schema) {
  const url = new URL(databaseUrl);
  url.searchParams.set('options', `-c search_path=${schema}`);
  return url.toString();
}

function invoke(url, body) {
  const run = spawnSync(process.execPath, ['--input-type=module', '-e', `
    import handler from './server_api/auth/register.js';
    const body = JSON.parse(process.env.AUDIT_SEC013_INPUT);
    const response = {
      code: 0, body: null,
      status(code) { this.code = code; return this; },
      json(value) { this.body = value; return this; },
      setHeader() {},
    };
    await handler({
      method: 'POST',
      headers: { 'x-forwarded-for': '198.51.100.73' },
      body,
    }, response);
    process.stdout.write(JSON.stringify({ code: response.code, body: response.body }));
    process.exit(0);
  `], {
    env: {
      ...process.env,
      DATABASE_URL: url,
      ACCOUNT_JWT_SECRET: accountSecret,
      ADMIN_JWT_SECRET: 'audit-registration-admin-secret',
      AUDIT_SEC013_INPUT: JSON.stringify(body),
    },
    encoding: 'utf8',
  });
  assert.equal(run.status, 0, run.stderr);
  return JSON.parse(run.stdout);
}

test('SEC-013 authority commits one registration receipt and denies changed or revoked replay', {
  skip: databaseUrl
    ? false
    : 'set R18_TEST_DATABASE_URL to a dedicated disposable PostgreSQL database',
}, async () => {
  const schema = `t01c_sec013_${randomBytes(6).toString('hex')}`;
  const adminPool = new pg.Pool({ connectionString: databaseUrl });
  let scopedPool;
  try {
    await adminPool.query(`create schema "${schema}"`);
    const scopedUrl = scopedDatabaseUrl(schema);
    scopedPool = new pg.Pool({ connectionString: scopedUrl });
    await scopedPool.query(`
      create table app_accounts (
        id text primary key, username text not null,
        namespace_slug text not null default '', password_hash text not null,
        full_name text not null default '', account_type text not null default 'store_owner',
        status text not null default 'active', created_at timestamptz not null default now(),
        updated_at timestamptz not null default now()
      );
      create table app_stores (
        id text primary key,
        owner_account_id text not null references app_accounts(id) on delete cascade,
        branch_id text not null default 'BR-MAIN', slug text not null,
        name text not null default 'My Store', status text not null default 'active',
        created_at timestamptz not null default now(), updated_at timestamptz not null default now()
      );
      create table app_subscriptions (
        id text primary key,
        store_id text not null references app_stores(id) on delete cascade,
        plan text not null default 'trial', status text not null default 'trial',
        trial_ends_at timestamptz, devices_limit integer not null default 2,
        direct_sync_enabled boolean not null default false,
        created_at timestamptz not null default now(), updated_at timestamptz not null default now()
      );
      create table auth_sessions (
        id text primary key,
        account_id text not null references app_accounts(id) on delete cascade,
        refresh_token_hash text not null unique, expires_at timestamptz not null,
        revoked_at timestamptz, created_at timestamptz not null default now(),
        last_used_at timestamptz
      );
    `);

    const requestIdHash = createHash('sha256').update(request.requestId).digest('hex');
    const readback = async () => {
      const counts = await scopedPool.query(`
        select (select count(*) from app_accounts) as accounts,
               (select count(*) from app_stores) as stores,
               (select count(*) from app_subscriptions) as subscriptions,
               (select count(*) from auth_registration_receipts) as receipts,
               (select count(*) from auth_sessions) as sessions
      `);
      const receipt = await scopedPool.query(
        `select account_id, store_id, branch_id, result_session_id, protected_response
         from auth_registration_receipts where request_id_hash = $1`,
        [requestIdHash],
      );
      return { counts: counts.rows[0], receipt: receipt.rows[0] };
    };

    // The first route response is treated as lost after the handler commits.
    const lost = invoke(scopedUrl, request);
    assert.equal(lost.code, 201);
    const committed = await readback();
    assert.deepEqual(
      Object.values(committed.counts).map(Number),
      [1, 1, 1, 1, 1],
    );
    assert.ok(committed.receipt);
    assert.equal(committed.receipt.account_id, lost.body.accountId);
    assert.equal(committed.receipt.store_id, lost.body.storeId);
    assert.equal(committed.receipt.branch_id, lost.body.branchId);
    assert.ok(!committed.receipt.protected_response.includes(lost.body.accountToken));
    assert.ok(!committed.receipt.protected_response.includes(lost.body.refreshToken));
    assert.ok(!committed.receipt.protected_response.includes(request.password));

    const replay = invoke(scopedUrl, request);
    assert.equal(replay.code, 200);
    assert.equal(replay.body.accountId, lost.body.accountId);
    assert.equal(replay.body.storeId, lost.body.storeId);
    assert.equal(replay.body.branchId, lost.body.branchId);
    assert.equal(replay.body.accountToken, lost.body.accountToken);
    assert.equal(replay.body.refreshToken, lost.body.refreshToken);
    assert.deepEqual(Object.values((await readback()).counts).map(Number), [1, 1, 1, 1, 1]);

    const changed = invoke(scopedUrl, { ...request, password: 'DifferentAuditPassword456' });
    assert.equal(changed.code, 409);
    assert.equal(changed.body.accountToken || '', '');
    assert.deepEqual(Object.values((await readback()).counts).map(Number), [1, 1, 1, 1, 1]);

    await scopedPool.query(
      'update auth_sessions set revoked_at = now() where id = $1',
      [committed.receipt.result_session_id],
    );
    const revoked = invoke(scopedUrl, request);
    assert.equal(revoked.code, 401);
    assert.match(revoked.body.error, /expired or was revoked/i);
    assert.equal(revoked.body.accountToken || '', '');
    assert.deepEqual(Object.values((await readback()).counts).map(Number), [1, 1, 1, 1, 1]);
  } finally {
    if (scopedPool) await scopedPool.end();
    await adminPool.query(`drop schema if exists "${schema}" cascade`);
    await adminPool.end();
  }
});
