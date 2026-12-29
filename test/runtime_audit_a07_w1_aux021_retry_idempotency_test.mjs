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
    sessionId: 'r17-a07-w1-replay-admin-session',
    accountId: 'r17-a07-w1-replay-admin',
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

test(
  'R17-A07-W1-04 identical subscriber update replay repeats all three writes',
  async () => {
    const originalQuery = pg.Pool.prototype.query;
    const updates = [];
    pg.Pool.prototype.query = async (text) => {
      const statement = String(text).trim().toLowerCase();
      if (statement.includes('from auth_sessions')) {
        return { rows: [{ id: 'r17-a07-w1-replay-admin-session' }] };
      }
      if (statement.includes('from app_accounts a')) {
        return {
          rows: [{
            id: 'r17-a07-w1-replay-account',
            account_type: 'store_owner',
            store_id: 'r17-a07-w1-replay-store',
            store_slug: 'r17-a07-w1-replay-store',
            subscription_id: 'r17-a07-w1-replay-subscription',
          }],
        };
      }
      if ((statement.startsWith('update app_accounts') &&
           statement.includes('set username')) ||
          (statement.startsWith('update app_stores') &&
           statement.includes('set name')) ||
          (statement.startsWith('update app_subscriptions') &&
           statement.includes('set plan'))) {
        updates.push(statement);
      }
      return { rows: [] };
    };

    try {
      const { default: handler } = await import('../server_api/admin/subscribers.js');
      const body = {
        accountId: 'r17-a07-w1-replay-account',
        username: 'r17replayowner',
        fullName: 'Replay Owner',
        storeName: 'Replay Store',
        storeSlug: 'r17-replay-store',
        accountStatus: 'active',
        storeStatus: 'active',
        plan: 'pro',
        subscriptionStatus: 'active',
        devicesLimit: 4,
        directSyncEnabled: true,
      };
      for (let attempt = 0; attempt < 2; attempt += 1) {
        const response = responseRecorder();
        await handler({
          method: 'PATCH',
          headers: { authorization: `Bearer ${adminToken()}` },
          body: { ...body },
        }, response);
        assert.equal(response.statusCode, 200);
        assert.equal(response.body.ok, true);
      }

      assert.deepEqual(
        updates.map((statement) => statement.match(/^update (\w+)/)?.[1]),
        [
          'app_accounts', 'app_stores', 'app_subscriptions',
          'app_accounts', 'app_stores', 'app_subscriptions',
        ],
      );
      assert.equal(
        updates.every((statement) => statement.includes('updated_at = now()')),
        true,
      );
    } finally {
      pg.Pool.prototype.query = originalQuery;
    }
  },
);
