import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import test from 'node:test';
import pg from 'pg';

const databaseUrl = String(process.env.R17_TEST_DATABASE_URL || '').trim();

function scopedDatabaseUrl(schema) {
  const url = new URL(databaseUrl);
  url.searchParams.set('options', `-c search_path=${schema}`);
  return url.toString();
}

test('replayed reset request replaces the prior grant and returns a new code', {
  skip: databaseUrl ? false : 'set R17_TEST_DATABASE_URL to a dedicated disposable Postgres database',
}, async () => {
  const schema = `r17_a07_w2_07_${randomBytes(6).toString('hex')}`;
  const adminPool = new pg.Pool({ connectionString: databaseUrl });
  let scopedPool;

  try {
    await adminPool.query(`create schema "${schema}"`);
    const scopedUrl = scopedDatabaseUrl(schema);
    scopedPool = new pg.Pool({ connectionString: scopedUrl });
    await scopedPool.query(`
      create table app_accounts (
        id text primary key,
        namespace_slug text not null default '',
        account_type text not null default 'store_owner',
        username text not null default ''
      );
      create table app_stores (
        id text primary key,
        owner_account_id text not null,
        slug text not null,
        name text not null
      );
      create table auth_sessions (
        id text primary key,
        account_id text not null,
        refresh_token_hash text not null default '',
        expires_at timestamptz not null,
        revoked_at timestamptz,
        created_at timestamptz not null default now(),
        last_used_at timestamptz
      );
      create table password_reset_grants (
        id text primary key,
        account_id text not null references app_accounts(id) on delete cascade,
        code_hash text not null unique,
        reason text not null default '',
        created_by text not null default '',
        created_at timestamptz not null default now(),
        expires_at timestamptz not null,
        used_at timestamptz
      );
    `);
    await scopedPool.query(
      `insert into auth_sessions (id, account_id, expires_at) values ($1, $2, now() + interval '5 minutes')`,
      ['audit-platform-session', 'audit-platform-admin'],
    );
    await scopedPool.query(
      `insert into app_accounts (id, namespace_slug, account_type, username) values ($1, 'audit-store', 'store_owner', 'audit-owner')`,
      ['audit-reset-target'],
    );

    const replay = spawnSync(process.execPath, ['--input-type=module', '-e', `
      import { createHmac } from 'node:crypto';
      import { default as handler } from './server_api/admin/password-reset.js';
      const payload = Buffer.from(JSON.stringify({
        type: 'platform_admin', namespace: 'ventio',
        exp: Math.floor(Date.now() / 1000) + 300,
        sessionId: 'audit-platform-session', accountId: 'audit-platform-admin',
      })).toString('base64url');
      const signature = createHmac('sha256', process.env.ADMIN_JWT_SECRET).update(payload).digest('base64url');
      const request = {
        method: 'POST',
        headers: { authorization: 'Bearer ' + payload + '.' + signature },
        body: { accountId: 'audit-reset-target', reason: 'same recovery request' },
      };
      const results = [];
      for (let index = 0; index < 2; index += 1) {
        const response = {
          statusCode: 0, body: null,
          status(code) { this.statusCode = code; return this; },
          json(body) { this.body = body; return this; },
          setHeader() {},
        };
        await handler(request, response);
        results.push({ statusCode: response.statusCode, ok: response.body?.ok, resetCode: response.body?.resetCode });
      }
      process.stdout.write(JSON.stringify(results) + '\\n');
      process.exit(0);
    `], {
      encoding: 'utf8',
      env: { ...process.env, DATABASE_URL: scopedUrl, ADMIN_JWT_SECRET: 'audit-admin-signing-secret' },
    });
    assert.equal(replay.status, 0, replay.stderr);
    const results = JSON.parse(replay.stdout);
    assert.equal(results.length, 2);
    assert.ok(results.every((result) => result.statusCode === 200 && result.ok === true));
    assert.notEqual(results[0].resetCode, results[1].resetCode);

    const grants = await scopedPool.query(
      `select code_hash, reason, used_at from password_reset_grants where account_id = $1`,
      ['audit-reset-target'],
    );
    assert.equal(grants.rows.length, 2);
    const firstHash = createHash('sha256').update(results[0].resetCode).digest('hex');
    const secondHash = createHash('sha256').update(results[1].resetCode).digest('hex');
    const firstGrant = grants.rows.find((grant) => grant.code_hash === firstHash);
    const secondGrant = grants.rows.find((grant) => grant.code_hash === secondHash);
    assert.ok(firstGrant);
    assert.ok(secondGrant);
    assert.equal(firstGrant.reason, 'same recovery request');
    assert.equal(secondGrant.reason, 'same recovery request');
    assert.notEqual(firstGrant.used_at, null);
    assert.equal(secondGrant.used_at, null);
  } finally {
    if (scopedPool) await scopedPool.end();
    await adminPool.query(`drop schema if exists "${schema}" cascade`);
    await adminPool.end();
  }
});
