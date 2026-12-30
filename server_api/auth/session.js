import {
  accountTokenFromRequest,
  createAuthSession,
  decryptRefreshReplayResult,
  encryptRefreshReplayResult,
  ensureAuthRefreshReceiptsTable,
  ensureAuthSessionsTable,
  hashRefreshToken,
  sql,
  withSqlTransaction,
} from '../_db.js';

function sendError(res, error) {
  const status = Number(error?.statusCode || error?.status || 500);
  return res.status(status).json({ ok: false, error: error?.message || 'Request failed.' });
}

function refreshedSessionResult(row, tokens) {
  const isPlatformNamespace = String(row.namespace_slug || '') === 'ventio' ||
    String(row.account_type || '') === 'platform_admin';
  return {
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
  };
}

async function refreshWithReceipt(refreshToken, requestId) {
  const priorHash = hashRefreshToken(refreshToken);
  return withSqlTransaction(async (tx) => {
    const receiptFor = async () => tx`
      select encrypted_result
      from auth_refresh_replay_receipts
      where prior_refresh_token_hash = ${priorHash}
        and request_id = ${requestId}
        and expires_at > now()
      limit 1
    `;
    const priorReceipts = await receiptFor();
    if (priorReceipts.length) {
      return decryptRefreshReplayResult(priorReceipts[0].encrypted_result);
    }

    const refreshRows = await tx`
      select id, account_id, expires_at, revoked_at
      from auth_sessions
      where refresh_token_hash = ${priorHash}
        and revoked_at is null
        and expires_at > now()
      limit 1
      for update
    `;
    if (!refreshRows.length) {
      // A same-intent transaction may have committed while this request waited
      // on the previous session row lock.
      const committedReceipt = await receiptFor();
      if (committedReceipt.length) {
        return decryptRefreshReplayResult(committedReceipt[0].encrypted_result);
      }
      return null;
    }
    const refreshSession = refreshRows[0];
    const accountRows = await tx`
      select a.id as account_id, a.username, a.namespace_slug, a.account_type,
             s.id as store_id, s.branch_id, s.slug as store_slug, s.name as store_name,
             sub.status as subscription_status, sub.trial_ends_at, sub.devices_limit,
             sub.direct_sync_enabled
      from app_accounts a
      left join app_stores s on s.owner_account_id = a.id and s.slug = a.namespace_slug
      left join app_subscriptions sub on sub.store_id = s.id
      where a.id = ${refreshSession.account_id}
      limit 1
    `;
    if (!accountRows.length) return { error: 'Account session was not found.', status: 404 };

    const row = accountRows[0];
    const tokens = await createAuthSession({
      accountId: row.account_id,
      username: row.username,
      namespace: row.namespace_slug,
      storeId: row.store_id || '',
      branchId: row.branch_id || '',
      accountType: row.account_type || 'store_owner',
      sqlClient: tx,
    });
    const result = refreshedSessionResult(row, tokens);
    const encryptedResult = encryptRefreshReplayResult(result);
    await tx`
      update auth_sessions
      set revoked_at = coalesce(revoked_at, now())
      where id = ${refreshSession.id}
    `;
    await tx`
      insert into auth_refresh_replay_receipts
        (prior_refresh_token_hash, request_id, encrypted_result, expires_at)
      values (${priorHash}, ${requestId}, ${encryptedResult}, now() + interval '30 days')
      on conflict (prior_refresh_token_hash, request_id) do nothing
    `;
    const savedReceipt = await receiptFor();
    if (!savedReceipt.length) throw new Error('Account refresh receipt was not committed.');
    return decryptRefreshReplayResult(savedReceipt[0].encrypted_result);
  });
}

export default async function handler(req, res) {
  try {
    if (req.method !== 'GET' && req.method !== 'POST') {
      res.setHeader('Allow', 'GET, POST, OPTIONS');
      return res.status(405).json({ ok: false, error: 'Method not allowed.' });
    }

    if (req.method === 'POST') {
      const body = req.body || {};
      const refreshToken = String(body.refreshToken || body.refresh_token || '').trim();
      if (!refreshToken) {
        return res.status(400).json({ ok: false, error: 'refreshToken is required.' });
      }
      const requestId = String(body.requestId || body.request_id || '').trim() ||
        `auth-refresh-${hashRefreshToken(refreshToken)}`;
      if (requestId.length > 160) {
        return res.status(400).json({ ok: false, error: 'requestId is too long.' });
      }
      await ensureAuthSessionsTable();
      await ensureAuthRefreshReceiptsTable();
      const result = await refreshWithReceipt(refreshToken, requestId);
      if (result == null) {
        return res.status(401).json({ ok: false, error: 'Invalid or expired refresh token.' });
      }
      if (result.error) return res.status(result.status || 500).json({ ok: false, error: result.error });
      return res.status(200).json(result);
    }

    const payload = await accountTokenFromRequest(req);
    if (!payload) {
        return res.status(401).json({ ok: false, error: 'Invalid or missing account session.' });
      }
    const rows = await sql`
      select a.id as account_id, a.username, a.namespace_slug, a.account_type,
             s.id as store_id, s.branch_id, s.slug as store_slug, s.name as store_name,
             sub.status as subscription_status, sub.trial_ends_at, sub.devices_limit,
             sub.direct_sync_enabled
      from app_accounts a
      left join app_stores s on s.owner_account_id = a.id and s.slug = a.namespace_slug
      left join app_subscriptions sub on sub.store_id = s.id
      where a.id = ${payload.accountId}
      limit 1
    `;
    if (!rows.length) return res.status(404).json({ ok: false, error: 'Account session was not found.' });
    const row = rows[0];
    if (String(payload.storeId || '') && String(row.store_id || '') !== String(payload.storeId || '')) {
      return res.status(403).json({ ok: false, error: 'This account is not allowed to access the requested store.' });
    }
    const tokens = await createAuthSession({
      accountId: row.account_id,
      username: row.username,
      namespace: row.namespace_slug,
      storeId: row.store_id || '',
      branchId: row.branch_id || '',
      accountType: row.account_type || 'store_owner',
    });
    return res.status(200).json(refreshedSessionResult(row, tokens));
  } catch (error) {
    return sendError(res, error);
  }
}
