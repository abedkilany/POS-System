import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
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

test('replaying the same subscriber DELETE finds no target after the first removal', async () => {
  const originalQuery = pg.Pool.prototype.query;
  const queries = [];
  let subscriberPresent = true;
  pg.Pool.prototype.query = async function (text, values = []) {
    const statement = String(text).trim().replace(/\s+/g, ' ').toLowerCase();
    queries.push({ statement, values });
    if (statement.includes('from auth_sessions')) {
      return { rows: [{ id: 'audit-platform-session' }] };
    }
    if (statement.includes('from app_accounts a') && statement.includes('left join app_stores')) {
      return {
        rows: subscriberPresent
          ? [{ id: 'audit-subscriber-target', account_type: 'store_owner', store_id: 'audit-subscriber-store' }]
          : [],
      };
    }
    if (statement.startsWith('delete from app_accounts')) subscriberPresent = false;
    return { rows: [] };
  };

  try {
    const { default: handler } = await import('../server_api/admin/subscribers.js');
    const request = {
      method: 'DELETE',
      headers: { authorization: `Bearer ${platformAdminToken()}` },
      body: { accountId: 'audit-subscriber-target' },
    };
    const first = responseRecorder();
    await handler(request, first);
    const deletesAfterFirstRequest = queries.filter(({ statement }) =>
      statement.startsWith('delete from ')).length;
    const replay = responseRecorder();
    await handler(request, replay);

    assert.equal(first.statusCode, 200);
    assert.equal(first.body?.ok, true);
    assert.equal(replay.statusCode, 404);
    assert.equal(replay.body?.ok, false);
    assert.equal(subscriberPresent, false);
    assert.equal(
      queries.filter(({ statement }) => statement.startsWith('delete from ')).length,
      deletesAfterFirstRequest,
      'replay after the target is absent issues no additional DELETE statements',
    );
    const targetReads = queries.filter(({ statement }) =>
      statement.includes('from app_accounts a') && statement.includes('left join app_stores'));
    assert.deepEqual(targetReads.map(({ values }) => values), [
      ['audit-subscriber-target'],
      ['audit-subscriber-target'],
    ]);
  } finally {
    pg.Pool.prototype.query = originalQuery;
  }
});
