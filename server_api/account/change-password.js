import crypto from 'crypto';
import {
  accountSigningSecret,
  accountTokenFromRequest,
  protectReplayReceipt,
  sql,
  unprotectReplayReceipt,
  withTransaction,
} from '../_db.js';

function sendError(res, error) {
  const status = Number(error?.statusCode || error?.status || 500);
  return res.status(status).json({ ok: false, error: error?.message || 'Request failed.' });
}

function verifyPassword(password, encoded) {
  const parts = String(encoded || '').split('$');
  if (parts.length !== 4 || parts[0] !== 'pbkdf2_sha256') return false;
  const iterations = Number(parts[1]);
  const salt = parts[2];
  const expected = parts[3];
  const actual = crypto.pbkdf2Sync(String(password), salt, iterations, 32, 'sha256').toString('hex');
  try {
    const a = Buffer.from(actual, 'hex');
    const b = Buffer.from(expected, 'hex');
    return a.length === b.length && crypto.timingSafeEqual(a, b);
  } catch (_) {
    return false;
  }
}

function hashPassword(password) {
  const iterations = 120000;
  const salt = crypto.randomBytes(16).toString('hex');
  const hash = crypto.pbkdf2Sync(String(password), salt, iterations, 32, 'sha256').toString('hex');
  return `pbkdf2_sha256$${iterations}$${salt}$${hash}`;
}

function fingerprint(accountId, storeId, branchId, currentPassword, newPassword) {
  return crypto.createHmac('sha256', accountSigningSecret())
    .update(JSON.stringify({ accountId, storeId, branchId, currentPassword, newPassword }))
    .digest('hex');
}

function responseFor(row, accountId, storeId, branchId) {
  const storeSlug = row.store_slug || row.namespace_slug || '';
  return {
    ok: true,
    message: 'Password changed successfully.',
    accountId,
    storeId,
    branchId,
    username: row.username || '',
    storeSlug,
    storeName: row.store_name || '',
    loginName: storeSlug ? `${row.username}@${storeSlug}` : row.username || '',
    accountType: row.account_type || 'store_owner',
    directSyncEnabled: false,
  };
}

async function ensurePasswordReceiptsTable() {
  await sql`
    create table if not exists account_password_change_receipts (
      account_id text not null,
      store_id text not null,
      branch_id text not null,
      request_id text not null,
      request_fingerprint text not null,
      protected_response text,
      created_at timestamptz not null default now(),
      expires_at timestamptz not null default (now() + interval '30 days'),
      primary key (account_id, store_id, branch_id, request_id)
    )
  `;
}

export default async function handler(req, res) {
  try {
    if (req.method !== 'POST') {
      res.setHeader('Allow', 'POST, OPTIONS');
      return res.status(405).json({ ok: false, error: 'Method not allowed.' });
    }

    const payload = await accountTokenFromRequest(req);
    if (!payload) {
      return res.status(401).json({ ok: false, error: 'Invalid or missing account session.' });
    }
    if (payload.type !== 'store_account') {
      return res.status(403).json({ ok: false, error: 'Only a store owner account can change this password.' });
    }

    const body = req.body || {};
    const currentPassword = String(body.currentPassword || body.current_password || '');
    const newPassword = String(body.newPassword || body.new_password || '');
    const requestId = String(body.requestId || body.request_id || '').trim();
    const accountId = String(payload.accountId || '').trim();
    const requestedStoreId = String(body.storeId || body.store_id || '').trim();
    const requestedBranchId = String(body.branchId || body.branch_id || '').trim();

    if (!currentPassword || !newPassword) {
      return res.status(400).json({ ok: false, error: 'Current password and new password are required.' });
    }
    if (!requestId || requestId.length > 128) {
      return res.status(400).json({ ok: false, error: 'A valid password change requestId is required.' });
    }
    if (newPassword.length < 6) {
      return res.status(400).json({ ok: false, error: 'New password must be at least 6 characters.' });
    }
    if (currentPassword === newPassword) {
      return res.status(400).json({ ok: false, error: 'New password must be different from the current password.' });
    }

    await ensurePasswordReceiptsTable();
    const outcome = await withTransaction(async (client) => {
      const locked = await client.query(
        `select a.id, a.username, a.full_name, a.namespace_slug, a.password_hash,
                a.status, a.account_type, s.id as store_id, s.slug as store_slug,
                s.name as store_name, s.branch_id
         from app_accounts a
         left join app_stores s on s.owner_account_id = a.id
         where a.id = $1
           and (s.id = nullif($2, '') or s.id is null)
         limit 1
         for update of a`,
        [accountId, String(payload.storeId || '')],
      );
      if (!locked.rows.length) return { status: 404, error: 'Account was not found.' };
      const row = locked.rows[0];
      if (String(row.status || '') !== 'active') {
        return { status: 403, error: 'Account is not active.' };
      }
      const storeId = String(row.store_id || payload.storeId || '').trim();
      const branchId = String(row.branch_id || payload.branchId || '').trim();
      if ((requestedStoreId && requestedStoreId !== storeId) ||
          (requestedBranchId && requestedBranchId !== branchId)) {
        return { status: 403, error: 'Account scope does not match this password change.' };
      }
      const requestFingerprint = fingerprint(
        accountId, storeId, branchId, currentPassword, newPassword,
      );
      const inserted = await client.query(
        `insert into account_password_change_receipts (
           account_id, store_id, branch_id, request_id, request_fingerprint, protected_response
         ) values ($1, $2, $3, $4, $5, null)
         on conflict (account_id, store_id, branch_id, request_id) do nothing
         returning request_id`,
        [accountId, storeId, branchId, requestId, requestFingerprint],
      );
      const receipts = await client.query(
        `select request_fingerprint, protected_response, expires_at
         from account_password_change_receipts
         where account_id = $1 and store_id = $2 and branch_id = $3 and request_id = $4
         for update`,
        [accountId, storeId, branchId, requestId],
      );
      const receipt = receipts.rows[0];
      if (!receipt || receipt.request_fingerprint !== requestFingerprint) {
        return { status: 409, error: 'Password change requestId was already used with a different request.' };
      }
      const receiptScope = JSON.stringify([accountId, storeId, branchId, requestId]);
      if (inserted.rowCount === 0) {
        const expiresAt = new Date(receipt.expires_at || '').getTime();
        if (!receipt.protected_response || !Number.isFinite(expiresAt) || expiresAt <= Date.now()) {
          return { status: 409, error: 'Password change receipt is incomplete or expired.' };
        }
        try {
          return {
            status: 200,
            response: unprotectReplayReceipt(receipt.protected_response, {
              operation: 'account_owner_password_change', scopeKey: receiptScope,
            }),
          };
        } catch (_) {
          return { status: 409, error: 'Password change receipt could not be verified.' };
        }
      }
      if (!verifyPassword(currentPassword, row.password_hash)) {
        await client.query(
          `delete from account_password_change_receipts
           where account_id = $1 and store_id = $2 and branch_id = $3 and request_id = $4`,
          [accountId, storeId, branchId, requestId],
        );
        return { status: 401, error: 'Current password is incorrect.' };
      }
      await client.query(
        `update app_accounts set password_hash = $2, updated_at = now() where id = $1`,
        [accountId, hashPassword(newPassword)],
      );
      await client.query(
        `update auth_sessions set revoked_at = coalesce(revoked_at, now())
         where account_id = $1 and id <> $2 and revoked_at is null`,
        [accountId, String(payload.sessionId || '')],
      );
      const response = responseFor(row, accountId, storeId, branchId);
      await client.query(
        `update account_password_change_receipts set protected_response = $5
         where account_id = $1 and store_id = $2 and branch_id = $3 and request_id = $4`,
        [accountId, storeId, branchId, requestId, protectReplayReceipt(response, {
          operation: 'account_owner_password_change', scopeKey: receiptScope,
        })],
      );
      return { status: 200, response };
    });
    if (outcome.response) return res.status(outcome.status).json(outcome.response);
    return res.status(outcome.status).json({ ok: false, error: outcome.error });
  } catch (error) {
    return sendError(res, error);
  }
}
