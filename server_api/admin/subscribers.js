import crypto from 'crypto';
import { sql, sendError, adminSigningSecret, isAuthSessionActive } from '../_db.js';
import { ensurePasswordResetTables } from './password-reset.js';

async function verifyAdminToken(token) {
  const secret = adminSigningSecret();
  const parts = String(token || '').split('.');
  if (parts.length !== 2) return false;
  const [payloadB64, signature] = parts;
  const expected = crypto
    .createHmac('sha256', secret)
    .update(payloadB64)
    .digest('base64url');
  try {
    if (!crypto.timingSafeEqual(Buffer.from(signature), Buffer.from(expected))) return false;
  } catch (_) {
    return false;
  }
  try {
    const payload = JSON.parse(Buffer.from(payloadB64, 'base64url').toString('utf8'));
    if (payload?.type !== 'platform_admin') return false;
    if (String(payload?.namespace || '') !== 'ventio') return false;
    if (Number(payload?.exp || 0) < Math.floor(Date.now() / 1000)) return false;
    return await isAuthSessionActive(payload.sessionId, payload.accountId);
  } catch (_) {
    return false;
  }
}

async function assertAdmin(req) {
  const header = req.headers.authorization || req.headers.Authorization || '';
  const token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
  if (!(await verifyAdminToken(token))) {
    const err = new Error('Admin access is required. Sign in as admin@ventio.');
    err.statusCode = 401;
    throw err;
  }
}

function bodyOf(req) {
  if (req.body && typeof req.body === 'object') return req.body;
  if (typeof req.body === 'string' && req.body.trim()) return JSON.parse(req.body);
  return {};
}

function cleanSlug(input) {
  return String(input || '')
    .trim()
    .toLowerCase()
    .replace(/\s+/g, '')
    .replace(/[^a-z0-9_-]/g, '');
}

function cleanSimple(input) {
  return String(input || '').trim().toLowerCase().replace(/\s+/g, '');
}

function requireText(value, label) {
  const text = String(value || '').trim();
  if (!text) {
    const err = new Error(`${label} is required.`);
    err.statusCode = 400;
    throw err;
  }
  return text;
}

async function ensureTables() {
  await sql`alter table app_accounts add column if not exists namespace_slug text not null default ''`;
  await sql`alter table app_accounts add column if not exists account_type text not null default 'store_owner'`;
  await sql`alter table app_stores add column if not exists slug text`;
  await sql`update app_stores set slug = lower(regexp_replace(name, '[^a-zA-Z0-9_-]+', '', 'g')) where slug is null or slug = ''`;
  await sql`alter table app_stores alter column slug set not null`;
  await sql`create unique index if not exists app_stores_slug_key on app_stores(slug)`;
  await sql`alter table app_subscriptions add column if not exists direct_sync_enabled boolean not null default false`;
  await sql`
    create table if not exists admin_request_receipts (
      account_id text not null,
      operation text not null,
      request_id text not null,
      operation_nonce text not null,
      payload_hash text not null,
      response_json jsonb,
      created_at timestamptz not null default now(),
      primary key (account_id, operation, request_id)
    )
  `;
  await sql`alter table admin_request_receipts add column if not exists operation_nonce text not null default ''`;
}

async function listSubscribers(res) {
  const rows = await sql`
    select
      a.id as account_id,
      a.username,
      a.namespace_slug,
      a.full_name,
      a.account_type,
      a.status as account_status,
      a.created_at as account_created_at,
      s.id as store_id,
      s.slug as store_slug,
      s.name as store_name,
      s.status as store_status,
      sub.id as subscription_id,
      sub.plan,
      sub.status as subscription_status,
      sub.trial_ends_at,
      sub.devices_limit,
      sub.direct_sync_enabled,
      coalesce(dev.device_count, 0) as device_count,
      dev.last_seen_at
    from app_accounts a
    left join app_stores s on s.owner_account_id = a.id
    left join app_subscriptions sub on sub.store_id = s.id
    left join (
      select store_id, count(*)::int as device_count, max(last_seen_at) as last_seen_at
      from store_devices
      where role = 'client' and revoked = false
      group by store_id
    ) dev on dev.store_id = s.id
    where coalesce(a.namespace_slug, '') <> 'ventio'
    order by a.created_at desc
    limit 500
  `;

  const summaryRows = await sql`
    select
      count(*)::int as accounts,
      count(distinct s.id)::int as stores,
      count(*) filter (where sub.status = 'trial')::int as trial_subscriptions,
      count(*) filter (where sub.status = 'active')::int as active_subscriptions,
      count(*) filter (where sub.trial_ends_at is not null and sub.trial_ends_at < now())::int as expired_trials
    from app_accounts a
    left join app_stores s on s.owner_account_id = a.id
    left join app_subscriptions sub on sub.store_id = s.id
    where coalesce(a.namespace_slug, '') <> 'ventio'
  `;

  return res.status(200).json({ ok: true, subscribers: rows, summary: summaryRows[0] || {} });
}

async function updateSubscriber(req, res) {
  const body = bodyOf(req);
  const accountId = requireText(body.accountId || body.account_id, 'Account id');
  const accountRows = await sql`
    select a.id, a.account_type, s.id as store_id, s.slug as store_slug, sub.id as subscription_id
    from app_accounts a
    left join app_stores s on s.owner_account_id = a.id
    left join app_subscriptions sub on sub.store_id = s.id
    where a.id = ${accountId}
    limit 1
  `;
  if (!accountRows.length) return res.status(404).json({ ok: false, error: 'Subscriber was not found.' });
  if (String(accountRows[0].account_type || '') === 'platform_admin') {
    return res.status(403).json({ ok: false, error: 'Platform admin accounts cannot be edited here.' });
  }
  const storeId = String(accountRows[0].store_id || '');
  const subscriptionId = String(accountRows[0].subscription_id || '');

  const username = cleanSimple(body.username);
  const fullName = String(body.fullName ?? body.full_name ?? '').trim();
  const accountStatus = cleanSimple(body.accountStatus ?? body.account_status ?? 'active') || 'active';
  const storeName = requireText(body.storeName ?? body.store_name, 'Store name');
  const storeSlug = cleanSlug(body.storeSlug ?? body.store_slug ?? storeName);
  const storeStatus = cleanSimple(body.storeStatus ?? body.store_status ?? 'active') || 'active';
  const plan = cleanSimple(body.plan || 'trial') || 'trial';
  const subscriptionStatus = cleanSimple(body.subscriptionStatus ?? body.subscription_status ?? 'trial') || 'trial';
  const parsedDevicesLimit = Number.parseInt(String(body.devicesLimit ?? body.devices_limit ?? '2'), 10);
  const devicesLimit = Math.max(0, Number.isFinite(parsedDevicesLimit) ? parsedDevicesLimit : 2);
  const directSyncEnabled = body.directSyncEnabled === true ||
    body.direct_sync_enabled === true ||
    String(body.directSyncEnabled ?? body.direct_sync_enabled ?? '').toLowerCase() === 'true';
  const trialEndsAtRaw = String(body.trialEndsAt ?? body.trial_ends_at ?? '').trim();
  const requestPayload = {
    accountId,
    username,
    fullName,
    accountStatus,
    storeName,
    storeSlug,
    storeStatus,
    plan,
    subscriptionStatus,
    devicesLimit,
    directSyncEnabled,
    trialEndsAt: trialEndsAtRaw,
  };
  const payloadHash = crypto.createHash('sha256')
    .update(JSON.stringify(requestPayload))
    .digest('hex');
  const suppliedRequestId = String(body.requestId || body.request_id || '').trim();
  if (suppliedRequestId.length > 128) {
    return res.status(400).json({ ok: false, error: 'Request id is too long.' });
  }
  // Existing clients do not yet send an ID. A canonical payload key keeps
  // exact repeated PATCH bodies idempotent while a changed body is a new edit.
  const requestId = suppliedRequestId || `auto-${payloadHash}`;
  const operationNonce = crypto.randomBytes(16).toString('hex');

  if (!username) return res.status(400).json({ ok: false, error: 'Username is required.' });
  if (!storeSlug) return res.status(400).json({ ok: false, error: 'Store slug is invalid.' });
  if (storeSlug === 'ventio') return res.status(400).json({ ok: false, error: 'ventio is reserved for platform accounts.' });

  const userDuplicate = await sql`
    select id from app_accounts
    where username = ${username} and namespace_slug = ${storeSlug} and id <> ${accountId}
    limit 1
  `;
  if (userDuplicate.length) return res.status(409).json({ ok: false, error: 'This username already exists for the selected store.' });

  const storeDuplicate = await sql`
    select id from app_stores
    where slug = ${storeSlug} and id <> ${storeId}
    limit 1
  `;
  if (storeDuplicate.length) return res.status(409).json({ ok: false, error: 'Store name is already used by another subscriber.' });

  const updateRows = await sql`
    with target as (
      select id from app_accounts
      where id = ${accountId} and account_type <> 'platform_admin'
      for update
    ),
    receipt as (
      insert into admin_request_receipts
        (account_id, operation, request_id, operation_nonce, payload_hash, response_json)
      select ${accountId}, 'subscriber.update', ${requestId}, ${operationNonce}, ${payloadHash},
             jsonb_build_object('ok', true, 'message', 'Subscriber updated.', 'accountId', ${accountId})
      from target
      on conflict (account_id, operation, request_id)
      do update set request_id = admin_request_receipts.request_id
      returning operation_nonce, payload_hash, response_json
    ),
    updated_account as (
      update app_accounts a
      set username = ${username},
          namespace_slug = ${storeSlug},
          full_name = ${fullName},
          status = ${accountStatus},
          updated_at = now()
      where a.id = ${accountId}
        and exists (
          select 1 from receipt r
          where r.operation_nonce = ${operationNonce} and r.payload_hash = ${payloadHash}
        )
        and (a.username, a.namespace_slug, a.full_name, a.status)
          is distinct from (${username}, ${storeSlug}, ${fullName}, ${accountStatus})
      returning a.id
    ),
    updated_store as (
      update app_stores s
      set name = ${storeName}, slug = ${storeSlug}, status = ${storeStatus}, updated_at = now()
      where s.id = ${storeId}
        and exists (
          select 1 from receipt r
          where r.operation_nonce = ${operationNonce} and r.payload_hash = ${payloadHash}
        )
        and (s.name, s.slug, s.status)
          is distinct from (${storeName}, ${storeSlug}, ${storeStatus})
      returning s.id
    ),
    updated_subscription as (
      update app_subscriptions sub
      set plan = ${plan}, status = ${subscriptionStatus},
          devices_limit = ${devicesLimit}, direct_sync_enabled = ${directSyncEnabled},
          trial_ends_at = case
            when ${trialEndsAtRaw} = '' then null
            else ${trialEndsAtRaw}::timestamptz
          end,
          updated_at = now()
      where sub.id = ${subscriptionId}
        and exists (
          select 1 from receipt r
          where r.operation_nonce = ${operationNonce} and r.payload_hash = ${payloadHash}
        )
        and (sub.plan, sub.status, sub.devices_limit, sub.direct_sync_enabled, sub.trial_ends_at)
          is distinct from (
            ${plan}, ${subscriptionStatus}, ${devicesLimit}, ${directSyncEnabled},
            case when ${trialEndsAtRaw} = '' then null else ${trialEndsAtRaw}::timestamptz end
          )
      returning sub.id
    )
    select r.payload_hash,
           r.response_json,
           t.id as target_id
    from target t
    join receipt r on true
    limit 1
  `;
  const update = updateRows[0];
  if (!update) return res.status(404).json({ ok: false, error: 'Subscriber was not found.' });
  if (String(update.payload_hash || '') !== payloadHash) {
    return res.status(409).json({ ok: false, error: 'Request id was already used for a different subscriber edit.' });
  }
  if (!update.response_json) {
    return res.status(500).json({ ok: false, error: 'Subscriber update could not be confirmed.' });
  }
  return res.status(200).json(update.response_json);
}

async function deleteSubscriber(req, res) {
  const body = bodyOf(req);
  const accountId = requireText(body.accountId || body.account_id, 'Account id');
  await ensurePasswordResetTables();
  const rows = await sql`
    with target as (
      select a.id, a.account_type, s.id as store_id
      from app_accounts a
      left join app_stores s on s.owner_account_id = a.id
      where a.id = ${accountId}
      limit 1
      for update of a
    ),
    deleted_snapshot_sections as (
      delete from bootstrap_snapshot_sections x using target t
      where t.account_type <> 'platform_admin'
        and t.store_id is not null and x.store_id = t.store_id returning 1
    ),
    deleted_snapshot_jobs as (
      delete from bootstrap_snapshot_jobs x using target t
      where t.account_type <> 'platform_admin'
        and t.store_id is not null and x.store_id = t.store_id returning 1
    ),
    deleted_pairing_codes as (
      delete from device_pairing_codes x using target t
      where t.account_type <> 'platform_admin'
        and t.store_id is not null and x.store_id = t.store_id returning 1
    ),
    deleted_transfer_requests as (
      delete from host_transfer_requests x using target t
      where t.account_type <> 'platform_admin'
        and t.store_id is not null and x.store_id = t.store_id returning 1
    ),
    deleted_devices as (
      delete from store_devices x using target t
      where t.account_type <> 'platform_admin'
        and t.store_id is not null and x.store_id = t.store_id returning 1
    ),
    deleted_heartbeats as (
      delete from store_host_heartbeats x using target t
      where t.account_type <> 'platform_admin'
        and t.store_id is not null and x.store_id = t.store_id returning 1
    ),
    deleted_recovery_keys as (
      delete from store_recovery_keys x using target t
      where t.account_type <> 'platform_admin'
        and t.store_id is not null and x.store_id = t.store_id returning 1
    ),
    deleted_snapshot_chunks as (
      delete from unified_snapshot_chunks x using target t
      where t.account_type <> 'platform_admin'
        and t.store_id is not null and x.store_id = t.store_id returning 1
    ),
    deleted_auth_sessions as (
      delete from auth_sessions x using target t
      where t.account_type <> 'platform_admin' and x.account_id = t.id returning 1
    ),
    deleted_reset_grants as (
      delete from password_reset_grants x using target t
      where t.account_type <> 'platform_admin' and x.account_id = t.id returning 1
    ),
    deleted_request_receipts as (
      delete from admin_request_receipts x using target t
      where t.account_type <> 'platform_admin' and x.account_id = t.id returning 1
    ),
    deleted_account as (
      delete from app_accounts a using target t
      where a.id = t.id and t.account_type <> 'platform_admin'
        and (select count(*) from deleted_snapshot_sections) >= 0
        and (select count(*) from deleted_snapshot_jobs) >= 0
        and (select count(*) from deleted_pairing_codes) >= 0
        and (select count(*) from deleted_transfer_requests) >= 0
        and (select count(*) from deleted_devices) >= 0
        and (select count(*) from deleted_heartbeats) >= 0
        and (select count(*) from deleted_recovery_keys) >= 0
        and (select count(*) from deleted_snapshot_chunks) >= 0
        and (select count(*) from deleted_auth_sessions) >= 0
        and (select count(*) from deleted_reset_grants) >= 0
        and (select count(*) from deleted_request_receipts) >= 0
      returning a.id
    )
    select exists (select 1 from target) as target_found,
           exists (select 1 from deleted_account) as deleted
  `;
  if (rows[0]?.target_found && !rows[0]?.deleted) {
    return res.status(403).json({ ok: false, error: 'Platform admin accounts cannot be deleted here.' });
  }
  return res.status(200).json({
    ok: true,
    alreadyAbsent: !rows[0]?.target_found,
    message: rows[0]?.target_found ? 'Subscriber deleted.' : 'Subscriber was already absent.',
  });
}

export default async function handler(req, res) {
  try {
    await ensureTables();
    await assertAdmin(req);
    if (req.method === 'GET') return listSubscribers(res);
    if (req.method === 'PATCH' || req.method === 'PUT') return updateSubscriber(req, res);
    if (req.method === 'DELETE') return deleteSubscriber(req, res);
    return res.status(405).json({ ok: false, error: 'Method not allowed' });
  } catch (error) {
    return sendError(res, error);
  }
}
