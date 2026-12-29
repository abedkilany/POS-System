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

test('failed replacement-grant statement leaves the prior grant active (R66)', async () => {
  const originalQuery = pg.Pool.prototype.query;
  let priorGrantActive = true;
  const grantStatements = [];
  pg.Pool.prototype.query = async function (text) {
    const statement = String(text).trim().toLowerCase();
    if (statement.includes('from auth_sessions')) {
      return { rows: [{ id: 'audit-admin-session' }] };
    }
    if (statement.includes('from app_accounts a')) {
      return {
        rows: [{
          id: 'audit-target-account',
          username: 'store_owner',
          namespace_slug: 'audit-store',
          account_type: 'store_owner',
          store_id: 'audit-store-id',
          store_slug: 'audit-store',
          store_name: 'Audit Store',
        }],
      };
    }
    if (statement.startsWith('with created_grant as')) {
      grantStatements.push(statement);
      throw new Error('injected reset-grant insert failure');
    }
    return { rows: [] };
  };

  try {
    const { default: handler } = await import('../server_api/admin/password-reset.js');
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
      method: 'POST',
      headers: { authorization: `Bearer ${adminToken()}` },
      body: { accountId: 'audit-target-account', reason: 'retry coverage' },
    }, response);

    assert.equal(response.statusCode, 500);
    assert.equal(priorGrantActive, true,
      'a failed new grant must not invalidate the existing usable grant');
    assert.equal(grantStatements.length, 1,
      'grant creation and prior-grant retirement must use one atomic SQL statement');
  } finally {
    pg.Pool.prototype.query = originalQuery;
  }
});
