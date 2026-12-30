import crypto from 'crypto';
import { sql, sendError, withTransaction } from '../_db.js';
import { verifyPassword } from './login.js';
import { ensurePasswordResetTables } from '../admin/password-reset.js';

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

function resetResult(row, slug) {
  return {
    ok: true,
    message: 'Password reset successfully.',
    accountId: row.id,
    storeId: row.store_id || '',
    branchId: row.branch_id || '',
    username: row.username,
    storeSlug: row.store_slug || slug,
    storeName: row.store_name || '',
    loginName: `${row.username}@${row.store_slug || slug}`,
    accountType: row.account_type || 'store_owner',
  };
}

export default async function handler(req, res) {
  try {
    if (req.method !== 'POST') {
      return res.status(405).json({ ok: false, error: 'Method not allowed.' });
    }
    const body = bodyOf(req);
    const loginName = parseLoginName(body.loginName || body.login_name);
    const code = String(body.resetCode || body.reset_code || '').trim().toUpperCase();
    const newPassword = String(body.newPassword || body.new_password || '');
    const requestId = String(body.requestId || '').trim();
    if (!loginName || !code || newPassword.length < 6) {
      return res.status(400).json({
        ok: false, error: 'Login name, reset code, and a new password of at least 6 characters are required.',
      });
    }
    if (requestId && !/^[A-Za-z0-9_-]{16,128}$/.test(requestId)) {
      return res.status(400).json({ ok: false, error: 'Reset request ID is invalid.' });
    }

    await ensurePasswordResetTables();
    await sql`alter table password_reset_grants add column if not exists completion_request_id text not null default ''`;
    await sql`alter table password_reset_grants add column if not exists completion_result jsonb`;
    const result = await withTransaction(async (client) => {
      const { rows } = await client.query(
        `select g.id as grant_id, g.used_at, g.completion_request_id, g.completion_result,
                a.id, a.username, a.password_hash, a.account_type,
                s.id as store_id, s.branch_id, s.slug as store_slug, s.name as store_name
         from password_reset_grants g
         join app_accounts a on a.id = g.account_id
         left join app_stores s on s.owner_account_id = a.id
         where g.code_hash = $1 and g.expires_at > now()
           and a.username = $2 and coalesce(a.namespace_slug, s.slug, '') = $3
         limit 1 for update of g, a`,
        [hashCode(code), loginName.username, loginName.storeSlug],
      );
      const grant = rows[0];
      if (!grant) return null;
      if (grant.used_at) {
        // Replay attests only to the same completed request, while the grant
        // remains valid and the requested credential is still current.
        if (!requestId || grant.completion_request_id !== requestId ||
            !grant.completion_result || !verifyPassword(newPassword, grant.password_hash)) {
          return null;
        }
        return grant.completion_result;
      }
      const completion = resetResult(grant, loginName.storeSlug);
      const consumed = await client.query(
        `update password_reset_grants
         set used_at = now(), completion_request_id = $2, completion_result = $3
         where id = $1 and used_at is null and expires_at > now()
         returning id`,
        [grant.grant_id, requestId, requestId ? JSON.stringify(completion) : null],
      );
      if (!consumed.rows.length) return null;
      await client.query(
        'update app_accounts set password_hash = $1, updated_at = now() where id = $2',
        [hashPassword(newPassword), grant.id],
      );
      await client.query(
        'update auth_sessions set revoked_at = now() where account_id = $1 and revoked_at is null',
        [grant.id],
      );
      return completion;
    });
    return result
      ? res.status(200).json(result)
      : res.status(400).json({ ok: false, error: 'The reset code is invalid or expired.' });
  } catch (error) {
    return sendError(res, error);
  }
}
