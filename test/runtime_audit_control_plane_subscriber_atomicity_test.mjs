import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import test from 'node:test';
import pg from 'pg';

const adminSecret = 'audit-admin-signing-secret';
process.env.DATABASE_URL ||= 'postgres://audit:audit@127.0.0.1:5432/audit';
process.env.ADMIN_JWT_SECRET = adminSecret;

function adminToken() {
  const payload = Buffer.from(JSON.stringify({
    type: 'platform_admin',
    namespace: 'ventio',
    exp: Math.floor(Date.now() / 1000) + 300,
    sessionId: 'audit-admin-session',
    accountId: 'audit-platform-admin',
  })).toString('base64url');
  const signature = createHmac('sha256', adminSecret)
    .update(payload)
    .digest('base64url');
  return `${payload}.${signature}`;
}

function responseRecorder() {
  return {
    statusCode: 0,
    body: null,
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(body) {
      this.body = body;
      return this;
    },
    setHeader() {},
  };
}

async function withQueryStub(query, run) {
  const originalQuery = pg.Pool.prototype.query;
  pg.Pool.prototype.query = query;
  try {
    const { default: handler } = await import('../server_api/admin/subscribers.js');
    await run(handler);
  } finally {
    pg.Pool.prototype.query = originalQuery;
  }
}

function authAndAccountRows(statement) {
  if (statement.includes('from auth_sessions')) {
    return [{ id: 'audit-admin-session' }];
  }
  if (statement.includes('from app_accounts a')) {
    return [{
      id: 'audit-subscriber-account',
      account_type: 'store_owner',
      store_id: 'audit-subscriber-store',
      store_slug: 'audit-subscriber',
      subscription_id: 'audit-subscriber-plan',
    }];
  }
  return [];
}

test('subscriber edit failure does not leave only the account row updated (R64)', async () => {
  const committedStatements = [];
  await withQueryStub(async (text) => {
    const statement = String(text).trim().toLowerCase();
    if (statement.startsWith('update app_accounts')) {
      committedStatements.push('app_accounts');
      return { rows: [] };
    }
    if (statement.startsWith('update app_stores') && statement.includes('set name')) {
      throw new Error('injected store update failure');
    }
    return { rows: authAndAccountRows(statement) };
  }, async (handler) => {
    const response = responseRecorder();
    await handler({
      method: 'PATCH',
      headers: { authorization: `Bearer ${adminToken()}` },
      body: {
        accountId: 'audit-subscriber-account',
        username: 'new_owner',
        fullName: 'New Owner',
        storeName: 'New Store',
        storeSlug: 'new-store',
        accountStatus: 'active',
        plan: 'standard',
        subscriptionStatus: 'active',
        devicesLimit: 3,
        directSyncEnabled: true,
      },
    }, response);

    assert.equal(response.statusCode, 500);
    assert.deepEqual(
      committedStatements,
      [],
      'account, store, and subscription changes should roll back together',
    );
  });
});

test('subscriber deletion failure preserves its dependent control-plane rows (R65)', async () => {
  const deletedRows = [];
  await withQueryStub(async (text) => {
    const statement = String(text).trim().toLowerCase();
    if (statement.startsWith('delete from store_devices')) {
      throw new Error('injected device deletion failure');
    }
    if (statement.startsWith('delete from ')) {
      deletedRows.push(statement.split(/\s+/).slice(2, 3)[0]);
      return { rows: [] };
    }
    return { rows: authAndAccountRows(statement) };
  }, async (handler) => {
    const response = responseRecorder();
    await handler({
      method: 'DELETE',
      headers: { authorization: `Bearer ${adminToken()}` },
      body: { accountId: 'audit-subscriber-account' },
    }, response);

    assert.equal(response.statusCode, 500);
    assert.deepEqual(
      deletedRows,
      [],
      'dependent data should remain intact when subscriber deletion fails',
    );
  });
});
