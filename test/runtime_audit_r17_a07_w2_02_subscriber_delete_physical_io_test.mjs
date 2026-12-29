import assert from 'node:assert/strict';
import test from 'node:test';
import { createHmac } from 'node:crypto';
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

test('subscriber DELETE reads the target and writes only its mapped deletion rows', async () => {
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
          id: 'audit-subscriber-target',
          account_type: 'store_owner',
          store_id: 'audit-subscriber-store',
        }],
      };
    }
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
      headers: { authorization: `Bearer ${platformAdminToken()}` },
      body: { accountId: 'audit-subscriber-target' },
    }, response);

    assert.equal(response.statusCode, 200);
    assert.equal(response.body?.ok, true);
    const targetRead = queries.find(({ statement }) =>
      statement.includes('from app_accounts a') && statement.includes('left join app_stores'));
    assert.ok(targetRead, 'the handler reads account type and owning store before deletion');
    assert.deepEqual(targetRead.values, ['audit-subscriber-target']);

    const deleteQueries = queries.filter(({ statement }) => statement.startsWith('delete from '));
    assert.deepEqual(
      deleteQueries.map(({ statement, values }) => [statement.match(/^delete from ([a-z_]+)/)?.[1], values]),
      [
        ['bootstrap_snapshot_sections', ['audit-subscriber-store']],
        ['bootstrap_snapshot_jobs', ['audit-subscriber-store']],
        ['device_pairing_codes', ['audit-subscriber-store']],
        ['host_transfer_requests', ['audit-subscriber-store']],
        ['store_devices', ['audit-subscriber-store']],
        ['store_host_heartbeats', ['audit-subscriber-store']],
        ['store_recovery_keys', ['audit-subscriber-store']],
        ['unified_snapshot_chunks', ['audit-subscriber-store']],
        ['app_accounts', ['audit-subscriber-target']],
      ],
    );
  } finally {
    pg.Pool.prototype.query = originalQuery;
  }
});
