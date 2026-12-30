import assert from 'node:assert/strict';
import { createHmac, randomBytes } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import test from 'node:test';
import pg from 'pg';

// This authored witness remains NOT_RUN unless a dedicated disposable database
// is explicitly supplied. Each route invocation uses a fresh Node process and
// the app-owned schema is dropped in finally.
const databaseUrl = String(
  process.env.R18_TEST_DATABASE_URL || process.env.R17_TEST_DATABASE_URL || '',
).trim();

function scopedDatabaseUrl(schema) {
  const url = new URL(databaseUrl);
  url.searchParams.set('options', `-c search_path=${schema}`);
  return url.toString();
}

function adminToken() {
  const payload = Buffer.from(JSON.stringify({
    type: 'platform_admin',
    namespace: 'ventio',
    exp: Math.floor(Date.now() / 1000) + 300,
    sessionId: 't01c-subscriber-receipt-session',
    accountId: 't01c-subscriber-receipt-admin',
  })).toString('base64url');
  const signature = createHmac('sha256', 't01c-subscriber-receipt-secret')
    .update(payload)
    .digest('base64url');
  return `${payload}.${signature}`;
}

function invokePatch(scopedUrl, body) {
  const token = adminToken();
  const script = `
    import { default as handler } from './server_api/admin/subscribers.js';
    const response = {
      statusCode: 0, body: null,
      status(code) { this.statusCode = code; return this; },
      json(value) { this.body = value; return this; },
      setHeader() {},
    };
    await handler({
      method: 'PATCH',
      headers: { authorization: 'Bearer ' + ${JSON.stringify(token)} },
      body: ${JSON.stringify(body)},
    }, response);
    process.stdout.write(JSON.stringify({ statusCode: response.statusCode, body: response.body }));
    process.exit(0);
  `;
  const result = spawnSync(process.execPath, ['--input-type=module', '-e', script], {
    encoding: 'utf8',
    env: {
      ...process.env,
      DATABASE_URL: scopedUrl,
      ADMIN_JWT_SECRET: 't01c-subscriber-receipt-secret',
    },
  });
  assert.equal(result.status, 0, result.stderr);
  return JSON.parse(result.stdout);
}

function editBody(requestId, fullName = 'A06 committed owner edit') {
  return {
    requestId,
    accountId: 't01c-subscriber-receipt-target',
    username: 'audit-owner',
    fullName,
    storeName: 'Audit Subscriber Store',
    storeSlug: 'audit-subscriber-store',
    accountStatus: 'active',
    storeStatus: 'active',
    plan: 'pro',
    subscriptionStatus: 'active',
    devicesLimit: 4,
    directSyncEnabled: true,
    trialEndsAt: '',
  };
}

test('AUX-021 receipt replay survives process reopen and late failure rolls back', {
  skip: databaseUrl
    ? false
    : 'set R18_TEST_DATABASE_URL to a dedicated disposable Postgres database',
}, async () => {
  const schema = `t01c_subscriber_receipt_${randomBytes(6).toString('hex')}`;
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
        username text not null default '',
        full_name text not null default '',
        status text not null default 'active',
        created_at timestamptz not null default now(),
        updated_at timestamptz not null default now()
      );
      create table app_stores (
        id text primary key,
        owner_account_id text not null references app_accounts(id),
        slug text not null unique,
        name text not null,
        status text not null default 'active',
        updated_at timestamptz not null default now()
      );
      create table app_subscriptions (
        id text primary key,
        store_id text not null references app_stores(id),
        plan text not null default 'trial',
        status text not null default 'trial',
        devices_limit integer not null default 2,
        direct_sync_enabled boolean not null default false,
        trial_ends_at timestamptz,
        updated_at timestamptz not null default now()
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
      `insert into auth_sessions (id, account_id, refresh_token_hash, expires_at)
       values ($1, $2, $3, now() + interval '5 minutes')`,
      ['t01c-subscriber-receipt-session', 't01c-subscriber-receipt-admin', 'audit-session-hash'],
    );
    await scopedPool.query(
      `insert into app_accounts (id, namespace_slug, account_type, username, full_name)
       values ($1, $2, 'store_owner', $3, $4)`,
      ['t01c-subscriber-receipt-target', 'audit-subscriber', 'audit-owner', 'Initial Owner'],
    );
    await scopedPool.query(
      `insert into app_stores (id, owner_account_id, slug, name)
       values ($1, $2, $3, $4)`,
      ['t01c-subscriber-receipt-store', 't01c-subscriber-receipt-target', 'audit-subscriber-store', 'Audit Subscriber Store'],
    );
    await scopedPool.query(
      `insert into app_subscriptions (id, store_id) values ($1, $2)`,
      ['t01c-subscriber-receipt-subscription', 't01c-subscriber-receipt-store'],
    );

    const intent = 't01c-a02-aux021-edit-1';
    const first = invokePatch(scopedUrl, editBody(intent));
    assert.equal(first.statusCode, 200);
    assert.equal(first.body.ok, true);
    const afterFirst = await scopedPool.query(
      `select full_name, updated_at from app_accounts where id = $1`,
      ['t01c-subscriber-receipt-target'],
    );
    assert.equal(afterFirst.rows[0].full_name, 'A06 committed owner edit');

    // The child process exits after the first response. This invocation starts
    // a fresh route process and must read the already committed receipt.
    const reopenedReplay = invokePatch(scopedUrl, editBody(intent));
    assert.equal(reopenedReplay.statusCode, 200);
    assert.equal(reopenedReplay.body.replayed, true);
    const afterReplay = await scopedPool.query(
      `select full_name, updated_at from app_accounts where id = $1`,
      ['t01c-subscriber-receipt-target'],
    );
    assert.deepEqual(afterReplay.rows[0], afterFirst.rows[0]);

    const mismatch = invokePatch(scopedUrl, editBody(intent, 'Different payload'));
    assert.equal(mismatch.statusCode, 409);
    const receipts = await scopedPool.query(
      `select operation, target_account_id, payload_fingerprint, status_code, response_json
         from admin_mutation_receipts where request_id = $1`,
      [intent],
    );
    assert.equal(receipts.rows.length, 1);
    assert.equal(receipts.rows[0].operation, 'subscriber_edit');
    assert.equal(receipts.rows[0].target_account_id, 't01c-subscriber-receipt-target');
    assert.equal(receipts.rows[0].status_code, 200);
    assert.equal(receipts.rows[0].response_json.message, 'Subscriber updated.');

    await scopedPool.query(`
      create function reject_subscriber_store_update() returns trigger language plpgsql as $$
      begin
        raise exception 'injected store update failure';
      end;
      $$;
      create trigger reject_subscriber_store_update before update on app_stores
      for each row execute function reject_subscriber_store_update();
    `);
    const failedIntent = 't01c-a02-aux021-edit-fail';
    const failedBody = editBody(failedIntent, 'Must roll back');
    const failed = invokePatch(scopedUrl, failedBody);
    assert.equal(failed.statusCode, 500);
    const rolledBack = await scopedPool.query(
      `select a.full_name, count(r.request_id)::int as receipt_count
         from app_accounts a
         left join admin_mutation_receipts r
           on r.admin_account_id = $3 and r.operation = 'subscriber_edit'
          and r.request_id = $2
        where a.id = $1 group by a.full_name`,
      [
        't01c-subscriber-receipt-target',
        't01c-a02-aux021-edit-fail',
        't01c-subscriber-receipt-admin',
      ],
    );
    assert.equal(rolledBack.rows[0].full_name, 'A06 committed owner edit');
    assert.equal(rolledBack.rows[0].receipt_count, 0);
    await scopedPool.query(`
      drop trigger reject_subscriber_store_update on app_stores;
      drop function reject_subscriber_store_update();
    `);
    const retried = invokePatch(scopedUrl, failedBody);
    assert.equal(retried.statusCode, 200);
    const afterSuccessfulRetry = await scopedPool.query(
      `select a.full_name, count(r.request_id)::int as receipt_count
         from app_accounts a
         left join admin_mutation_receipts r
           on r.admin_account_id = $3 and r.operation = 'subscriber_edit'
          and r.request_id = $2
        where a.id = $1 group by a.full_name`,
      [
        't01c-subscriber-receipt-target',
        failedIntent,
        't01c-subscriber-receipt-admin',
      ],
    );
    assert.equal(afterSuccessfulRetry.rows[0].full_name, 'Must roll back');
    assert.equal(afterSuccessfulRetry.rows[0].receipt_count, 1);
  } finally {
    if (scopedPool) await scopedPool.end();
    await adminPool.query(`drop schema if exists "${schema}" cascade`);
    await adminPool.end();
  }
});
