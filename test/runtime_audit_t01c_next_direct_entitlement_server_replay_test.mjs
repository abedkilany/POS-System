import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import test from 'node:test';
import pg from 'pg';

const databaseUrl = String(
  process.env.R18_TEST_DATABASE_URL || process.env.R17_TEST_DATABASE_URL || '',
).trim();

function scopedDatabaseUrl(schema) {
  const url = new URL(databaseUrl);
  url.searchParams.set('options', `-c search_path=${schema}`);
  return url.toString();
}

function invokeHandler(scopedUrl, mode, body) {
  const script = `
    import { default as handler } from './server_api/auth/session.js';
    import { sql } from './server_api/_db.js';
    const body = ${JSON.stringify(body)};
    function recorder() {
      return {
        statusCode: 0, body: null,
        status(code) { this.statusCode = code; return this; },
        json(value) { this.body = value; return this; },
        setHeader() {},
      };
    }
    async function call(payload) {
      const response = recorder();
      await handler({ method: 'POST', headers: {}, body: payload }, response);
      return { statusCode: response.statusCode, body: response.body };
    }
    if (${JSON.stringify(mode)} === 'initial') {
      const [first, concurrent] = await Promise.all([call(body), call(body)]);
      const afterLostResponse = await call(body);
      const changedPayload = await call({ ...body, refreshToken: 'other-refresh-token' });
      const changedScope = await call({ ...body, branchId: 'BR-OTHER' });
      process.stdout.write(JSON.stringify({ first, concurrent, afterLostResponse, changedPayload, changedScope }));
    } else {
      const replay = await call(body);
      process.stdout.write(JSON.stringify({ replay }));
    }
    process.exit(0);
  `;
  const result = spawnSync(process.execPath, ['--input-type=module', '-e', script], {
    encoding: 'utf8',
    env: {
      ...process.env,
      DATABASE_URL: scopedUrl,
      ACCOUNT_JWT_SECRET: 'audit-account-signing-secret',
      ADMIN_JWT_SECRET: 'audit-admin-signing-secret',
    },
  });
  assert.equal(result.status, 0, result.stderr);
  return JSON.parse(result.stdout);
}

test('AUX-078 refresh replay rotates once, protects receipt, and rechecks scope and expiry', {
  skip: databaseUrl
    ? false
    : 'set R18_TEST_DATABASE_URL to a dedicated disposable Postgres database',
}, async () => {
  const schema = `t01c_entitlement_${randomBytes(6).toString('hex')}`;
  const adminPool = new pg.Pool({ connectionString: databaseUrl });
  let scopedPool;

  try {
    await adminPool.query(`create schema "${schema}"`);
    const scopedUrl = scopedDatabaseUrl(schema);
    scopedPool = new pg.Pool({ connectionString: scopedUrl });
    await scopedPool.query(`
      create table app_accounts (
        id text primary key,
        username text not null,
        namespace_slug text not null,
        account_type text not null default 'store_owner',
        status text not null default 'active'
      );
      create table app_stores (
        id text primary key,
        owner_account_id text not null,
        branch_id text not null,
        slug text not null,
        name text not null,
        status text not null default 'active'
      );
      create table app_subscriptions (
        id text primary key,
        store_id text not null,
        status text not null,
        trial_ends_at timestamptz,
        devices_limit integer,
        direct_sync_enabled boolean not null default false
      );
      create table auth_sessions (
        id text primary key,
        account_id text not null,
        refresh_token_hash text not null unique,
        expires_at timestamptz not null,
        revoked_at timestamptz,
        created_at timestamptz not null default now(),
        last_used_at timestamptz
      );
    `);
    await scopedPool.query(
      `insert into app_accounts (id, username, namespace_slug) values ($1, $2, $3)`,
      ['audit-entitlement-account', 'owner', 'audit-store'],
    );
    await scopedPool.query(
      `insert into app_stores (id, owner_account_id, branch_id, slug, name) values ($1, $2, $3, $4, $5)`,
      ['ST-AUDIT', 'audit-entitlement-account', 'BR-AUDIT', 'audit-store', 'Audit Store'],
    );
    await scopedPool.query(
      `insert into app_subscriptions (id, store_id, status, devices_limit, direct_sync_enabled) values ($1, $2, 'active', 4, true)`,
      ['sub-audit', 'ST-AUDIT'],
    );
    const oldRefreshToken = 'audit-original-refresh-token';
    await scopedPool.query(
      `insert into auth_sessions (id, account_id, refresh_token_hash, expires_at) values ($1, $2, $3, now() + interval '1 day')`,
      [
        'ses-original',
        'audit-entitlement-account',
        createHash('sha256').update(oldRefreshToken).digest('hex'),
      ],
    );

    const body = {
      requestId: 'audit-refresh-intent-1',
      refreshToken: oldRefreshToken,
      accountId: 'audit-entitlement-account',
      storeId: 'ST-AUDIT',
      branchId: 'BR-AUDIT',
    };
    const result = invokeHandler(scopedUrl, 'initial', body);
    assert.equal(result.first.statusCode, 200);
    assert.equal(result.concurrent.statusCode, 200);
    assert.equal(result.afterLostResponse.statusCode, 200);
    assert.equal(result.first.body.refreshToken, result.concurrent.body.refreshToken);
    assert.equal(result.first.body.refreshToken, result.afterLostResponse.body.refreshToken);
    assert.equal(result.first.body.accountToken, result.afterLostResponse.body.accountToken);
    assert.equal(result.first.body.directSyncEnabled, true);
    assert.equal(result.changedPayload.statusCode, 409);
    assert.equal(result.changedScope.statusCode, 403);

    const active = await scopedPool.query(
      `select id from auth_sessions where account_id = $1 and revoked_at is null and expires_at > now()`,
      ['audit-entitlement-account'],
    );
    assert.equal(active.rows.length, 1, 'concurrent retries leave one active rotated session');
    const receipts = await scopedPool.query(
      `select request_fingerprint, result_session_id, encrypted_result, expires_at from auth_session_refresh_receipts where request_id_hash = $1`,
      [createHash('sha256').update(body.requestId).digest('hex')],
    );
    assert.equal(receipts.rows.length, 1);
    assert.equal(receipts.rows[0].result_session_id, active.rows[0].id);
    assert.equal(receipts.rows[0].request_fingerprint,
      createHash('sha256').update(oldRefreshToken).digest('hex'));
    assert.equal(receipts.rows[0].encrypted_result.includes(result.first.body.refreshToken), false);
    assert.equal(receipts.rows[0].encrypted_result.includes(result.first.body.accountToken), false);
    const receiptEnvelope = JSON.parse(receipts.rows[0].encrypted_result);
    assert.equal(receiptEnvelope.version, 1);
    assert.equal(receiptEnvelope.operation, 'auth_session_refresh');
    const accessClaims = JSON.parse(
      Buffer.from(result.first.body.accountToken.split('.')[1], 'base64url').toString('utf8'),
    );
    assert.ok(new Date(receipts.rows[0].expires_at).getTime() <= accessClaims.exp * 1000);
    const sessionExpiry = await scopedPool.query(
      `select expires_at from auth_sessions where id = $1`,
      [active.rows[0].id],
    );
    assert.ok(new Date(receipts.rows[0].expires_at) < new Date(sessionExpiry.rows[0].expires_at));

    await scopedPool.query(
      `update app_subscriptions set direct_sync_enabled = false, status = 'paused' where id = $1`,
      ['sub-audit'],
    );
    const revalidated = invokeHandler(scopedUrl, 'revalidate', body).replay;
    assert.equal(revalidated.statusCode, 200);
    assert.equal(revalidated.body.refreshToken, result.first.body.refreshToken);
    assert.equal(revalidated.body.directSyncEnabled, false);
    assert.equal(revalidated.body.subscriptionStatus, 'paused');

    await scopedPool.query(
      `update auth_sessions set expires_at = now() - interval '1 second' where id = $1`,
      [active.rows[0].id],
    );
    const expired = invokeHandler(scopedUrl, 'revalidate', body).replay;
    assert.equal(expired.statusCode, 401, 'receipt replay is denied after result session expiry');
    await scopedPool.query(
      `update auth_sessions set expires_at = now() + interval '1 day' where id = $1`,
      [active.rows[0].id],
    );
    await scopedPool.query(
      `update auth_session_refresh_receipts set expires_at = now() - interval '1 second' where request_id_hash = $1`,
      [createHash('sha256').update(body.requestId).digest('hex')],
    );
    const expiredAccessReceipt = invokeHandler(scopedUrl, 'revalidate', body).replay;
    assert.equal(
      expiredAccessReceipt.statusCode,
      401,
      'a still-active refresh session does not replay an expired access token',
    );
    const stillActive = await scopedPool.query(
      `select id from auth_sessions where account_id = $1 and revoked_at is null and expires_at > now()`,
      ['audit-entitlement-account'],
    );
    assert.equal(stillActive.rows.length, 1);
  } finally {
    if (scopedPool) await scopedPool.end();
    await adminPool.query(`drop schema if exists "${schema}" cascade`);
    await adminPool.end();
  }
});
