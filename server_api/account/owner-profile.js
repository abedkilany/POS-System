import crypto from 'crypto';
import pg from 'pg';
import { accountTokenFromRequest, sql } from '../_db.js';

const { Pool } = pg;
const pool = new Pool({ connectionString: process.env.DATABASE_URL });

function sendError(res, error) {
  const status = Number(error?.statusCode || error?.status || 500);
  return res.status(status).json({ ok: false, error: error?.message || 'Request failed.' });
}

function normalizePart(value) {
  return String(value || '').trim().toLowerCase();
}

function isValidUsername(value) {
  return /^[a-z0-9][a-z0-9_-]{2,31}$/.test(value);
}

function hashPassword(password) {
  const iterations = 120000;
  const salt = crypto.randomBytes(16).toString('hex');
  const hash = crypto.pbkdf2Sync(String(password), salt, iterations, 32, 'sha256').toString('hex');
  return `pbkdf2_sha256$${iterations}$${salt}$${hash}`;
}

async function ensureTables() {
  await sql`
    create table if not exists app_accounts (
      id text primary key,
      username text not null,
      namespace_slug text not null default '',
      password_hash text not null,
      full_name text not null default '',
      account_type text not null default 'store_owner',
      status text not null default 'active',
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    )
  `;
  await sql`
    create table if not exists app_stores (
      id text primary key,
      owner_account_id text not null references app_accounts(id) on delete cascade,
      branch_id text not null default 'BR-MAIN',
      slug text not null,
      name text not null default 'My Store',
      status text not null default 'active',
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    )
  `;
  await sql`alter table app_accounts add column if not exists namespace_slug text not null default ''`;
  await sql`alter table app_accounts add column if not exists account_type text not null default 'store_owner'`;
  await sql`create unique index if not exists app_accounts_username_namespace_key on app_accounts (username, namespace_slug)`;
}

export default async function handler(req, res) {
  try {
    await ensureTables();
    if (req.method !== 'PATCH') {
      res.setHeader('Allow', 'PATCH, OPTIONS');
      return res.status(405).json({ ok: false, error: 'Method not allowed.' });
    }

    const payload = await accountTokenFromRequest(req);
    if (!payload) {
      return res.status(401).json({ ok: false, error: 'Invalid or missing account session.' });
    }

    const body = req.body || {};
    const requestId = String(req.headers?.['idempotency-key'] || body.requestId || '').trim();
    const username = normalizePart(body.username);
    const fullName = String(body.fullName || body.full_name || '').trim() || 'Administrator';
    const newPassword = String(body.newPassword || body.new_password || '').trim();
    const accountId = String(payload.accountId || '');
    const storeId = String(payload.storeId || '');

    if (!accountId || !storeId) {
      return res.status(401).json({ ok: false, error: 'Owner account session is incomplete.' });
    }
    if (!requestId || requestId.length > 160) {
      return res.status(400).json({ ok: false, error: 'A valid owner-profile request ID is required.' });
    }
    if (username.includes('@') || !isValidUsername(username)) {
      return res.status(400).json({ ok: false, error: 'Username must be 3-32 characters: letters, numbers, underscore, or hyphen. No spaces.' });
    }
    if (newPassword && newPassword.length < 6) {
      return res.status(400).json({ ok: false, error: 'New password must be at least 6 characters.' });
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
      .update(JSON.stringify({ username, fullName, newPassword }), 'utf8').digest('hex');
    const client = await pool.connect();
    try {
      await client.query('begin');
      const rows = await client.query(`
        select a.id, a.namespace_slug, a.account_type, a.status,
               s.id as store_id, s.slug as store_slug, s.name as store_name,
               s.branch_id, sub.direct_sync_enabled
        from app_accounts a
        join app_stores s on s.owner_account_id = a.id
        left join app_subscriptions sub on sub.store_id = s.id
        where a.id = $1 and s.id = $2
        limit 1
        for update of a
      `, [accountId, storeId]);
      if (!rows.rows.length) {
        await client.query('rollback');
        return res.status(404).json({ ok: false, error: 'Owner account was not found.' });
      }
      const row = rows.rows[0];
      if (String(row.status || '') !== 'active') {
        await client.query('rollback');
        return res.status(403).json({ ok: false, error: 'Owner account is not active.' });
      }
      if (String(row.account_type || '') !== 'store_owner') {
        await client.query('rollback');
        return res.status(403).json({ ok: false, error: 'Only the Store Owner can update this protected account.' });
      }
      const receipts = await client.query(`
        select request_fingerprint, response_json from auth_operation_receipts
        where account_id = $1 and operation = 'owner-profile' and request_id = $2
      `, [accountId, requestId]);
      if (receipts.rows.length) {
        await client.query('commit');
        if (receipts.rows[0].request_fingerprint !== fingerprint) {
          return res.status(409).json({ ok: false, error: 'Request ID was already used for a different owner-profile update.' });
        }
        return res.status(200).json(receipts.rows[0].response_json);
      }
      const duplicate = await client.query(`
        select id from app_accounts
        where username = $1 and namespace_slug = $2 and id <> $3 limit 1
      `, [username, String(row.namespace_slug || row.store_slug || ''), accountId]);
      if (duplicate.rows.length) {
        await client.query('rollback');
        return res.status(409).json({ ok: false, error: 'Username already exists for this store.' });
      }

      const values = [username, fullName, accountId];
      const passwordSet = newPassword.length > 0;
      if (passwordSet) {
        values.push(hashPassword(newPassword));
        await client.query(`
          update app_accounts
          set username = $1, full_name = $2, password_hash = $4,
              account_type = 'store_owner', status = 'active', updated_at = now()
          where id = $3
        `, values);
      } else {
        await client.query(`
          update app_accounts
          set username = $1, full_name = $2,
              account_type = 'store_owner', status = 'active', updated_at = now()
          where id = $3
        `, values);
      }
      const response = {
        ok: true,
        message: 'Store Owner updated successfully.',
        accountId,
        storeId: row.store_id || storeId,
        branchId: row.branch_id || String(payload.branchId || ''),
        username,
        storeSlug: row.store_slug || row.namespace_slug || '',
        storeName: row.store_name || '',
        loginName: `${username}@${row.namespace_slug || row.store_slug || ''}`,
        accountType: 'store_owner',
        directSyncEnabled: row.direct_sync_enabled === true,
        operationRequestId: requestId,
      };
      await client.query(`
        insert into auth_operation_receipts (account_id, operation, request_id, request_fingerprint, response_json)
        values ($1, 'owner-profile', $2, $3, $4::jsonb)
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
