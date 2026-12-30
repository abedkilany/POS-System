import crypto from 'crypto';
import pg from 'pg';
import { accountTokenFromRequest, sql } from '../_db.js';

const { Pool } = pg;
const pool = new Pool({ connectionString: process.env.DATABASE_URL });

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

    const body = req.body || {};
    const requestId = String(req.headers?.['idempotency-key'] || body.requestId || '').trim();
    const currentPassword = String(body.currentPassword || body.current_password || '');
    const newPassword = String(body.newPassword || body.new_password || '');

    if (!requestId || requestId.length > 160) {
      return res.status(400).json({ ok: false, error: 'A valid password-change request ID is required.' });
    }

    if (!currentPassword || !newPassword) {
      return res.status(400).json({ ok: false, error: 'Current password and new password are required.' });
    }
    if (newPassword.length < 6) {
      return res.status(400).json({ ok: false, error: 'New password must be at least 6 characters.' });
    }
    if (currentPassword === newPassword) {
      return res.status(400).json({ ok: false, error: 'New password must be different from the current password.' });
    }

    await sql`
      create table if not exists auth_operation_receipts (
        account_id text not null,
        operation text not null,
        request_id text not null,
        request_fingerprint text not null,
        response_json jsonb not null,
        created_at timestamptz not null default now(),
        primary key (account_id, operation, request_id)
      )
    `;
    const fingerprint = crypto.createHash('sha256')
      .update(JSON.stringify({ currentPassword, newPassword }), 'utf8').digest('hex');
    const client = await pool.connect();
    try {
      await client.query('begin');
      const accountId = String(payload.accountId || '');
      const rows = await client.query(`
        select a.id, a.username, a.full_name, a.namespace_slug, a.password_hash, a.status, a.account_type,
               s.id as store_id, s.slug as store_slug, s.name as store_name, s.branch_id
        from app_accounts a
        left join app_stores s on s.owner_account_id = a.id
        where a.id = $1
        limit 1
        for update of a
      `, [accountId]);
      if (!rows.rows.length) {
        await client.query('rollback');
        return res.status(404).json({ ok: false, error: 'Account was not found.' });
      }
      const row = rows.rows[0];
      if (String(row.status || '') !== 'active') {
        await client.query('rollback');
        return res.status(403).json({ ok: false, error: 'Account is not active.' });
      }
      const receipts = await client.query(`
        select request_fingerprint, response_json from auth_operation_receipts
        where account_id = $1 and operation = 'change-password' and request_id = $2
      `, [accountId, requestId]);
      if (receipts.rows.length) {
        await client.query('commit');
        if (receipts.rows[0].request_fingerprint !== fingerprint) {
          return res.status(409).json({ ok: false, error: 'Request ID was already used for a different password change.' });
        }
        return res.status(200).json(receipts.rows[0].response_json);
      }
      if (!verifyPassword(currentPassword, row.password_hash)) {
        await client.query('rollback');
        return res.status(401).json({ ok: false, error: 'Current password is incorrect.' });
      }

      const storeSlug = row.store_slug || row.namespace_slug || '';
      const response = {
        ok: true,
        message: 'Password changed successfully.',
        accountId: row.id,
        storeId: row.store_id || String(payload.storeId || ''),
        branchId: row.branch_id || String(payload.branchId || ''),
        username: row.username || '',
        storeSlug,
        storeName: row.store_name || '',
        loginName: storeSlug ? `${row.username}@${storeSlug}` : row.username || '',
        accountType: row.account_type || 'store_owner',
        directSyncEnabled: false,
      };
      await client.query('update app_accounts set password_hash = $1, updated_at = now() where id = $2', [hashPassword(newPassword), accountId]);
      // Revoke every other session in the same commit. The active session is
      // retained so a response-loss replay can read its durable receipt.
      await client.query(`
        update auth_sessions
        set revoked_at = coalesce(revoked_at, now())
        where account_id = $1 and id <> $2 and revoked_at is null
      `, [accountId, String(payload.sessionId || '')]);
      await client.query(`
        insert into auth_operation_receipts (account_id, operation, request_id, request_fingerprint, response_json)
        values ($1, 'change-password', $2, $3, $4::jsonb)
      `, [accountId, requestId, fingerprint, JSON.stringify(response)]);
      await client.query('commit');
      return res.status(200).json(response);
    } catch (error) {
      await client.query('rollback');
      throw error;
    } finally {
      client.release();
    }
  } catch (error) {
    return sendError(res, error);
  }
}
