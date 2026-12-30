import crypto from 'crypto';
import { sql, sendError, adminSigningSecret, isAuthSessionActive } from '../_db.js';
import { runAdminRequestReceipt } from './admin_request_receipts.js';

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
    return await isAuthSessionActive(payload.sessionId, payload.accountId)
      ? payload
      : false;
  } catch (_) {
    return false;
  }
}

async function assertAdmin(req) {
  const header = req.headers.authorization || req.headers.Authorization || '';
  const token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
  const admin = await verifyAdminToken(token);
  if (!admin) {
    const err = new Error('Admin access is required. Sign in as admin@ventio.');
    err.statusCode = 401;
    throw err;
  }
  return admin;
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

async function updateSubscriber(req, res, admin) {
  const body = bodyOf(req);
  const accountId = requireText(body.accountId || body.account_id, 'Account id');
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

  if (!username) return res.status(400).json({ ok: false, error: 'Username is required.' });
  if (!storeSlug) return res.status(400).json({ ok: false, error: 'Store slug is invalid.' });
  if (storeSlug === 'ventio') return res.status(400).json({ ok: false, error: 'ventio is reserved for platform accounts.' });

  const payload = {
    accountId, username, fullName, accountStatus, storeName, storeSlug,
    storeStatus, plan, subscriptionStatus, devicesLimit, directSyncEnabled,
    trialEndsAtRaw,
  };
  const result = await runAdminRequestReceipt({
    adminAccountId: String(admin.accountId || ''),
    operation: 'subscriber_edit',
    requestId: body.requestId,
    targetAccountId: accountId,
    payloadFingerprint: crypto.createHash('sha256')
      .update(JSON.stringify(payload), 'utf8').digest('hex'),
    execute: async (client) => {
      const accountRows = await client.query(
        `select a.id, a.account_type, s.id as store_id,
                sub.id as subscription_id
           from app_accounts a
           left join app_stores s on s.owner_account_id = a.id
           left join app_subscriptions sub on sub.store_id = s.id
          where a.id = $1 limit 1 for update of a`,
        [accountId],
      );
      if (!accountRows.rows.length) {
        return { statusCode: 404, body: { ok: false, error: 'Subscriber was not found.' } };
      }
      if (String(accountRows.rows[0].account_type || '') === 'platform_admin') {
        return { statusCode: 403, body: { ok: false, error: 'Platform admin accounts cannot be edited here.' } };
      }
      const storeId = String(accountRows.rows[0].store_id || '');
      const subscriptionId = String(accountRows.rows[0].subscription_id || '');
      const userDuplicate = await client.query(
        `select id from app_accounts
          where username = $1 and namespace_slug = $2 and id <> $3 limit 1`,
        [username, storeSlug, accountId],
      );
      if (userDuplicate.rows.length) {
        return { statusCode: 409, body: { ok: false, error: 'This username already exists for the selected store.' } };
      }
      const storeDuplicate = await client.query(
        `select id from app_stores where slug = $1 and id <> $2 limit 1`,
        [storeSlug, storeId],
      );
      if (storeDuplicate.rows.length) {
        return { statusCode: 409, body: { ok: false, error: 'Store name is already used by another subscriber.' } };
      }
      await client.query(
        `update app_accounts
            set username = $1, namespace_slug = $2, full_name = $3,
                status = $4, updated_at = now()
          where id = $5`,
        [username, storeSlug, fullName, accountStatus, accountId],
      );
      if (storeId) {
        await client.query(
          `update app_stores set name = $1, slug = $2, status = $3,
                  updated_at = now() where id = $4`,
          [storeName, storeSlug, storeStatus, storeId],
        );
      }
      if (subscriptionId) {
        await client.query(
          `update app_subscriptions
              set plan = $1, status = $2, devices_limit = $3,
                  direct_sync_enabled = $4, trial_ends_at = $5::timestamptz,
                  updated_at = now()
            where id = $6`,
          [plan, subscriptionStatus, devicesLimit, directSyncEnabled,
            trialEndsAtRaw || null, subscriptionId],
        );
      }
      return {
        statusCode: 200,
        body: { ok: true, message: 'Subscriber updated.' },
      };
    },
  });
  return res.status(result.statusCode).json(result.body);
}

async function deleteSubscriber(req, res, admin) {
  const body = bodyOf(req);
  const accountId = requireText(body.accountId || body.account_id, 'Account id');
  const result = await runAdminRequestReceipt({
    adminAccountId: String(admin.accountId || ''),
    operation: 'subscriber_delete',
    requestId: body.requestId,
    targetAccountId: accountId,
    payloadFingerprint: crypto.createHash('sha256')
      .update(JSON.stringify({ accountId }), 'utf8').digest('hex'),
    execute: async (client) => {
      const rows = await client.query(
        `select a.id, a.account_type, s.id as store_id
           from app_accounts a
           left join app_stores s on s.owner_account_id = a.id
          where a.id = $1 limit 1 for update of a`,
        [accountId],
      );
      if (!rows.rows.length) {
        return { statusCode: 404, body: { ok: false, error: 'Subscriber was not found.' } };
      }
      if (String(rows.rows[0].account_type || '') === 'platform_admin') {
        return { statusCode: 403, body: { ok: false, error: 'Platform admin accounts cannot be deleted here.' } };
      }
      const storeId = String(rows.rows[0].store_id || '');
      if (storeId) {
        for (const table of [
          'bootstrap_snapshot_sections', 'bootstrap_snapshot_jobs',
          'device_pairing_codes', 'host_transfer_requests', 'store_devices',
          'store_host_heartbeats', 'store_recovery_keys',
          'unified_snapshot_chunks',
        ]) {
          await client.query(`delete from ${table} where store_id = $1`, [storeId]);
        }
      }
      await client.query('delete from app_accounts where id = $1', [accountId]);
      return {
        statusCode: 200,
        body: { ok: true, message: 'Subscriber deleted.' },
      };
    },
  });
  return res.status(result.statusCode).json(result.body);
}

export default async function handler(req, res) {
  try {
    await ensureTables();
    const admin = await assertAdmin(req);
    if (req.method === 'GET') return await listSubscribers(res);
    if (req.method === 'PATCH' || req.method === 'PUT') return await updateSubscriber(req, res, admin);
    if (req.method === 'DELETE') return await deleteSubscriber(req, res, admin);
    return res.status(405).json({ ok: false, error: 'Method not allowed' });
  } catch (error) {
    return sendError(res, error);
  }
}
