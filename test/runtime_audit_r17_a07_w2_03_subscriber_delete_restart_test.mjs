import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import test from 'node:test';
import pg from 'pg';

const databaseUrl = String(process.env.R17_TEST_DATABASE_URL || '').trim();

function scopedDatabaseUrl(schema) {
  const url = new URL(databaseUrl);
  url.searchParams.set('options', `-c search_path=${schema}`);
  return url.toString();
}

test('subscriber deletion remains absent when a fresh process reopens the database', {
  skip: databaseUrl ? false : 'set R17_TEST_DATABASE_URL to a dedicated disposable Postgres database',
}, async () => {
  const schema = `r17_a07_w2_03_${randomBytes(6).toString('hex')}`;
  const adminPool = new pg.Pool({ connectionString: databaseUrl });
  let routePool;

  try {
    await adminPool.query(`create schema "${schema}"`);
    const scopedUrl = scopedDatabaseUrl(schema);
    process.env.DATABASE_URL = scopedUrl;
    process.env.ADMIN_JWT_SECRET = 'audit-admin-signing-secret';
    routePool = new pg.Pool({ connectionString: scopedUrl });
    await routePool.query(`
      create table app_accounts (
        id text primary key,
        namespace_slug text not null default '',
        account_type text not null default 'store_owner',
        username text not null default '',
        full_name text not null default '',
        status text not null default 'active',
        created_at timestamptz not null default now(),
        updated_at timestamptz not null default now()
      );
      create table app_stores (
        id text primary key,
        owner_account_id text not null,
        slug text not null,
        name text not null,
        status text not null default 'active',
        updated_at timestamptz not null default now()
      );
      create table app_subscriptions (
        id text primary key,
        store_id text not null,
        direct_sync_enabled boolean not null default false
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
      create table bootstrap_snapshot_sections (store_id text not null);
      create table bootstrap_snapshot_jobs (store_id text not null);
      create table device_pairing_codes (store_id text not null);
      create table host_transfer_requests (store_id text not null);
      create table store_devices (store_id text not null);
      create table store_host_heartbeats (store_id text not null);
      create table store_recovery_keys (store_id text not null);
      create table unified_snapshot_chunks (store_id text not null);
    `);
    await routePool.query(
      `insert into auth_sessions (id, account_id, expires_at) values ($1, $2, now() + interval '5 minutes')`,
      ['audit-platform-session', 'audit-platform-admin'],
    );
    await routePool.query(
      `insert into app_accounts (id, namespace_slug, account_type) values ($1, 'ventio', 'platform_admin'), ($2, 'audit-store', 'store_owner')`,
      ['audit-platform-admin', 'audit-subscriber-target'],
    );
    await routePool.query(
      `insert into app_stores (id, owner_account_id, slug, name) values ($1, $2, $3, $4)`,
      ['audit-subscriber-store', 'audit-subscriber-target', 'audit-store', 'Audit Store'],
    );
    for (const table of [
      'bootstrap_snapshot_sections', 'bootstrap_snapshot_jobs', 'device_pairing_codes',
      'host_transfer_requests', 'store_devices', 'store_host_heartbeats',
      'store_recovery_keys', 'unified_snapshot_chunks',
    ]) {
      await routePool.query(`insert into ${table} (store_id) values ($1)`, ['audit-subscriber-store']);
    }

    const deletion = spawnSync(process.execPath, ['--input-type=module', '-e', `
      import { createHmac } from 'node:crypto';
      import { default as handler } from './server_api/admin/subscribers.js';
      const payload = Buffer.from(JSON.stringify({
        type: 'platform_admin', namespace: 'ventio',
        exp: Math.floor(Date.now() / 1000) + 300,
        sessionId: 'audit-platform-session', accountId: 'audit-platform-admin',
      })).toString('base64url');
      const signature = createHmac('sha256', process.env.ADMIN_JWT_SECRET).update(payload).digest('base64url');
      const response = {
        statusCode: 0, body: null,
        status(code) { this.statusCode = code; return this; },
        json(body) { this.body = body; return this; },
        setHeader() {},
      };
      await handler({
        method: 'DELETE',
        headers: { authorization: 'Bearer ' + payload + '.' + signature },
        body: { accountId: 'audit-subscriber-target' },
      }, response);
      process.stdout.write(JSON.stringify({ statusCode: response.statusCode, ok: response.body?.ok }) + '\\n');
      process.exit(0);
    `], {
      encoding: 'utf8',
      env: { ...process.env, DATABASE_URL: scopedUrl, ADMIN_JWT_SECRET: 'audit-admin-signing-secret' },
    });
    assert.equal(deletion.status, 0, deletion.stderr);
    assert.deepEqual(JSON.parse(deletion.stdout), { statusCode: 200, ok: true });

    const reopened = spawnSync(process.execPath, ['--input-type=module', '-e', `
      import pg from 'pg';
      const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL });
      try {
        const result = await pool.query('select count(*)::int as count from app_accounts where id = $1', ['audit-subscriber-target']);
        process.stdout.write(JSON.stringify(result.rows[0]));
      } finally {
        await pool.end();
      }
    `], {
      encoding: 'utf8',
      env: { ...process.env, DATABASE_URL: scopedUrl },
    });
    assert.equal(reopened.status, 0, reopened.stderr);
    assert.deepEqual(JSON.parse(reopened.stdout), { count: 0 });
  } finally {
    if (routePool) await routePool.end();
    await adminPool.query(`drop schema if exists "${schema}" cascade`);
    await adminPool.end();
  }
});
