import crypto from 'crypto';
import pg from 'pg';
import {
  sql,
  sendError,
  createAuthSession,
  enforceRateLimit,
  requestIp,
} from '../_db.js';

const { Pool } = pg;
const pool = new Pool({ connectionString: process.env.DATABASE_URL });

function normalizePart(value) {
  return String(value || '').trim().toLowerCase();
}

function randomId(prefix) {
  return `${prefix}_${crypto.randomBytes(12).toString('hex')}`;
}

function ventioId(prefix) {
  return `${prefix}-${crypto.randomBytes(3).toString('hex').toUpperCase()}`;
}

function hashPassword(password) {
  const salt = crypto.randomBytes(16).toString('hex');
  const hash = crypto.pbkdf2Sync(String(password), salt, 120000, 32, 'sha256').toString('hex');
  return `pbkdf2_sha256$120000$${salt}$${hash}`;
}

function isValidSlug(value) {
  return /^[a-z0-9][a-z0-9_-]{2,31}$/.test(value);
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
      slug text,
      name text not null default 'My Store',
      status text not null default 'active',
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    )
  `;
  await sql`
    create table if not exists app_subscriptions (
      id text primary key,
      store_id text not null references app_stores(id) on delete cascade,
      plan text not null default 'trial',
      status text not null default 'trial',
      trial_ends_at timestamptz,
      devices_limit integer not null default 2,
      direct_sync_enabled boolean not null default false,
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    )
  `;
  await sql`alter table app_subscriptions add column if not exists direct_sync_enabled boolean not null default false`;

  await sql`alter table app_accounts add column if not exists namespace_slug text not null default ''`;
  await sql`alter table app_accounts add column if not exists account_type text not null default 'store_owner'`;
  await sql`alter table app_stores add column if not exists slug text`;
  await sql`alter table app_stores add column if not exists branch_id text not null default 'BR-MAIN'`;

  await sql`
    update app_stores
    set slug = lower(regexp_replace(coalesce(nullif(name, ''), id), '[^a-zA-Z0-9_-]+', '', 'g'))
    where slug is null or trim(slug) = ''
  `;
  await sql`update app_stores set slug = id where slug is null or trim(slug) = ''`;
  await sql`
    update app_accounts a
    set namespace_slug = s.slug
    from app_stores s
    where s.owner_account_id = a.id
      and (a.namespace_slug is null or trim(a.namespace_slug) = '')
  `;

  await sql`alter table app_stores alter column slug set not null`;
  await sql`alter table app_accounts alter column namespace_slug set not null`;
  await sql`alter table app_accounts drop constraint if exists app_accounts_username_key`;
  await sql`create unique index if not exists app_stores_slug_key on app_stores (slug)`;
  await sql`create unique index if not exists app_accounts_username_namespace_key on app_accounts (username, namespace_slug)`;
}

export default async function handler(req, res) {
  try {
    await ensureTables();
    if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'Method not allowed' });

    const body = req.body || {};
    const requestId = String(req.headers?.['idempotency-key'] || body.requestId || '').trim();
    await enforceRateLimit({
      key: `register:ip:${requestIp(req)}`,
      limit: 5,
      windowSeconds: 60 * 60,
      message: 'Too many registration attempts from this network. Try again later.',
    });
    const username = normalizePart(body.username);
    const password = String(body.password || '');
    const fullName = String(body.fullName || body.full_name || 'Administrator').trim() || 'Administrator';
    const storeNameInput = String(body.storeName || body.store_name || '').trim();
    const storeSlug = normalizePart(storeNameInput);
    const trialDays = Math.min(Math.max(Number(body.trialDays || body.trial_days || 14), 1), 365);

    if (!requestId || requestId.length > 160) {
      return res.status(400).json({ ok: false, error: 'A valid registration request ID is required.' });
    }

    if (username.includes('@')) return res.status(400).json({ ok: false, error: 'Use username only during registration. Online login will be username@store.' });
    if (!isValidSlug(username)) return res.status(400).json({ ok: false, error: 'Username must be 3-32 characters: letters, numbers, underscore, or hyphen. No spaces.' });
    if (!isValidSlug(storeSlug)) return res.status(400).json({ ok: false, error: 'Store name must be 3-32 characters: letters, numbers, underscore, or hyphen. No spaces.' });
    if (storeSlug === 'ventio') return res.status(400).json({ ok: false, error: 'This store name is reserved.' });
    if (password.trim().length < 6) return res.status(400).json({ ok: false, error: 'Password must be at least 6 characters.' });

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
      .update(JSON.stringify({ username, password, fullName, storeSlug, trialDays }), 'utf8').digest('hex');
    const receiptScope = `registration:${requestId}`;
    const client = await pool.connect();
    let response;
    try {
      await client.query('begin');
      await client.query('select pg_advisory_xact_lock(hashtext($1))', [receiptScope]);
      const prior = await client.query(`
        select request_fingerprint, response_json from auth_operation_receipts
        where account_id = $1 and operation = 'registration' and request_id = $2
      `, [receiptScope, requestId]);
      if (prior.rows.length) {
        if (prior.rows[0].request_fingerprint !== fingerprint) {
          await client.query('rollback');
          return res.status(409).json({ ok: false, error: 'Request ID was already used for a different registration.' });
        }
        response = prior.rows[0].response_json;
      } else {
        const existingStore = await client.query('select id from app_stores where slug = $1 limit 1', [storeSlug]);
        if (existingStore.rows.length) {
          await client.query('rollback');
          return res.status(409).json({ ok: false, error: 'Store name already exists.' });
        }
        const existingAccount = await client.query('select id from app_accounts where username = $1 and namespace_slug = $2 limit 1', [username, storeSlug]);
        if (existingAccount.rows.length) {
          await client.query('rollback');
          return res.status(409).json({ ok: false, error: 'Username already exists for this store.' });
        }
        const accountId = randomId('acct');
        const storeId = ventioId('ST');
        const branchId = ventioId('BR');
        const subscriptionId = randomId('sub');
        const passwordHash = hashPassword(password);
        const trialEndsAt = new Date(Date.now() + trialDays * 24 * 60 * 60 * 1000).toISOString();
        await client.query(`insert into app_accounts (id, username, namespace_slug, password_hash, full_name, account_type)
          values ($1, $2, $3, $4, $5, 'store_owner')`, [accountId, username, storeSlug, passwordHash, fullName]);
        await client.query(`insert into app_stores (id, owner_account_id, branch_id, slug, name)
          values ($1, $2, $3, $4, $5)`, [storeId, accountId, branchId, storeSlug, storeNameInput || storeSlug]);
        await client.query(`insert into app_subscriptions (id, store_id, plan, status, trial_ends_at, devices_limit)
          values ($1, $2, 'trial', 'trial', $3, 2)`, [subscriptionId, storeId, trialEndsAt]);
        response = {
          ok: true,
          message: 'Trial account created.',
          accountId,
          storeId,
          branchId,
          username,
          storeSlug,
          storeName: storeNameInput || storeSlug,
          loginName: `${username}@${storeSlug}`,
          subscriptionStatus: 'trial',
          trialEndsAt,
          devicesLimit: 2,
          directSyncEnabled: false,
        };
        await client.query(`insert into auth_operation_receipts
          (account_id, operation, request_id, request_fingerprint, response_json)
          values ($1, 'registration', $2, $3, $4::jsonb)`,
        [receiptScope, requestId, fingerprint, JSON.stringify(response)]);
      }
      await client.query('commit');
    } catch (error) {
      await client.query('rollback');
      throw error;
    } finally {
      client.release();
    }

    // Session tokens are intentionally not persisted in the operation receipt.
    // A replay gets a fresh session for the same committed account/store.
    const tokens = await createAuthSession({
      accountId: response.accountId,
      username: response.username,
      namespace: response.storeSlug,
      storeId: response.storeId,
      branchId: response.branchId,
      accountType: 'store_owner',
    });
    return res.status(201).json({ ...response, accountToken: tokens.accountToken, refreshToken: tokens.refreshToken });
  } catch (error) {
    return sendError(res, error);
  }
}
