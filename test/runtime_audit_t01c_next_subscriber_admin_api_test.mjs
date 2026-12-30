import assert from 'node:assert/strict';
import { createHmac, createHash, randomBytes } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import test from 'node:test';
import pg from 'pg';

const databaseUrl = String(process.env.R17_TEST_DATABASE_URL || '').trim();
const adminSecret = 'a02-t01c-isolated-admin-secret';

function scopedDatabaseUrl(schema) {
  const url = new URL(databaseUrl);
  url.searchParams.set('options', `-c search_path=${schema}`);
  return url.toString();
}

function invokeInFreshProcess(moduleName, method, body) {
  const source = `
    import { createHmac } from 'node:crypto';
    import { default as handler } from './server_api/admin/${moduleName}.js';
    const secret = process.env.ADMIN_JWT_SECRET;
    const payload = Buffer.from(JSON.stringify({
      type: 'platform_admin', namespace: 'ventio',
      exp: Math.floor(Date.now() / 1000) + 300,
      sessionId: 'a02-admin-session', accountId: 'a02-platform-admin',
    })).toString('base64url');
    const signature = createHmac('sha256', secret).update(payload).digest('base64url');
    const response = {
      statusCode: 0, body: null,
      status(code) { this.statusCode = code; return this; },
      json(body) { this.body = body; return this; },
      setHeader() {},
    };
    await handler({
      method: ${JSON.stringify(method)},
      headers: { authorization: 'Bearer ' + payload + '.' + signature },
      body: ${JSON.stringify(body)},
    }, response);
    process.stdout.write(JSON.stringify({ statusCode: response.statusCode, body: response.body }) + '\\n');
    process.exit(0);
  `;
  const result = spawnSync(process.execPath, ['--input-type=module', '-e', source], {
    encoding: 'utf8',
    env: {
      ...process.env,
      DATABASE_URL: process.env.A02_T01C_SCOPED_DATABASE_URL,
      ADMIN_JWT_SECRET: adminSecret,
    },
  });
  assert.equal(result.status, 0, result.stderr);
  return JSON.parse(result.stdout.trim());
}

function invokeConcurrentInFreshProcess(moduleName, method, body, count = 2) {
  const source = `
    import { createHmac } from 'node:crypto';
    import { default as handler } from './server_api/admin/${moduleName}.js';
    const secret = process.env.ADMIN_JWT_SECRET;
    const payload = Buffer.from(JSON.stringify({
      type: 'platform_admin', namespace: 'ventio',
      exp: Math.floor(Date.now() / 1000) + 300,
      sessionId: 'a02-admin-session', accountId: 'a02-platform-admin',
    })).toString('base64url');
    const signature = createHmac('sha256', secret).update(payload).digest('base64url');
    const request = {
      method: ${JSON.stringify(method)},
      headers: { authorization: 'Bearer ' + payload + '.' + signature },
      body: ${JSON.stringify(body)},
    };
    const call = async () => {
      const response = {
        statusCode: 0, body: null,
        status(code) { this.statusCode = code; return this; },
        json(body) { this.body = body; return this; },
        setHeader() {},
      };
      await handler(request, response);
      return { statusCode: response.statusCode, body: response.body };
    };
    const results = await Promise.all(Array.from({ length: ${count} }, call));
    process.stdout.write(JSON.stringify(results) + '\\n');
    process.exit(0);
  `;
  const result = spawnSync(process.execPath, ['--input-type=module', '-e', source], {
    encoding: 'utf8',
    env: {
      ...process.env,
      DATABASE_URL: process.env.A02_T01C_SCOPED_DATABASE_URL,
      ADMIN_JWT_SECRET: adminSecret,
    },
  });
  assert.equal(result.status, 0, result.stderr);
  return JSON.parse(result.stdout.trim());
}

function subscriberBody(requestId, suffix = 'first', accountId = 'a02-edit-target') {
  return {
    accountId,
    requestId,
    username: `a02-owner-${suffix}`,
    fullName: `A02 Owner ${suffix}`,
    accountStatus: 'active',
    storeName: `A02 Store ${suffix}`,
    storeSlug: `a02-store-${suffix}`,
    storeStatus: 'active',
    plan: 'pro',
    subscriptionStatus: 'active',
    devicesLimit: 4,
    directSyncEnabled: true,
    trialEndsAt: '',
  };
}

test('admin subscriber edit/delete and reset requests have atomic, durable route outcomes', {
  skip: databaseUrl ? false : 'set R17_TEST_DATABASE_URL to a dedicated disposable Postgres database',
}, async () => {
  const schema = `a02_t01c_admin_${randomBytes(6).toString('hex')}`;
  const adminPool = new pg.Pool({ connectionString: databaseUrl });
  let scopedPool;

  try {
    await adminPool.query(`create schema "${schema}"`);
    const scopedUrl = scopedDatabaseUrl(schema);
    process.env.A02_T01C_SCOPED_DATABASE_URL = scopedUrl;
    scopedPool = new pg.Pool({ connectionString: scopedUrl });
    await scopedPool.query(`
      create table app_accounts (
        id text primary key,
        namespace_slug text not null default '',
        account_type text not null default 'store_owner',
        username text not null default '',
        full_name text not null default '',
        status text not null default 'active',
        update_count integer not null default 0,
        created_at timestamptz not null default now(),
        updated_at timestamptz not null default now()
      );
      create table app_stores (
        id text primary key,
        owner_account_id text not null references app_accounts(id) on delete cascade,
        slug text not null unique,
        name text not null,
        status text not null default 'active',
        update_count integer not null default 0,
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
        update_count integer not null default 0,
        updated_at timestamptz not null default now()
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
      create table bootstrap_snapshot_sections (store_id text not null);
      create table bootstrap_snapshot_jobs (store_id text not null);
      create table device_pairing_codes (store_id text not null);
      create table host_transfer_requests (store_id text not null);
      create table store_devices (store_id text not null);
      create table store_host_heartbeats (store_id text not null);
      create table store_recovery_keys (store_id text not null);
      create table unified_snapshot_chunks (store_id text not null);
      create table retained_audit_rows (account_id text not null, detail text not null);
      create function count_update() returns trigger language plpgsql as $$
      begin new.update_count = old.update_count + 1; return new; end;
      $$;
      create trigger count_accounts before update on app_accounts
      for each row execute function count_update();
      create trigger count_stores before update on app_stores
      for each row execute function count_update();
      create trigger count_subscriptions before update on app_subscriptions
      for each row execute function count_update();
    `);
    await scopedPool.query(
      `insert into auth_sessions (id, account_id, expires_at) values ($1, $2, now() + interval '5 minutes')`,
      ['a02-admin-session', 'a02-platform-admin'],
    );
    await scopedPool.query(`
      insert into app_accounts (id, namespace_slug, account_type, username) values
        ('a02-platform-admin', 'ventio', 'platform_admin', 'admin'),
        ('a02-edit-target', 'a02-store-first', 'store_owner', 'before-edit'),
        ('a02-concurrent-target', 'a02-store-concurrent', 'store_owner', 'concurrent-before'),
        ('a02-delete-target', 'a02-store-delete', 'store_owner', 'delete-me'),
        ('a02-reset-target', 'a02-store-reset', 'store_owner', 'reset-me');
      insert into app_stores (id, owner_account_id, slug, name) values
        ('a02-store-edit', 'a02-edit-target', 'a02-store-first', 'A02 Original Store'),
        ('a02-store-concurrent', 'a02-concurrent-target', 'a02-store-concurrent', 'A02 Concurrent Store'),
        ('a02-store-delete', 'a02-delete-target', 'a02-store-delete', 'A02 Delete Store'),
        ('a02-store-reset', 'a02-reset-target', 'a02-store-reset', 'A02 Reset Store');
      insert into app_subscriptions (id, store_id) values
        ('a02-sub-edit', 'a02-store-edit'),
        ('a02-sub-concurrent', 'a02-store-concurrent'),
        ('a02-sub-delete', 'a02-store-delete'),
        ('a02-sub-reset', 'a02-store-reset');
      insert into retained_audit_rows (account_id, detail)
      values ('a02-delete-target', 'must be retained');
    `);
    await scopedPool.query(
      `insert into auth_sessions (id, account_id, expires_at) values ($1, $2, now() + interval '5 minutes')`,
      ['a02-delete-session', 'a02-delete-target'],
    );
    await scopedPool.query(
      `insert into password_reset_grants (id, account_id, code_hash, expires_at) values ($1, $2, $3, now() + interval '5 minutes')`,
      ['a02-delete-grant', 'a02-delete-target', 'a02-delete-code-hash'],
    );
    for (const table of [
      'bootstrap_snapshot_sections', 'bootstrap_snapshot_jobs', 'device_pairing_codes',
      'host_transfer_requests', 'store_devices', 'store_host_heartbeats',
      'store_recovery_keys', 'unified_snapshot_chunks',
    ]) {
      await scopedPool.query(`insert into ${table} (store_id) values ('a02-store-delete')`);
    }

    const firstEdit = invokeInFreshProcess('subscribers', 'PATCH', subscriberBody('same-edit-intent'));
    const firstCounts = await scopedPool.query(`
      select a.update_count as account_updates, s.update_count as store_updates,
             sub.update_count as subscription_updates
      from app_accounts a join app_stores s on s.owner_account_id = a.id
      join app_subscriptions sub on sub.store_id = s.id where a.id = 'a02-edit-target'
    `);
    assert.equal(firstEdit.statusCode, 200);
    assert.deepEqual(firstCounts.rows[0], {
      account_updates: 1, store_updates: 1, subscription_updates: 1,
    });

    const replay = invokeInFreshProcess('subscribers', 'PATCH', subscriberBody('same-edit-intent'));
    const mismatch = invokeInFreshProcess('subscribers', 'PATCH', subscriberBody('same-edit-intent', 'changed'));
    assert.equal(replay.statusCode, 200);
    assert.deepEqual(replay.body, firstEdit.body);
    assert.equal(mismatch.statusCode, 409);
    const afterReplay = await scopedPool.query(`
      select a.update_count as account_updates, s.update_count as store_updates,
             sub.update_count as subscription_updates
      from app_accounts a join app_stores s on s.owner_account_id = a.id
      join app_subscriptions sub on sub.store_id = s.id where a.id = 'a02-edit-target'
    `);
    assert.deepEqual(afterReplay.rows[0], firstCounts.rows[0]);

    const concurrent = invokeConcurrentInFreshProcess(
      'subscribers', 'PATCH',
      subscriberBody('same-concurrent-intent', 'concurrent', 'a02-concurrent-target'),
    );
    assert.equal(concurrent.length, 2);
    assert.ok(concurrent.every((result) => result.statusCode === 200));
    assert.deepEqual(concurrent[0].body, concurrent[1].body);
    const concurrentCounts = await scopedPool.query(`
      select a.update_count as account_updates, s.update_count as store_updates,
             sub.update_count as subscription_updates
      from app_accounts a join app_stores s on s.owner_account_id = a.id
      join app_subscriptions sub on sub.store_id = s.id where a.id = 'a02-concurrent-target'
    `);
    assert.deepEqual(concurrentCounts.rows[0], {
      account_updates: 1, store_updates: 1, subscription_updates: 1,
    });

    await scopedPool.query(`
      create function reject_a02_store_write() returns trigger language plpgsql as $$
      begin if new.slug = 'a02-store-fail' then raise exception 'injected late store write'; end if;
      return new; end;
      $$;
      create trigger reject_a02_store_write before update on app_stores
      for each row execute function reject_a02_store_write();
    `);
    const failed = invokeInFreshProcess('subscribers', 'PATCH', subscriberBody('late-failure', 'fail'));
    assert.equal(failed.statusCode, 500);
    const afterFailure = await scopedPool.query(`
      select a.username, a.update_count as account_updates, s.slug,
             s.update_count as store_updates, sub.update_count as subscription_updates
      from app_accounts a join app_stores s on s.owner_account_id = a.id
      join app_subscriptions sub on sub.store_id = s.id where a.id = 'a02-edit-target'
    `);
    assert.deepEqual(afterFailure.rows[0], {
      username: 'a02-owner-first', account_updates: 1, slug: 'a02-store-first',
      store_updates: 1, subscription_updates: 1,
    });
    await scopedPool.query('drop trigger reject_a02_store_write on app_stores');
    await scopedPool.query('drop function reject_a02_store_write()');

    const deleteFirst = invokeInFreshProcess('subscribers', 'DELETE', { accountId: 'a02-delete-target' });
    const deleteReplay = invokeInFreshProcess('subscribers', 'DELETE', { accountId: 'a02-delete-target' });
    assert.equal(deleteFirst.statusCode, 200);
    assert.equal(deleteFirst.body?.alreadyAbsent, false);
    assert.equal(deleteReplay.statusCode, 200);
    assert.equal(deleteReplay.body?.alreadyAbsent, true);
    const deletedReadback = await scopedPool.query(`
      select
        (select count(*)::int from app_accounts where id = 'a02-delete-target') as account_count,
        (select count(*)::int from app_stores where id = 'a02-store-delete') as store_count,
        (select count(*)::int from app_subscriptions where id = 'a02-sub-delete') as subscription_count,
        (select count(*)::int from store_devices where store_id = 'a02-store-delete') as device_count,
        (select count(*)::int from bootstrap_snapshot_sections where store_id = 'a02-store-delete') as snapshot_sections,
        (select count(*)::int from bootstrap_snapshot_jobs where store_id = 'a02-store-delete') as snapshot_jobs,
        (select count(*)::int from device_pairing_codes where store_id = 'a02-store-delete') as pairing_codes,
        (select count(*)::int from host_transfer_requests where store_id = 'a02-store-delete') as transfer_requests,
        (select count(*)::int from store_host_heartbeats where store_id = 'a02-store-delete') as heartbeats,
        (select count(*)::int from store_recovery_keys where store_id = 'a02-store-delete') as recovery_keys,
        (select count(*)::int from unified_snapshot_chunks where store_id = 'a02-store-delete') as snapshot_chunks,
        (select count(*)::int from auth_sessions where account_id = 'a02-delete-target') as session_count,
        (select count(*)::int from password_reset_grants where account_id = 'a02-delete-target') as grant_count,
        (select count(*)::int from retained_audit_rows where account_id = 'a02-delete-target') as audit_count
    `);
    assert.deepEqual(deletedReadback.rows[0], {
      account_count: 0, store_count: 0, subscription_count: 0,
      device_count: 0, snapshot_sections: 0, snapshot_jobs: 0,
      pairing_codes: 0, transfer_requests: 0, heartbeats: 0, recovery_keys: 0,
      snapshot_chunks: 0, session_count: 0, grant_count: 0, audit_count: 1,
    });

    const resetRequest = { accountId: 'a02-reset-target', reason: 'same confirmed reset', requestId: 'same-reset-intent' };
    const resetFirst = invokeInFreshProcess('password-reset', 'POST', resetRequest);
    const resetReplay = invokeInFreshProcess('password-reset', 'POST', resetRequest);
    assert.equal(resetFirst.statusCode, 200);
    assert.equal(resetReplay.statusCode, 200);
    assert.equal(resetReplay.body?.resetCode, resetFirst.body?.resetCode);
    const resetState = await scopedPool.query(`
      select g.account_id, g.created_by, g.code_hash, g.expires_at,
             g.used_at, i.encrypted_code, i.payload_hash
      from password_reset_grants g join password_reset_intents i on i.grant_id = g.id
      where g.account_id = 'a02-reset-target'
    `);
    assert.equal(resetState.rows.length, 1);
    assert.equal(resetState.rows[0].account_id, 'a02-reset-target');
    assert.equal(resetState.rows[0].created_by, 'a02-platform-admin');
    assert.ok(new Date(resetState.rows[0].expires_at).getTime() > Date.now());
    assert.equal(resetState.rows[0].code_hash, createHash('sha256').update(resetFirst.body.resetCode).digest('hex'));
    assert.equal(resetState.rows[0].used_at, null);
    assert.ok(!resetState.rows[0].encrypted_code.includes(resetFirst.body.resetCode));

    const resetMismatch = invokeInFreshProcess('password-reset', 'POST', {
      ...resetRequest, reason: 'changed body with same request id',
    });
    assert.equal(resetMismatch.statusCode, 409);
    const replacement = invokeInFreshProcess('password-reset', 'POST', {
      ...resetRequest, reason: 'separate authorized replacement', requestId: 'new-reset-intent',
    });
    assert.equal(replacement.statusCode, 200);
    const resetGrants = await scopedPool.query(
      `select count(*)::int as n, count(*) filter (where used_at is null)::int as active from password_reset_grants where account_id = 'a02-reset-target'`,
    );
    assert.deepEqual(resetGrants.rows[0], { n: 2, active: 1 });
  } finally {
    delete process.env.A02_T01C_SCOPED_DATABASE_URL;
    if (scopedPool) await scopedPool.end();
    await adminPool.query(`drop schema if exists "${schema}" cascade`);
    await adminPool.end();
  }
});
