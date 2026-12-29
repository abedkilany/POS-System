import assert from 'node:assert/strict';
import { createHash, createHmac } from 'node:crypto';
import test from 'node:test';
import pg from 'pg';

process.env.DATABASE_URL ||= 'postgres://audit:audit@127.0.0.1:5432/audit';
process.env.ADMIN_JWT_SECRET = 'audit-admin-signing-secret';

function platformAdminToken() {
  const payload = Buffer.from(JSON.stringify({
    type: 'platform_admin',
    namespace: 'ventio',
    exp: Math.floor(Date.now() / 1000) + 300,
    sessionId: 'audit-platform-session',
    accountId: 'audit-platform-admin',
  })).toString('base64url');
  const signature = createHmac('sha256', process.env.ADMIN_JWT_SECRET)
    .update(payload)
    .digest('base64url');
  return `${payload}.${signature}`;
}

test('password reset reads the target and records the grant through the atomic SQL write', async () => {
  const originalQuery = pg.Pool.prototype.query;
  const queries = [];
  pg.Pool.prototype.query = async function (text, values = []) {
    const statement = String(text).trim().replace(/\s+/g, ' ').toLowerCase();
    queries.push({ statement, values });
    if (statement.includes('from auth_sessions')) {
      return { rows: [{ id: 'audit-platform-session' }] };
    }
    if (statement.includes('from app_accounts a') && statement.includes('left join app_stores')) {
      return {
        rows: [{
          id: 'audit-reset-target',
          username: 'audit-owner',
          namespace_slug: 'audit-store',
          account_type: 'store_owner',
          store_id: 'audit-store-id',
          store_slug: 'audit-store',
          store_name: 'Audit Store',
        }],
      };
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
      headers: { authorization: `Bearer ${platformAdminToken()}` },
      body: { accountId: 'audit-reset-target', reason: '  account recovery  ' },
    }, response);

    assert.equal(response.statusCode, 200);
    assert.equal(response.body?.ok, true);
    assert.match(response.body?.resetCode ?? '', /^[A-Z0-9]{12}$/);
    const sessionRead = queries.find(({ statement }) => statement.includes('from auth_sessions'));
    assert.ok(sessionRead);
    assert.deepEqual(sessionRead.values, ['audit-platform-session', 'audit-platform-admin']);
    const accountRead = queries.find(({ statement }) =>
      statement.includes('from app_accounts a') && statement.includes('left join app_stores'));
    assert.ok(accountRead);
    assert.deepEqual(accountRead.values, ['audit-reset-target']);

    const grantWrite = queries.filter(({ statement }) =>
      statement.startsWith('with created_grant as'));
    assert.equal(grantWrite.length, 1);
    assert.match(grantWrite[0].statement, /insert into password_reset_grants\(id, account_id, code_hash, reason, created_by, expires_at\)/);
    assert.match(grantWrite[0].statement, /update password_reset_grants set used_at = now\(\)/);
    assert.match(grantWrite[0].values[0], /^rst_[a-f0-9]{32}$/);
    assert.deepEqual(grantWrite[0].values, [
      grantWrite[0].values[0],
      'audit-reset-target',
      createHash('sha256').update(response.body.resetCode).digest('hex'),
      'account recovery',
      'audit-reset-target',
    ]);
    assert.equal(
      queries.some(({ statement }) => statement.startsWith('update password_reset_grants')),
      false,
      'retirement is part of the same physical SQL write as grant creation',
    );
  } finally {
    pg.Pool.prototype.query = originalQuery;
  }
});
