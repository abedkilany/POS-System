import assert from 'node:assert/strict';
import { createHmac, randomBytes } from 'node:crypto';
import { spawn, spawnSync } from 'node:child_process';
import test from 'node:test';
import pg from 'pg';

// This authored witness remains NOT_RUN unless a dedicated disposable database
// is explicitly supplied. Each route invocation uses a fresh Node process and
// the app-owned schema is dropped in finally.
const databaseUrl = String(
  process.env.R18_TEST_DATABASE_URL || process.env.R17_TEST_DATABASE_URL || '',
).trim();

function scopedDatabaseUrl(schema, applicationName = '') {
  const url = new URL(databaseUrl);
  url.searchParams.set('options', `-c search_path=${schema}`);
  if (applicationName) url.searchParams.set('application_name', applicationName);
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

function invokeAdminRoute(scopedUrl, routeFile, method, body, redactResetCode = false) {
  const token = adminToken();
  const script = `
    const { default: handler } = await import(${JSON.stringify(routeFile)});
    const response = {
      statusCode: 0, body: null,
      status(code) { this.statusCode = code; return this; },
      json(value) { this.body = value; return this; },
      setHeader() {},
    };
    await handler({
      method: ${JSON.stringify(method)},
      headers: { authorization: 'Bearer ' + ${JSON.stringify(token)} },
      body: ${JSON.stringify(body)},
    }, response);
    const responseBody = response.body ?? {};
    const resetCodePresent = typeof responseBody.resetCode === 'string';
    if (${JSON.stringify(redactResetCode)}) delete responseBody.resetCode;
    process.stdout.write(JSON.stringify({ statusCode: response.statusCode, body: responseBody, resetCodePresent }));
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

function invokeAdminRouteAsync(scopedUrl, routeFile, method, body) {
  const token = adminToken();
  const script = `
    const { default: handler } = await import(${JSON.stringify(routeFile)});
    const response = {
      statusCode: 0, body: null,
      status(code) { this.statusCode = code; return this; },
      json(value) { this.body = value; return this; },
      setHeader() {},
    };
    await handler({
      method: ${JSON.stringify(method)},
      headers: { authorization: 'Bearer ' + ${JSON.stringify(token)} },
      body: ${JSON.stringify(body)},
    }, response);
    process.stdout.write(JSON.stringify({ statusCode: response.statusCode, body: response.body }));
    process.exit(0);
  `;
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, ['--input-type=module', '-e', script], {
      env: {
        ...process.env,
        DATABASE_URL: scopedUrl,
        ADMIN_JWT_SECRET: 't01c-subscriber-receipt-secret',
      },
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    let stdout = '';
    let stderr = '';
    child.stdout.setEncoding('utf8');
    child.stderr.setEncoding('utf8');
    child.stdout.on('data', (chunk) => { stdout += chunk; });
    child.stderr.on('data', (chunk) => { stderr += chunk; });
    child.on('error', reject);
    child.on('close', (code) => {
      if (code !== 0) {
        reject(new Error(`admin route child exited ${code}: ${stderr}`));
        return;
      }
      try {
        resolve(JSON.parse(stdout));
      } catch (error) {
        reject(new Error(`admin route child returned invalid JSON: ${error}; ${stderr}`));
      }
    });
  });
}

async function waitForActiveRouteProcesses(pool, applicationName, expected) {
  const deadline = Date.now() + 10000;
  while (Date.now() < deadline) {
    const result = await pool.query(
      `select count(*)::int as active
         from pg_stat_activity
        where application_name = $1 and state = 'active'`,
      [applicationName],
    );
    if (result.rows[0].active >= expected) return;
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
  throw new Error(`expected ${expected} active admin route processes for ${applicationName}`);
}

async function waitForRouteSleep(pool, applicationName) {
  const deadline = Date.now() + 10000;
  while (Date.now() < deadline) {
    const result = await pool.query(
      `select count(*)::int as sleeping
         from pg_stat_activity
        where application_name = $1 and state = 'active'
          and wait_event = 'PgSleep'`,
      [applicationName],
    );
    if (result.rows[0].sleeping > 0) return;
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
  throw new Error(`expected the first admin route to hold its account write lock`);
}

function invokePatch(scopedUrl, body) {
  return invokeAdminRoute(
    scopedUrl,
    './server_api/admin/subscribers.js',
    'PATCH',
    body,
  );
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

    const preFailure = await scopedPool.query(
      `select a.full_name, a.updated_at as account_updated_at,
              s.name as store_name, s.slug as store_slug, s.status as store_status,
              s.updated_at as store_updated_at, sub.plan, sub.status as subscription_status,
              sub.devices_limit, sub.direct_sync_enabled, sub.trial_ends_at,
              sub.updated_at as subscription_updated_at
         from app_accounts a
         join app_stores s on s.owner_account_id = a.id
         join app_subscriptions sub on sub.store_id = s.id
        where a.id = $1`,
      ['t01c-subscriber-receipt-target'],
    );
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
    const afterFailure = await scopedPool.query(
      `select a.full_name, a.updated_at as account_updated_at,
              s.name as store_name, s.slug as store_slug, s.status as store_status,
              s.updated_at as store_updated_at, sub.plan, sub.status as subscription_status,
              sub.devices_limit, sub.direct_sync_enabled, sub.trial_ends_at,
              sub.updated_at as subscription_updated_at
         from app_accounts a
         join app_stores s on s.owner_account_id = a.id
         join app_subscriptions sub on sub.store_id = s.id
        where a.id = $1`,
      ['t01c-subscriber-receipt-target'],
    );
    assert.deepEqual(afterFailure.rows, preFailure.rows,
      'late store write failure preserves account, store, and subscription preimages');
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

    await scopedPool.query(`
      create table route_write_counts (
        table_name text primary key,
        write_count integer not null default 0
      );
      insert into route_write_counts (table_name, write_count) values
        ('app_accounts', 0), ('app_stores', 0), ('app_subscriptions', 0);
      create function count_concurrent_admin_write() returns trigger language plpgsql as $$
      begin
        update route_write_counts set write_count = write_count + 1
         where table_name = tg_table_name;
        if tg_table_name = 'app_accounts'
           and new.full_name = 'A06 concurrent owner edit one' then
          perform pg_sleep(0.75);
        end if;
        return new;
      end;
      $$;
      create trigger count_concurrent_account before update on app_accounts
      for each row execute function count_concurrent_admin_write();
      create trigger count_concurrent_store before update on app_stores
      for each row execute function count_concurrent_admin_write();
      create trigger count_concurrent_subscription before update on app_subscriptions
      for each row execute function count_concurrent_admin_write();
    `);
    const firstConcurrentIntent = 't01c-a02-aux021-concurrent-edit-one';
    const secondConcurrentIntent = 't01c-a02-aux021-concurrent-edit-two';
    const firstConcurrentBody = {
      ...editBody(firstConcurrentIntent, 'A06 concurrent owner edit one'),
      storeName: 'Concurrent Store One',
      storeSlug: 'concurrent-store-one',
      plan: 'pro-one',
      devicesLimit: 5,
      directSyncEnabled: false,
    };
    const secondConcurrentBody = {
      ...editBody(secondConcurrentIntent, 'A06 concurrent owner edit two'),
      storeName: 'Concurrent Store Two',
      storeSlug: 'concurrent-store-two',
      plan: 'pro-two',
      devicesLimit: 7,
      directSyncEnabled: true,
    };
    const applicationName = 't01c_aux021_concurrent_receipt';
    const concurrentUrl = scopedDatabaseUrl(schema, applicationName);
    const firstConcurrent = invokeAdminRouteAsync(
      concurrentUrl,
      './server_api/admin/subscribers.js',
      'PATCH',
      firstConcurrentBody,
    );
    await waitForActiveRouteProcesses(scopedPool, applicationName, 1);
    await waitForRouteSleep(scopedPool, applicationName);
    const secondConcurrent = invokeAdminRouteAsync(
      concurrentUrl,
      './server_api/admin/subscribers.js',
      'PATCH',
      secondConcurrentBody,
    );
    await waitForActiveRouteProcesses(scopedPool, applicationName, 2);
    const concurrentResults = await Promise.all([
      firstConcurrent,
      secondConcurrent,
    ]);
    assert.deepEqual(concurrentResults.map((result) => result.statusCode), [200, 200]);
    assert.equal(concurrentResults.some((result) => result.body.replayed === true), false);
    const concurrentWrites = await scopedPool.query(
      `select table_name, write_count from route_write_counts order by table_name`,
    );
    assert.deepEqual(concurrentWrites.rows, [
      { table_name: 'app_accounts', write_count: 2 },
      { table_name: 'app_stores', write_count: 2 },
      { table_name: 'app_subscriptions', write_count: 2 },
    ]);
    const concurrentProfile = await scopedPool.query(
      `select a.full_name, s.name as store_name, s.slug as store_slug,
              sub.plan, sub.devices_limit, sub.direct_sync_enabled
         from app_accounts a
         join app_stores s on s.owner_account_id = a.id
         join app_subscriptions sub on sub.store_id = s.id
        where a.id = 't01c-subscriber-receipt-target'`,
    );
    assert.deepEqual(concurrentProfile.rows[0], {
      full_name: 'A06 concurrent owner edit two',
      store_name: 'Concurrent Store Two',
      store_slug: 'concurrent-store-two',
      plan: 'pro-two',
      devices_limit: 7,
      direct_sync_enabled: true,
    });
    const concurrentReceipts = await scopedPool.query(
      `select request_id, target_account_id, status_code, response_json
         from admin_mutation_receipts
        where operation = 'subscriber_edit'
          and request_id = any($1::text[])
        order by request_id`,
      [[firstConcurrentIntent, secondConcurrentIntent]],
    );
    assert.deepEqual(concurrentReceipts.rows, [
      {
        request_id: firstConcurrentIntent,
        target_account_id: 't01c-subscriber-receipt-target',
        status_code: 200,
        response_json: { ok: true, message: 'Subscriber updated.' },
      },
      {
        request_id: secondConcurrentIntent,
        target_account_id: 't01c-subscriber-receipt-target',
        status_code: 200,
        response_json: { ok: true, message: 'Subscriber updated.' },
      },
    ]);
  } finally {
    if (scopedPool) await scopedPool.end();
    await adminPool.query(`drop schema if exists "${schema}" cascade`);
    await adminPool.end();
  }
});

test('AUX-022 delete receipt and AUX-023 reset grant survive route reopen', {
  skip: databaseUrl
    ? false
    : 'set R18_TEST_DATABASE_URL to a dedicated disposable Postgres database',
}, async () => {
  const schema = `t01c_subscriber_lifecycle_${randomBytes(6).toString('hex')}`;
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
        owner_account_id text not null references app_accounts(id) on delete cascade,
        slug text not null unique,
        name text not null,
        status text not null default 'active',
        updated_at timestamptz not null default now()
      );
      create table app_subscriptions (
        id text primary key,
        store_id text not null references app_stores(id) on delete cascade,
        plan text not null default 'trial',
        status text not null default 'trial',
        devices_limit integer not null default 2,
        direct_sync_enabled boolean not null default false,
        trial_ends_at timestamptz,
        updated_at timestamptz not null default now()
      );
      create table auth_sessions (
        id text primary key,
        account_id text not null references app_accounts(id) on delete cascade,
        refresh_token_hash text not null unique,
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
    await scopedPool.query(
      `insert into app_accounts (id, namespace_slug, account_type, username, full_name)
       values
         ('t01c-subscriber-receipt-admin', 'ventio', 'platform_admin', 'admin', 'Platform Admin'),
         ('t01c-aux022-delete-target', 'delete-store', 'store_owner', 'delete-owner', 'Delete Owner'),
         ('t01c-aux023-reset-target', 'reset-store', 'store_owner', 'reset-owner', 'Reset Owner')`,
    );
    await scopedPool.query(
      `insert into app_stores (id, owner_account_id, slug, name) values
         ('t01c-aux022-delete-store', 't01c-aux022-delete-target', 'delete-store', 'Delete Store'),
         ('t01c-aux023-reset-store', 't01c-aux023-reset-target', 'reset-store', 'Reset Store')`,
    );
    await scopedPool.query(
      `insert into app_subscriptions (id, store_id) values
         ('t01c-aux022-delete-sub', 't01c-aux022-delete-store'),
         ('t01c-aux023-reset-sub', 't01c-aux023-reset-store')`,
    );
    await scopedPool.query(
      `insert into auth_sessions (id, account_id, refresh_token_hash, expires_at) values
         ('t01c-subscriber-receipt-session', 't01c-subscriber-receipt-admin', 'admin-session-hash', now() + interval '5 minutes'),
         ('t01c-aux022-delete-session', 't01c-aux022-delete-target', 'delete-session-hash', now() + interval '5 minutes')`,
    );
    for (const table of [
      'bootstrap_snapshot_sections', 'bootstrap_snapshot_jobs',
      'device_pairing_codes', 'host_transfer_requests', 'store_devices',
      'store_host_heartbeats', 'store_recovery_keys', 'unified_snapshot_chunks',
    ]) {
      await scopedPool.query(`insert into ${table} (store_id) values ($1)`, [
        't01c-aux022-delete-store',
      ]);
    }

    const deleteBody = {
      requestId: 't01c-aux022-delete-intent',
      accountId: 't01c-aux022-delete-target',
    };
    const deleteTargetReset = invokeAdminRoute(
      scopedUrl,
      './server_api/admin/password-reset.js',
      'POST',
      {
        requestId: 't01c-aux022-delete-target-reset',
        accountId: 't01c-aux022-delete-target',
        reason: 'AUX-022 related grant cascade fixture',
      },
      true,
    );
    assert.equal(deleteTargetReset.statusCode, 200);
    assert.equal(deleteTargetReset.resetCodePresent, true);
    const beforeDeleteGrant = await scopedPool.query(
      `select count(*)::int as count from password_reset_grants
        where account_id = 't01c-aux022-delete-target'`,
    );
    assert.equal(beforeDeleteGrant.rows[0].count, 1);
    // Discard the first route response after the child process committed it.
    invokeAdminRoute(
      scopedUrl,
      './server_api/admin/subscribers.js',
      'DELETE',
      deleteBody,
    );
    const reopenedDelete = invokeAdminRoute(
      scopedUrl,
      './server_api/admin/subscribers.js',
      'DELETE',
      deleteBody,
    );
    assert.equal(reopenedDelete.statusCode, 200);
    assert.equal(reopenedDelete.body.replayed, true);
    await scopedPool.end();
    scopedPool = new pg.Pool({ connectionString: scopedUrl });
    const deletedRows = await scopedPool.query(
      `select
         (select count(*)::int from app_accounts where id = 't01c-aux022-delete-target') as accounts,
         (select count(*)::int from app_stores where id = 't01c-aux022-delete-store') as stores,
         (select count(*)::int from app_subscriptions where id = 't01c-aux022-delete-sub') as subscriptions,
         (select count(*)::int from auth_sessions where id = 't01c-aux022-delete-session') as sessions,
         (select count(*)::int from bootstrap_snapshot_sections where store_id = 't01c-aux022-delete-store') as sections,
         (select count(*)::int from bootstrap_snapshot_jobs where store_id = 't01c-aux022-delete-store') as jobs,
         (select count(*)::int from device_pairing_codes where store_id = 't01c-aux022-delete-store') as pairings,
         (select count(*)::int from host_transfer_requests where store_id = 't01c-aux022-delete-store') as transfers,
         (select count(*)::int from store_devices where store_id = 't01c-aux022-delete-store') as devices,
         (select count(*)::int from store_host_heartbeats where store_id = 't01c-aux022-delete-store') as heartbeats,
         (select count(*)::int from store_recovery_keys where store_id = 't01c-aux022-delete-store') as recovery_keys,
         (select count(*)::int from unified_snapshot_chunks where store_id = 't01c-aux022-delete-store') as chunks,
         (select count(*)::int from password_reset_grants
           where account_id = 't01c-aux022-delete-target') as reset_grants,
         (select count(*)::int from admin_mutation_receipts
           where admin_account_id = 't01c-subscriber-receipt-admin'
             and operation = 'subscriber_delete'
             and request_id = 't01c-aux022-delete-intent') as receipts`,
    );
    assert.deepEqual(deletedRows.rows[0], {
      accounts: 0,
      stores: 0,
      subscriptions: 0,
      sessions: 0,
      sections: 0,
      jobs: 0,
      pairings: 0,
      transfers: 0,
      devices: 0,
      heartbeats: 0,
      recovery_keys: 0,
      chunks: 0,
      reset_grants: 0,
      receipts: 1,
    });
    const retainedReceipts = await scopedPool.query(
      `select admin_account_id, operation, request_id, target_account_id,
              status_code, response_json
         from admin_mutation_receipts
        where request_id = any($1::text[])
        order by operation`,
      [[
        't01c-aux022-delete-intent',
        't01c-aux022-delete-target-reset',
      ]],
    );
    assert.deepEqual(retainedReceipts.rows, [
      {
        admin_account_id: 't01c-subscriber-receipt-admin',
        operation: 'subscriber_delete',
        request_id: 't01c-aux022-delete-intent',
        target_account_id: 't01c-aux022-delete-target',
        status_code: 200,
        response_json: { ok: true, message: 'Subscriber deleted.' },
      },
      {
        admin_account_id: 't01c-subscriber-receipt-admin',
        operation: 'subscriber_password_reset',
        request_id: 't01c-aux022-delete-target-reset',
        target_account_id: 't01c-aux022-delete-target',
        status_code: 200,
        response_json: {
          ok: true,
          replayed: true,
          message: 'This reset request already issued a grant. Start a new request to issue a replacement code.',
          accountId: 't01c-aux022-delete-target',
        },
      },
    ]);

    const resetBody = {
      requestId: 't01c-aux023-reset-intent',
      accountId: 't01c-aux023-reset-target',
      reason: 'isolated owner reset fixture',
    };
    const initialReset = invokeAdminRoute(
      scopedUrl,
      './server_api/admin/password-reset.js',
      'POST',
      resetBody,
      true,
    );
    assert.equal(initialReset.statusCode, 200);
    assert.equal(initialReset.resetCodePresent, true);
    assert.equal('resetCode' in initialReset.body, false);
    const reopenedReset = invokeAdminRoute(
      scopedUrl,
      './server_api/admin/password-reset.js',
      'POST',
      resetBody,
      true,
    );
    assert.equal(reopenedReset.statusCode, 200);
    assert.equal(reopenedReset.body.replayed, true);
    assert.equal(reopenedReset.resetCodePresent, false);

    const replacementReset = invokeAdminRoute(
      scopedUrl,
      './server_api/admin/password-reset.js',
      'POST',
      { ...resetBody, requestId: 't01c-aux023-reset-replacement' },
      true,
    );
    assert.equal(replacementReset.statusCode, 200);
    assert.equal(replacementReset.resetCodePresent, true);
    const grants = await scopedPool.query(
      `select g.account_id, g.code_hash, g.reason, g.created_by, g.expires_at, g.used_at,
              a.id as owner_id, s.id as store_id
         from password_reset_grants g
         join app_accounts a on a.id = g.account_id
         join app_stores s on s.owner_account_id = a.id
        where g.account_id = $1 order by g.created_at, g.id`,
      ['t01c-aux023-reset-target'],
    );
    assert.equal(grants.rows.length, 2);
    assert.equal(grants.rows[0].account_id, 't01c-aux023-reset-target');
    assert.equal(grants.rows[0].owner_id, 't01c-aux023-reset-target');
    assert.equal(grants.rows[0].store_id, 't01c-aux023-reset-store');
    assert.match(grants.rows[0].code_hash, /^[0-9a-f]{64}$/);
    assert.notEqual(grants.rows[0].code_hash, 'resetCode');
    assert.ok(grants.rows[0].used_at);
    assert.ok(new Date(grants.rows[1].expires_at).getTime() > Date.now());
    assert.equal(grants.rows[1].used_at, null);
    const resetReceipts = await scopedPool.query(
      `select request_id, response_json from admin_mutation_receipts
        where operation = 'subscriber_password_reset'`,
    );
    assert.equal(resetReceipts.rows.length, 2);
    assert.ok(resetReceipts.rows.every((row) => !('resetCode' in row.response_json)));
  } finally {
    if (scopedPool) await scopedPool.end();
    await adminPool.query(`drop schema if exists "${schema}" cascade`);
    await adminPool.end();
  }
});
