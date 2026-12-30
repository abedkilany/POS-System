import crypto from 'crypto';
import pg from 'pg';
import { sql, sendError } from '../_db.js';
import { ensurePasswordResetTables } from '../admin/password-reset.js';

const { Pool } = pg;
const pool = new Pool({ connectionString: process.env.DATABASE_URL });

function bodyOf(req) {
  if (req.body && typeof req.body === 'object') return req.body;
  if (typeof req.body === 'string' && req.body.trim()) return JSON.parse(req.body);
  return {};
}

function hashCode(code) {
  return crypto.createHash('sha256').update(String(code), 'utf8').digest('hex');
}

function hashPassword(password) {
  const iterations = 120000;
  const salt = crypto.randomBytes(16).toString('hex');
  const hash = crypto.pbkdf2Sync(String(password), salt, iterations, 32, 'sha256').toString('hex');
  return `pbkdf2_sha256$${iterations}$${salt}$${hash}`;
}

function parseLoginName(value) {
  const parts = String(value || '').trim().toLowerCase().split('@');
  if (parts.length !== 2 || !parts[0] || !parts[1]) return null;
  return { username: parts[0], storeSlug: parts[1] };
}

export default async function handler(req, res) {
  try {
    if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'Method not allowed.' });
    await ensurePasswordResetTables();
    const body = bodyOf(req);
    const requestId = String(req.headers?.['idempotency-key'] || body.requestId || '').trim();
    const loginName = parseLoginName(body.loginName || body.login_name);
    const code = String(body.resetCode || body.reset_code || '').trim().toUpperCase();
    const newPassword = String(body.newPassword || body.new_password || '');
    if (!loginName || !code || !newPassword || !requestId || requestId.length > 160) {
      return res.status(400).json({ ok: false, error: 'Login name, reset code, and new password are required.' });
    }
    if (newPassword.length < 6) return res.status(400).json({ ok: false, error: 'New password must be at least 6 characters.' });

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
      .update(JSON.stringify({ codeHash: hashCode(code), newPassword }), 'utf8').digest('hex');
    const client = await pool.connect();
    try {
      await client.query('begin');
      const rows = await client.query(`
        select g.id as grant_id, a.id, a.username, a.account_type,
               s.id as store_id, s.branch_id, s.slug as store_slug, s.name as store_name
        from password_reset_grants g
        join app_accounts a on a.id = g.account_id
        left join app_stores s on s.owner_account_id = a.id
        where g.code_hash = $1
          and a.username = $2
          and coalesce(a.namespace_slug, s.slug, '') = $3
        limit 1
        for update of a
      `, [hashCode(code), loginName.username, loginName.storeSlug]);
      if (!rows.rows.length) {
        await client.query('rollback');
        return res.status(400).json({ ok: false, error: 'The reset code is invalid or expired.' });
      }
      const row = rows.rows[0];
      const receipts = await client.query(`
        select request_fingerprint, response_json from auth_operation_receipts
        where account_id = $1 and operation = 'support-password-reset' and request_id = $2
      `, [row.id, requestId]);
      if (receipts.rows.length) {
        await client.query('commit');
        if (receipts.rows[0].request_fingerprint !== fingerprint) {
          return res.status(409).json({ ok: false, error: 'Request ID was already used for a different password reset.' });
        }
        return res.status(200).json(receipts.rows[0].response_json);
      }
      const consumed = await client.query(`
        update password_reset_grants set used_at = now()
        where id = $1 and used_at is null and expires_at > now() returning id
      `, [row.grant_id]);
      if (!consumed.rows.length) {
        await client.query('rollback');
        return res.status(400).json({ ok: false, error: 'The reset code is invalid or expired.' });
      }
      const response = {
        ok: true,
        message: 'Password reset successfully.',
        accountId: row.id,
        storeId: row.store_id || '',
        branchId: row.branch_id || '',
        username: row.username || '',
        storeSlug: row.store_slug || loginName.storeSlug,
        storeName: row.store_name || '',
        loginName: `${row.username}@${row.store_slug || loginName.storeSlug}`,
        accountType: row.account_type || 'store_owner',
      };
      await client.query('update app_accounts set password_hash = $1, updated_at = now() where id = $2', [hashPassword(newPassword), row.id]);
      await client.query('update auth_sessions set revoked_at = coalesce(revoked_at, now()) where account_id = $1 and revoked_at is null', [row.id]);
      await client.query(`
        insert into auth_operation_receipts (account_id, operation, request_id, request_fingerprint, response_json)
        values ($1, 'support-password-reset', $2, $3, $4::jsonb)
      `, [row.id, requestId, fingerprint, JSON.stringify(response)]);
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

