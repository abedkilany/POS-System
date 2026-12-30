import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import test from 'node:test';
import pg from 'pg';

const adminSecret = 't01c-admin-receipt-test-secret';
process.env.DATABASE_URL ||= 'postgres://audit:audit@127.0.0.1:5432/audit';
process.env.ADMIN_JWT_SECRET = adminSecret;

function adminToken() {
  const payload = Buffer.from(JSON.stringify({
    type: 'platform_admin',
    namespace: 'ventio',
    exp: Math.floor(Date.now() / 1000) + 300,
    sessionId: 't01c-admin-receipt-session',
    accountId: 't01c-admin-receipt-actor',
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
    status(code) { this.statusCode = code; return this; },
    json(body) { this.body = body; return this; },
  };
}

function memoryPool({ failStatement = '', database = { receipts: new Map(), writes: [] } } = {}) {
  const keyOf = (actor, operation, requestId) =>
    `${actor}\u0000${operation}\u0000${requestId}`;
  const originalQuery = pg.Pool.prototype.query;
  const originalConnect = pg.Pool.prototype.connect;
  pg.Pool.prototype.query = async (text) => {
    const statement = String(text).trim().toLowerCase();
    if (statement.includes('from auth_sessions')) {
      return { rows: [{ id: 't01c-admin-receipt-session' }] };
    }
    return { rows: [] };
  };
  pg.Pool.prototype.connect = async () => {
    let working;
    return {
      async query(text, values = []) {
        const statement = String(text).trim().toLowerCase();
        if (statement === 'begin') {
          working = {
            receipts: new Map(database.receipts),
            writes: [...database.writes],
          };
          return { rows: [] };
        }
        if (statement === 'commit') {
          database.receipts = working.receipts;
          database.writes = working.writes;
          working = null;
          return { rows: [] };
        }
        if (statement === 'rollback') {
          working = null;
          return { rows: [] };
        }
        const state = working ?? database;
        if (statement.startsWith('insert into admin_mutation_receipts')) {
          const key = keyOf(values[0], values[1], values[2]);
          if (state.receipts.has(key)) return { rows: [] };
          state.receipts.set(key, {
            target_account_id: values[3],
            payload_fingerprint: values[4],
            status_code: 200,
            response_json: {},
          });
          return { rows: [{ request_id: values[2] }] };
        }
        if (statement.startsWith('select target_account_id')) {
          const receipt = state.receipts.get(keyOf(values[0], values[1], values[2]));
          return { rows: receipt ? [receipt] : [] };
        }
        if (statement.startsWith('update admin_mutation_receipts')) {
          const receipt = state.receipts.get(keyOf(values[0], values[1], values[2]));
          if (receipt) {
            receipt.status_code = values[3];
            receipt.response_json = JSON.parse(values[4]);
          }
          return { rows: [] };
        }
        if (statement.includes('from app_accounts a')) {
          return { rows: [{
            id: values[0],
            account_type: 'store_owner',
            store_id: 't01c-subscriber-store',
            subscription_id: 't01c-subscriber-subscription',
            username: 'owner',
            namespace_slug: 't01c-store',
            store_slug: 't01c-store',
            store_name: 'T01C Store',
          }] };
        }
        if (statement.startsWith('select id from app_accounts') ||
            statement.startsWith('select id from app_stores')) {
          return { rows: [] };
        }
        if (failStatement && statement.startsWith(failStatement)) {
          throw new Error('injected transaction write failure');
        }
        if (statement.startsWith('update ') || statement.startsWith('delete from ') ||
            statement.startsWith('insert into password_reset_grants')) {
          state.writes.push(statement.split(/\s+/).slice(0, 3).join(' '));
        }
        return { rows: [] };
      },
      release() {},
    };
  };
  return {
    database,
    restore() {
      pg.Pool.prototype.query = originalQuery;
      pg.Pool.prototype.connect = originalConnect;
    },
  };
}

function adminRequest(method, body) {
  return {
    method,
    headers: { authorization: `Bearer ${adminToken()}` },
    body,
  };
}

function editBody(requestId, fullName = 'Committed Owner') {
  return {
    requestId,
    accountId: 't01c-subscriber-account',
    username: 'owner',
    fullName,
    storeName: 'T01C Store',
    storeSlug: 't01c-store',
    accountStatus: 'active',
    storeStatus: 'active',
    plan: 'pro',
    subscriptionStatus: 'active',
    devicesLimit: 4,
    directSyncEnabled: true,
  };
}

test('subscriber edit receipt replays once, rejects payload reuse, and rolls back a late failure', async () => {
  const stub = memoryPool();
  try {
    const { default: handler } = await import('../server_api/admin/subscribers.js');
    const first = responseRecorder();
    await handler(adminRequest('PATCH', editBody('edit-1')), first);
    assert.equal(first.statusCode, 200);
    assert.equal(stub.database.writes.filter((row) => row.startsWith('update ')).length, 3);

    const replay = responseRecorder();
    await handler(adminRequest('PATCH', editBody('edit-1')), replay);
    assert.equal(replay.statusCode, 200);
    assert.equal(replay.body.replayed, true);
    assert.equal(stub.database.writes.filter((row) => row.startsWith('update ')).length, 3);

    const mismatch = responseRecorder();
    await handler(adminRequest('PATCH', editBody('edit-1', 'Different Owner')), mismatch);
    assert.equal(mismatch.statusCode, 409);
    assert.equal(stub.database.writes.filter((row) => row.startsWith('update ')).length, 3);


    const legacyBody = { ...editBody('', 'Legacy Client Owner') };
    delete legacyBody.requestId;
    for (let attempt = 0; attempt < 2; attempt += 1) {
      const legacy = responseRecorder();
      await handler(adminRequest('PATCH', { ...legacyBody }), legacy);
      assert.equal(legacy.statusCode, 200);
    }
    assert.equal(
      stub.database.writes.filter((row) => row.startsWith('update ')).length,
      9,
      'old clients without request IDs retain independent one-shot behavior',
    );

    stub.restore();
    const failing = memoryPool({ failStatement: 'update app_stores' });
    const { default: failingHandler } = await import('../server_api/admin/subscribers.js?late-failure');
    const failed = responseRecorder();
    await failingHandler(adminRequest('PATCH', editBody('edit-fail')), failed);
    assert.equal(failed.statusCode, 500);
    assert.equal(failing.database.writes.length, 0);
    assert.equal(failing.database.receipts.size, 0);
    failing.restore();
  } finally {
    stub.restore();
  }
});

test('password-reset receipt avoids a second grant and never stores the plaintext code', async () => {
  const stub = memoryPool();
  try {
    const { default: handler } = await import('../server_api/admin/password-reset.js');
    const body = { requestId: 'reset-1', accountId: 't01c-subscriber-account', reason: 'owner request' };
    const first = responseRecorder();
    await handler(adminRequest('POST', body), first);
    assert.equal(first.statusCode, 200);
    assert.equal(typeof first.body.resetCode, 'string');
    assert.notEqual(first.body.resetCode, '');
    assert.equal(stub.database.writes.filter((row) => row.startsWith('insert into password_reset_grants')).length, 1);

    const replay = responseRecorder();
    await handler(adminRequest('POST', body), replay);
    assert.equal(replay.statusCode, 200);
    assert.equal(replay.body.replayed, true);
    assert.equal('resetCode' in replay.body, false);
    assert.equal(stub.database.writes.filter((row) => row.startsWith('insert into password_reset_grants')).length, 1);
    for (const receipt of stub.database.receipts.values()) {
      assert.equal('resetCode' in receipt.response_json, false);
    }
  } finally {
    stub.restore();
  }
});

test('subscriber deletion receipt suppresses repeated cascades after response loss', async () => {
  const stub = memoryPool();
  try {
    const { default: handler } = await import('../server_api/admin/subscribers.js?delete-replay');
    const body = { requestId: 'delete-1', accountId: 't01c-subscriber-account' };
    const first = responseRecorder();
    await handler(adminRequest('DELETE', body), first);
    assert.equal(first.statusCode, 200);
    const committedDeletes = stub.database.writes.filter((row) => row.startsWith('delete from '));
    assert.equal(committedDeletes.length, 9);

    const replay = responseRecorder();
    await handler(adminRequest('DELETE', body), replay);
    assert.equal(replay.statusCode, 200);
    assert.equal(replay.body.replayed, true);
    assert.equal(stub.database.writes.filter((row) => row.startsWith('delete from ')).length, 9);
  } finally {
    stub.restore();
  }
});

test('subscriber edit receipt survives a fresh fake pool over preserved backing state', async () => {
  // This keeps the backing map while replacing the Pool hooks and importing a
  // fresh handler module. It checks application replay across pool/handler
  // reopen; the backing map is a test fake, not PostgreSQL restart evidence.
  const persisted = { receipts: new Map(), writes: [] };
  const firstPool = memoryPool({ database: persisted });
  try {
    const { default: firstHandler } = await import('../server_api/admin/subscribers.js?reopen-first');
    const first = responseRecorder();
    await firstHandler(adminRequest('PATCH', editBody('reopen-edit-1')), first);
    assert.equal(first.statusCode, 200);
    assert.equal(persisted.receipts.size, 1);
    assert.equal(persisted.writes.filter((row) => row.startsWith('update ')).length, 3);
  } finally {
    firstPool.restore();
  }

  const reopenedPool = memoryPool({ database: persisted });
  try {
    const { default: reopenedHandler } = await import('../server_api/admin/subscribers.js?reopen-second');
    const replay = responseRecorder();
    await reopenedHandler(adminRequest('PATCH', editBody('reopen-edit-1')), replay);
    assert.equal(replay.statusCode, 200);
    assert.equal(replay.body.replayed, true);
    assert.equal(persisted.writes.filter((row) => row.startsWith('update ')).length, 3);
  } finally {
    reopenedPool.restore();
  }
});
