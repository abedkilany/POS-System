import crypto from 'crypto';
import {
  accountTokenFromRequest,
  createAuthSession,
  ensureAuthSessionsTable,
  findRefreshSession,
  protectReplayReceipt,
  revokeAuthSession,
  sql,
  unprotectReplayReceipt,
  withTransaction,
} from '../_db.js';

function sendError(res, error) {
  const status = Number(error?.statusCode || error?.status || 500);
  return res.status(status).json({ ok: false, error: error?.message || 'Request failed.' });
}

async function ensureRefreshReceiptTable() {
  await ensureAuthSessionsTable();
  await sql`
    create table if not exists auth_session_refresh_receipts (
      request_id_hash text primary key,
      request_fingerprint text not null,
      account_id text not null,
      store_id text not null default '',
      branch_id text not null default '',
      result_session_id text not null,
      encrypted_result text not null,
      expires_at timestamptz not null,
      created_at timestamptz not null default now()
    )
  `;
  await sql`alter table auth_session_refresh_receipts
    add column if not exists store_id text not null default ''`;
  await sql`alter table auth_session_refresh_receipts
    add column if not exists branch_id text not null default ''`;
  await sql`create index if not exists idx_auth_session_refresh_receipts_expiry
    on auth_session_refresh_receipts (expires_at)`;
}

function sha256(value) {
  return crypto.createHash('sha256').update(String(value)).digest('hex');
}

function accountProfile(row) {
  const isPlatformNamespace = String(row.namespace_slug || '') === 'ventio';
  return {
    accountId: row.account_id,
    storeId: row.store_id || '',
    branchId: row.branch_id || '',
    username: row.username,
    storeSlug: row.store_slug || row.namespace_slug || '',
    storeName: row.store_name || '',
    loginName: `${row.username}@${row.namespace_slug}`,
    accountType: isPlatformNamespace ? 'platform_admin' : (row.account_type || 'store_owner'),
    subscriptionStatus: row.subscription_status || '',
    trialEndsAt: row.trial_ends_at ? new Date(row.trial_ends_at).toISOString() : null,
    devicesLimit: row.devices_limit == null ? null : Number(row.devices_limit),
    directSyncEnabled: row.direct_sync_enabled === true,
  };
}

async function readAccountProfile(client, accountId) {
  const result = await client.query(
    `select a.id as account_id, a.username, a.namespace_slug, a.account_type, a.status as account_status,
            s.id as store_id, s.branch_id, s.slug as store_slug, s.name as store_name, s.status as store_status,
            sub.status as subscription_status, sub.trial_ends_at, sub.devices_limit, sub.direct_sync_enabled
     from app_accounts a
     left join app_stores s on s.owner_account_id = a.id and s.slug = a.namespace_slug
     left join app_subscriptions sub on sub.store_id = s.id
     where a.id = $1
     limit 1`,
    [accountId],
  );
  return result.rows[0] || null;
}

function refreshResult(profile, tokens) {
  return {
    ok: true,
    message: 'Online account session refreshed.',
    ...profile,
    adminToken: tokens.adminToken,
    accountToken: tokens.accountToken,
    refreshToken: tokens.refreshToken,
  };
}

function accessTokenExpiresAt(token) {
  const encodedPayload = String(token || '').split('.')[1];
  const payload = JSON.parse(Buffer.from(encodedPayload, 'base64url').toString('utf8'));
  const expiresAt = Number(payload.exp || 0);
  if (!Number.isFinite(expiresAt) || expiresAt <= 0) {
    throw new Error('Refreshed access token has no valid expiry.');
  }
  return new Date(expiresAt * 1000).toISOString();
}

async function refreshWithReceipt({ refreshToken, requestId, requestPayload }) {
  await ensureRefreshReceiptTable();
  const requestIdHash = sha256(requestId);
  const requestFingerprint = sha256(refreshToken);
  return withTransaction(async (client) => {
    // Serialize the same intent before checking or creating its receipt.
    await client.query(
      'select pg_advisory_xact_lock(hashtextextended($1, 0))',
      [requestIdHash],
    );
    const receiptResult = await client.query(
      `select request_fingerprint, account_id, store_id, branch_id, result_session_id, encrypted_result, expires_at
       from auth_session_refresh_receipts
       where request_id_hash = $1
       limit 1`,
      [requestIdHash],
    );
    if (receiptResult.rows.length) {
      const receipt = receiptResult.rows[0];
      if (receipt.request_fingerprint !== requestFingerprint) {
        const error = new Error('Refresh request ID was reused with a different payload.');
        error.statusCode = 409;
        throw error;
      }
      if (new Date(receipt.expires_at).getTime() <= Date.now()) {
        const error = new Error('Refresh receipt has expired. Sign in again.');
        error.statusCode = 401;
        throw error;
      }
      const active = await client.query(
        `select id from auth_sessions
         where id = $1 and account_id = $2 and revoked_at is null and expires_at > now()
         limit 1`,
        [receipt.result_session_id, receipt.account_id],
      );
      if (!active.rows.length) {
        const error = new Error('Refreshed session is no longer active. Sign in again.');
        error.statusCode = 401;
        throw error;
      }
      const profile = await readAccountProfile(client, receipt.account_id);
      if (!profile || profile.account_status !== 'active' ||
          (profile.store_id && profile.store_status !== 'active')) {
        const error = new Error('Account session is no longer authorized.');
        error.statusCode = 403;
        throw error;
      }
      const scopeKey = JSON.stringify([
        receipt.account_id,
        receipt.store_id,
        receipt.branch_id,
        requestIdHash,
      ]);
      const cached = unprotectReplayReceipt(receipt.encrypted_result, {
        operation: 'auth_session_refresh',
        scopeKey,
      });
      if (cached.accountId !== String(requestPayload?.accountId || cached.accountId) ||
          cached.storeId !== (profile.store_id || '') ||
          cached.branchId !== (profile.branch_id || '') ||
          (requestPayload?.storeId && cached.storeId !== String(requestPayload.storeId)) ||
          (requestPayload?.branchId && cached.branchId !== String(requestPayload.branchId))) {
        const error = new Error('Account scope changed; sign in again.');
        error.statusCode = 403;
        throw error;
      }
      return {
        ...cached,
        subscriptionStatus: profile.subscription_status || '',
        trialEndsAt: profile.trial_ends_at
          ? new Date(profile.trial_ends_at).toISOString()
          : null,
        devicesLimit: profile.devices_limit == null ? null : Number(profile.devices_limit),
        directSyncEnabled: profile.direct_sync_enabled === true,
      };
    }

    const oldSessionResult = await client.query(
      `select id, account_id, expires_at
       from auth_sessions
       where refresh_token_hash = $1 and revoked_at is null and expires_at > now()
       limit 1
       for update`,
      [sha256(refreshToken)],
    );
    if (!oldSessionResult.rows.length) {
      const error = new Error('Invalid or expired refresh token.');
      error.statusCode = 401;
      throw error;
    }
    const oldSession = oldSessionResult.rows[0];
    const profileRow = await readAccountProfile(client, oldSession.account_id);
    if (!profileRow || profileRow.account_status !== 'active' ||
        (profileRow.store_id && profileRow.store_status !== 'active')) {
      const error = new Error('Account session is no longer authorized.');
      error.statusCode = 403;
      throw error;
    }
    const requestedAccountId = requestPayload?.accountId;
    const requestedStoreId = requestPayload?.storeId;
    const requestedBranchId = requestPayload?.branchId;
    if ((requestedAccountId && String(requestedAccountId) !== String(oldSession.account_id)) ||
        (requestedStoreId && String(requestedStoreId) !== String(profileRow.store_id || '')) ||
        (requestedBranchId && String(requestedBranchId) !== String(profileRow.branch_id || ''))) {
      const error = new Error('Refresh request scope does not match the session.');
      error.statusCode = 403;
      throw error;
    }
    const profile = accountProfile(profileRow);
    const tokens = await createAuthSession({
      accountId: profileRow.account_id,
      username: profileRow.username,
      namespace: profileRow.namespace_slug,
      storeId: profileRow.store_id || '',
      branchId: profileRow.branch_id || '',
      accountType: profile.accountType,
      client,
    });
    await client.query(
      'update auth_sessions set revoked_at = coalesce(revoked_at, now()) where id = $1',
      [oldSession.id],
    );
    const result = refreshResult(profile, tokens);
    const scopeKey = JSON.stringify([
      profileRow.account_id,
      profileRow.store_id || '',
      profileRow.branch_id || '',
      requestIdHash,
    ]);
    const protectedResult = protectReplayReceipt(result, {
      operation: 'auth_session_refresh',
      scopeKey,
    });
    // The receipt contains a 15-minute access token, so it cannot outlive that
    // token even though the rotated refresh session remains valid longer.
    const accessExpiresAt = accessTokenExpiresAt(tokens.accountToken);
    await client.query(
      `insert into auth_session_refresh_receipts
         (request_id_hash, request_fingerprint, account_id, store_id, branch_id, result_session_id, encrypted_result, expires_at)
       select $1, $2, $3, $4, $5, $6, $7, least(expires_at, $8::timestamptz)
       from auth_sessions where id = $6`,
      [
        requestIdHash,
        requestFingerprint,
        profileRow.account_id,
        profileRow.store_id || '',
        profileRow.branch_id || '',
        tokens.sessionId,
        protectedResult,
        accessExpiresAt,
      ],
    );
    return result;
  });
}

export default async function handler(req, res) {
  try {
    if (req.method !== 'GET' && req.method !== 'POST') {
      res.setHeader('Allow', 'GET, POST, OPTIONS');
      return res.status(405).json({ ok: false, error: 'Method not allowed.' });
    }

    let payload = await accountTokenFromRequest(req);
    let refreshSession = null;
    if (req.method === 'POST') {
      const body = req.body || {};
      const refreshToken = String(body.refreshToken || body.refresh_token || '').trim();
      const requestId = String(body.requestId || body.request_id || '').trim();
      if (requestId) {
        if (requestId.length > 128) {
          return res.status(400).json({ ok: false, error: 'requestId is too long.' });
        }
        const result = await refreshWithReceipt({
          refreshToken,
          requestId,
          requestPayload: body,
        });
        return res.status(200).json(result);
      }
      refreshSession = await findRefreshSession(refreshToken);
      if (!refreshSession) {
        return res.status(401).json({ ok: false, error: 'Invalid or expired refresh token.' });
      }
      if (payload && payload.sessionId !== refreshSession.id) payload = null;
      await revokeAuthSession(refreshSession.id);
    }
    if (!payload) {
      if (!refreshSession) {
        return res.status(401).json({ ok: false, error: 'Invalid or missing account session.' });
      }
    }

    const accountId = String(refreshSession?.account_id || payload?.accountId || '');
    const rows = await sql`
      select a.id as account_id, a.username, a.namespace_slug, a.account_type,
             s.id as store_id, s.branch_id, s.slug as store_slug, s.name as store_name,
             sub.status as subscription_status, sub.trial_ends_at, sub.devices_limit, sub.direct_sync_enabled
      from app_accounts a
      left join app_stores s on s.owner_account_id = a.id and s.slug = a.namespace_slug
      left join app_subscriptions sub on sub.store_id = s.id
      where a.id = ${accountId}
      limit 1
    `;
    if (!rows.length) {
      return res.status(404).json({ ok: false, error: 'Account session was not found.' });
    }

    const row = rows[0];
    if (String(payload?.storeId || '') && String(row.store_id || '') !== String(payload.storeId || '')) {
      return res.status(403).json({ ok: false, error: 'This account is not allowed to access the requested store.' });
    }

    const isPlatformNamespace = String(row.namespace_slug || '') === 'ventio';
    const tokens = await createAuthSession({
      accountId: row.account_id,
      username: row.username,
      namespace: row.namespace_slug,
      storeId: row.store_id || '',
      branchId: row.branch_id || '',
      accountType: row.account_type || 'store_owner',
    });
    return res.status(200).json({
      ok: true,
      message: 'Online account session refreshed.',
      accountId: row.account_id,
      storeId: row.store_id || '',
      branchId: row.branch_id || '',
      username: row.username,
      storeSlug: row.store_slug || row.namespace_slug || '',
      storeName: row.store_name || '',
      loginName: `${row.username}@${row.namespace_slug}`,
      accountType: isPlatformNamespace ? 'platform_admin' : (row.account_type || 'store_owner'),
      subscriptionStatus: row.subscription_status || '',
      trialEndsAt: row.trial_ends_at ? new Date(row.trial_ends_at).toISOString() : null,
      devicesLimit: row.devices_limit == null ? null : Number(row.devices_limit),
      directSyncEnabled: row.direct_sync_enabled === true,
      adminToken: tokens.adminToken,
      accountToken: tokens.accountToken,
      refreshToken: tokens.refreshToken,
    });
  } catch (error) {
    return sendError(res, error);
  }
}
