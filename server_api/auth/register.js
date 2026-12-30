import crypto from 'crypto';
import {
  sql,
  sendError,
  accountSigningSecret,
  createAuthSession,
  ensureAuthSessionsTable,
  enforceRateLimit,
  requestIp,
  protectReplayReceipt,
  unprotectReplayReceipt,
  withTransaction,
} from '../_db.js';
import { verifyPassword } from './login.js';

function normalizePart(value) {
  return String(value || '').trim().toLowerCase();
}

function randomId(prefix) {
  return `${prefix}_${crypto.randomBytes(12).toString('hex')}`;
}

function sha256(value) {
  return crypto.createHash('sha256').update(String(value || ''), 'utf8').digest('hex');
}

function accessTokenExpiresAt(token) {
  try {
    const payload = JSON.parse(Buffer.from(String(token || '').split('.')[1], 'base64url').toString('utf8'));
    const expiresAt = Number(payload.exp || 0);
    return Number.isFinite(expiresAt) ? expiresAt * 1000 : 0;
  } catch {
    return 0;
  }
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
  await ensureAuthSessionsTable();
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
  await sql`
    create table if not exists auth_registration_receipts (
      request_id_hash text primary key,
      request_fingerprint text not null,
      account_id text not null references app_accounts(id) on delete cascade,
      store_id text not null references app_stores(id) on delete cascade,
      branch_id text not null,
      result_session_id text not null,
      protected_response text not null,
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    )
  `;
}

export default async function handler(req, res) {
  try {
    await ensureTables();
    if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'Method not allowed' });

    const body = req.body || {};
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
    const suppliedRequestId = String(body.requestId || body.request_id || '').trim();
    const requestId = suppliedRequestId || randomId('registration');

    if (username.includes('@')) return res.status(400).json({ ok: false, error: 'Use username only during registration. Online login will be username@store.' });
    if (!isValidSlug(username)) return res.status(400).json({ ok: false, error: 'Username must be 3-32 characters: letters, numbers, underscore, or hyphen. No spaces.' });
    if (!isValidSlug(storeSlug)) return res.status(400).json({ ok: false, error: 'Store name must be 3-32 characters: letters, numbers, underscore, or hyphen. No spaces.' });
    if (storeSlug === 'ventio') return res.status(400).json({ ok: false, error: 'This store name is reserved.' });
    if (password.trim().length < 6) return res.status(400).json({ ok: false, error: 'Password must be at least 6 characters.' });
    if (suppliedRequestId && !/^[A-Za-z0-9_-]{16,128}$/.test(requestId)) {
      return res.status(400).json({ ok: false, error: 'A valid registration requestId is required.' });
    }

    const requestIdHash = sha256(requestId);
    const requestFingerprint = crypto.createHmac('sha256', accountSigningSecret()).update(JSON.stringify([
      username,
      password,
      fullName,
      storeSlug,
      storeNameInput || storeSlug,
      trialDays,
    ])).digest('hex');
    const result = await withTransaction(async (client) => {
      await client.query('select pg_advisory_xact_lock(hashtextextended($1, 0))', [requestIdHash]);
      const receiptResult = await client.query(
        `select request_fingerprint, account_id, store_id, branch_id,
                result_session_id, protected_response
         from auth_registration_receipts where request_id_hash = $1 limit 1`,
        [requestIdHash],
      );
      if (receiptResult.rows.length) {
        const receipt = receiptResult.rows[0];
        if (receipt.request_fingerprint !== requestFingerprint) {
          const error = new Error('Registration requestId was already used with a different payload.');
          error.statusCode = 409;
          throw error;
        }
        const scopeKey = JSON.stringify([receipt.account_id, receipt.store_id, receipt.branch_id, requestIdHash]);
        const previous = unprotectReplayReceipt(receipt.protected_response, {
          operation: 'auth_registration',
          scopeKey,
        });
        if (previous.accountId !== receipt.account_id || previous.storeId !== receipt.store_id ||
            previous.branchId !== receipt.branch_id || previous.username !== username ||
            previous.storeSlug !== storeSlug) {
          const error = new Error('Registration receipt scope is invalid.');
          error.statusCode = 403;
          throw error;
        }
        const ownerResult = await client.query(
          `select a.username, a.namespace_slug, a.password_hash,
                  a.status as account_status,
                  s.status as store_status
           from app_accounts a join app_stores s on s.owner_account_id = a.id
           where a.id = $1 and s.id = $2 and s.branch_id = $3 limit 1
           for share of a, s`,
          [receipt.account_id, receipt.store_id, receipt.branch_id],
        );
        const owner = ownerResult.rows[0];
        if (!owner || owner.account_status !== 'active' || owner.store_status !== 'active' ||
            owner.username !== username || owner.namespace_slug !== storeSlug ||
            !verifyPassword(password, owner.password_hash)) {
          const error = new Error('Registered account is no longer available.');
          error.statusCode = 401;
          throw error;
        }
        const activeSession = await client.query(
          `select id from auth_sessions
           where id = $1 and account_id = $2 and revoked_at is null and expires_at > now()
           limit 1 for update`,
          [receipt.result_session_id, receipt.account_id],
        );
        if (!activeSession.rows.length) {
          const error = new Error('Registration session has expired or was revoked. Sign in normally.');
          error.statusCode = 401;
          throw error;
        }
        if (accessTokenExpiresAt(previous.accountToken) > Date.now()) {
          return { status: 200, response: previous };
        }
        const tokens = await createAuthSession({
          accountId: receipt.account_id,
          username,
          namespace: storeSlug,
          storeId: receipt.store_id,
          branchId: receipt.branch_id,
          accountType: 'store_owner',
          client,
        });
        await client.query(
          'update auth_sessions set revoked_at = coalesce(revoked_at, now()) where id = $1 and account_id = $2',
          [receipt.result_session_id, receipt.account_id],
        );
        const response = { ...previous, accountToken: tokens.accountToken, refreshToken: tokens.refreshToken };
        await client.query(
          `update auth_registration_receipts
           set result_session_id = $2, protected_response = $3, updated_at = now()
           where request_id_hash = $1`,
          [requestIdHash, tokens.sessionId, protectReplayReceipt(response, { operation: 'auth_registration', scopeKey })],
        );
        return { status: 200, response };
      }

      const existingStore = await client.query('select id from app_stores where slug = $1 limit 1', [storeSlug]);
      if (existingStore.rows.length) {
        const error = new Error('Store name already exists.');
        error.statusCode = 409;
        throw error;
      }
      const existingAccount = await client.query(
        'select id from app_accounts where username = $1 and namespace_slug = $2 limit 1',
        [username, storeSlug],
      );
      if (existingAccount.rows.length) {
        const error = new Error('Username already exists for this store.');
        error.statusCode = 409;
        throw error;
      }

      const accountId = randomId('acct');
      const storeId = ventioId('ST');
      const branchId = ventioId('BR');
      const subscriptionId = randomId('sub');
      const passwordHash = hashPassword(password);
      const trialEndsAt = new Date(Date.now() + trialDays * 24 * 60 * 60 * 1000).toISOString();
      await client.query(
        `insert into app_accounts (id, username, namespace_slug, password_hash, full_name, account_type)
         values ($1, $2, $3, $4, $5, 'store_owner')`,
        [accountId, username, storeSlug, passwordHash, fullName],
      );
      await client.query(
        `insert into app_stores (id, owner_account_id, branch_id, slug, name)
         values ($1, $2, $3, $4, $5)`,
        [storeId, accountId, branchId, storeSlug, storeNameInput || storeSlug],
      );
      await client.query(
        `insert into app_subscriptions (id, store_id, plan, status, trial_ends_at, devices_limit)
         values ($1, $2, 'trial', 'trial', $3, 2)`,
        [subscriptionId, storeId, trialEndsAt],
      );
      const tokens = await createAuthSession({
        accountId,
        username,
        namespace: storeSlug,
        storeId,
        branchId,
        accountType: 'store_owner',
        client,
      });
      const response = {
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
        accountToken: tokens.accountToken,
        refreshToken: tokens.refreshToken,
        directSyncEnabled: false,
      };
      const scopeKey = JSON.stringify([accountId, storeId, branchId, requestIdHash]);
      await client.query(
        `insert into auth_registration_receipts
           (request_id_hash, request_fingerprint, account_id, store_id, branch_id,
            result_session_id, protected_response)
         values ($1, $2, $3, $4, $5, $6, $7)`,
        [requestIdHash, requestFingerprint, accountId, storeId, branchId, tokens.sessionId,
          protectReplayReceipt(response, { operation: 'auth_registration', scopeKey })],
      );
      return { status: 201, response };
    });

    return res.status(result.status).json(result.response);
  } catch (error) {
    return sendError(res, error);
  }
}
