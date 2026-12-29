import assert from 'node:assert/strict';
import test from 'node:test';
import { createHmac } from 'node:crypto';
import pg from 'pg';

process.env.DATABASE_URL ||= 'postgres://audit:audit@127.0.0.1:5432/audit';
process.env.ADMIN_JWT_SECRET = 'audit-admin-signing-secret';

function storeAccountToken() {
  const payload = Buffer.from(JSON.stringify({
    type: 'store_account',
    namespace: 'subscriber-store',
    exp: Math.floor(Date.now() / 1000) + 300,
    sessionId: 'audit-store-session',
    accountId: 'audit-store-owner',
  })).toString('base64url');
  const signature = createHmac('sha256', process.env.ADMIN_JWT_SECRET)
    .update(payload)
    .digest('base64url');
  return `${payload}.${signature}`;
}

test('store account cannot delete a subscriber through platform admin endpoint', async () => {
  const originalQuery = pg.Pool.prototype.query;
  const statements = [];
  pg.Pool.prototype.query = async function (text) {
    statements.push(String(text).trim().toLowerCase());
    return { rows: [] };
  };

  try {
    const { default: handler } = await import('../server_api/admin/subscribers.js');
    const response = {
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

    await handler({
      method: 'DELETE',
      headers: { authorization: `Bearer ${storeAccountToken()}` },
      body: { accountId: 'audit-subscriber-target' },
    }, response);

    assert.equal(response.statusCode, 401);
    assert.equal(response.body?.ok, false);
    assert.match(response.body?.error ?? '', /admin access is required/i);
    assert.equal(
      statements.some((statement) => statement.startsWith('delete from ')),
      false,
      'a store account must not reach subscriber deletion writes',
    );
  } finally {
    pg.Pool.prototype.query = originalQuery;
  }
});
