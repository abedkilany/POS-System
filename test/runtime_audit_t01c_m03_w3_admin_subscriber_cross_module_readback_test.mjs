import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import test from 'node:test';
import pg from 'pg';

const adminSecret = 'm03-w3-cross-module-secret';
process.env.DATABASE_URL ||= 'postgres://audit:audit@127.0.0.1:5432/audit';
process.env.ADMIN_JWT_SECRET = adminSecret;

function adminToken() {
  const payload = Buffer.from(JSON.stringify({
    type: 'platform_admin',
    namespace: 'ventio',
    exp: Math.floor(Date.now() / 1000) + 300,
    sessionId: 'm03-w3-cross-module-session',
    accountId: 'm03-w3-cross-module-admin',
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

test('subscriber PATCH persists account, store, and subscription values read by a later GET', async () => {
  const originalQuery = pg.Pool.prototype.query;
  const receiver = {
    account: {
      id: 'm03-w3-cross-module-account',
      username: 'before_owner',
      namespace_slug: 'before-store',
      full_name: 'Before Owner',
      account_type: 'store_owner',
      status: 'active',
    },
    store: {
      id: 'm03-w3-cross-module-store',
      slug: 'before-store',
      name: 'Before Store',
      status: 'active',
    },
    subscription: {
      id: 'm03-w3-cross-module-plan',
      plan: 'trial',
      status: 'trial',
      devices_limit: 1,
      direct_sync_enabled: false,
    },
  };
  pg.Pool.prototype.query = async (text, values = []) => {
    const statement = String(text).trim().toLowerCase();
    if (statement.includes('from auth_sessions')) {
      return { rows: [{ id: 'm03-w3-cross-module-session' }] };
    }
    if (statement.includes('from app_accounts a') && statement.includes('limit 1')) {
      return {
        rows: [{
          id: receiver.account.id,
          account_type: receiver.account.account_type,
          store_id: receiver.store.id,
          store_slug: receiver.store.slug,
          subscription_id: receiver.subscription.id,
        }],
      };
    }
    if (statement.startsWith('select id from app_accounts') ||
        statement.startsWith('select id from app_stores')) {
      return { rows: [] };
    }
    if (statement.startsWith('update app_accounts') && statement.includes('set username')) {
      [receiver.account.username, receiver.account.namespace_slug,
        receiver.account.full_name, receiver.account.status] = values;
      return { rows: [] };
    }
    if (statement.startsWith('update app_stores') && statement.includes('set name')) {
      [receiver.store.name, receiver.store.slug, receiver.store.status] = values;
      return { rows: [] };
    }
    if (statement.startsWith('update app_subscriptions') && statement.includes('set plan')) {
      [receiver.subscription.plan, receiver.subscription.status,
        receiver.subscription.devices_limit,
        receiver.subscription.direct_sync_enabled] = values;
      return { rows: [] };
    }
    if (statement.startsWith('select') && statement.includes('from app_accounts a') &&
        statement.includes('order by a.created_at desc')) {
      return {
        rows: [{
          account_id: receiver.account.id,
          username: receiver.account.username,
          namespace_slug: receiver.account.namespace_slug,
          full_name: receiver.account.full_name,
          account_type: receiver.account.account_type,
          account_status: receiver.account.status,
          store_id: receiver.store.id,
          store_slug: receiver.store.slug,
          store_name: receiver.store.name,
          store_status: receiver.store.status,
          subscription_id: receiver.subscription.id,
          plan: receiver.subscription.plan,
          subscription_status: receiver.subscription.status,
          devices_limit: receiver.subscription.devices_limit,
          direct_sync_enabled: receiver.subscription.direct_sync_enabled,
          device_count: 0,
        }],
      };
    }
    if (statement.includes('count(*)::int as accounts')) {
      return { rows: [{ accounts: 1, stores: 1, trial_subscriptions: 0, active_subscriptions: 1, expired_trials: 0 }] };
    }
    return { rows: [] };
  };

  try {
    const { default: handler } = await import('../server_api/admin/subscribers.js');
    const headers = { authorization: `Bearer ${adminToken()}` };
    const patchResponse = responseRecorder();
    await handler({
      method: 'PATCH',
      headers,
      body: {
        accountId: receiver.account.id,
        username: 'after_owner',
        fullName: 'After Owner',
        accountStatus: 'active',
        storeName: 'After Store',
        storeSlug: 'after-store',
        storeStatus: 'active',
        plan: 'pro',
        subscriptionStatus: 'active',
        devicesLimit: 5,
        directSyncEnabled: true,
      },
    }, patchResponse);
    assert.equal(patchResponse.statusCode, 200);

    const readbackResponse = responseRecorder();
    await handler({ method: 'GET', headers }, readbackResponse);
    assert.equal(readbackResponse.statusCode, 200);
    assert.deepEqual(
      {
        username: readbackResponse.body.subscribers[0].username,
        fullName: readbackResponse.body.subscribers[0].full_name,
        storeName: readbackResponse.body.subscribers[0].store_name,
        storeSlug: readbackResponse.body.subscribers[0].store_slug,
        plan: readbackResponse.body.subscribers[0].plan,
        subscriptionStatus: readbackResponse.body.subscribers[0].subscription_status,
        devicesLimit: readbackResponse.body.subscribers[0].devices_limit,
        directSyncEnabled: readbackResponse.body.subscribers[0].direct_sync_enabled,
      },
      {
        username: 'after_owner',
        fullName: 'After Owner',
        storeName: 'After Store',
        storeSlug: 'after-store',
        plan: 'pro',
        subscriptionStatus: 'active',
        devicesLimit: 5,
        directSyncEnabled: true,
      },
    );
  } finally {
    pg.Pool.prototype.query = originalQuery;
  }
});
