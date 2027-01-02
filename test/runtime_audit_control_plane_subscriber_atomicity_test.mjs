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

async function withConnectedClientStub(poolQuery, clientQuery, run) {
  const originalQuery = pg.Pool.prototype.query;
  const originalConnect = pg.Pool.prototype.connect;
  pg.Pool.prototype.query = poolQuery;
  pg.Pool.prototype.connect = async function connectStub() {
    return {
      query: clientQuery,
      release() {},
    };
  };
  try {
    const { default: handler } = await import('../server_api/admin/subscribers.js');
    await run(handler);
  } finally {
    pg.Pool.prototype.query = originalQuery;
    pg.Pool.prototype.connect = originalConnect;
  }
}

function cloneState(value) {
  return JSON.parse(JSON.stringify(value));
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
  const state = {
    dependentRows: {
      bootstrap_snapshot_sections: ['section-before'],
      bootstrap_snapshot_jobs: ['job-before'],
      device_pairing_codes: ['pairing-before'],
      host_transfer_requests: ['transfer-before'],
      store_devices: ['device-before'],
      store_host_heartbeats: ['heartbeat-before'],
      store_recovery_keys: ['key-before'],
      unified_snapshot_chunks: ['chunk-before'],
    },
    receipts: [],
  };
  const preimage = cloneState(state);
  const deleteAttempts = [];
  const poolDeleteAttempts = [];
  let injectedFailureReached = false;
  let rollbackCount = 0;
  let commitCount = 0;
  let transactionSnapshot = null;
  let stateAtFailure = null;

  const clientQuery = async (text, values = []) => {
    const statement = String(text).trim().toLowerCase();
    if (statement === 'begin') {
      transactionSnapshot = cloneState(state);
      return { rows: [] };
    }
    if (statement === 'rollback') {
      assert.ok(transactionSnapshot, 'transaction must have a preimage');
      for (const key of Object.keys(state)) delete state[key];
      Object.assign(state, cloneState(transactionSnapshot));
      rollbackCount += 1;
      return { rows: [] };
    }
    if (statement === 'commit') {
      commitCount += 1;
      return { rows: [] };
    }
    if (statement.startsWith('insert into admin_mutation_receipts')) {
      state.receipts.push({ requestId: values[2], statusCode: 200, responseJson: '{}' });
      return { rows: [{ request_id: values[2] }] };
    }
    if (statement.startsWith('select a.id, a.account_type, s.id as store_id')) {
      return { rows: [{
        id: 'audit-subscriber-account',
        account_type: 'store_owner',
        store_id: 'audit-subscriber-store',
      }] };
    }
    if (statement.startsWith('delete from ')) {
      const table = statement.match(/^delete from ([a-z_]+)/)?.[1];
      assert.ok(table, `unexpected delete statement: ${statement}`);
      deleteAttempts.push(table);
      if (table === 'store_devices') {
        injectedFailureReached = true;
        stateAtFailure = cloneState(state);
        throw new Error('injected connected-client device deletion failure');
      }
      state.dependentRows[table] = [];
      return { rows: [] };
    }
    if (statement.startsWith('update admin_mutation_receipts')) {
      state.receipts[0].statusCode = values[3];
      state.receipts[0].responseJson = values[4];
      return { rows: [] };
    }
    return { rows: [] };
  };

  await withConnectedClientStub(async (text) => {
    const statement = String(text).trim().toLowerCase();
    if (statement.startsWith('delete from ')) poolDeleteAttempts.push(statement);
    return { rows: authAndAccountRows(statement) };
  }, clientQuery, async (handler) => {
    const response = responseRecorder();
    await handler({
      method: 'DELETE',
      headers: { authorization: `Bearer ${adminToken()}` },
      body: {
        accountId: 'audit-subscriber-account',
        requestId: 'r65-subscriber-delete-rollback-001',
      },
    }, response);

    assert.equal(response.statusCode, 500);
    assert.equal(injectedFailureReached, true,
      'failure must be injected through the connected transaction client');
    assert.equal(poolDeleteAttempts.length, 0,
      'subscriber deletes must not be routed through pool.query');
    assert.deepEqual(stateAtFailure.dependentRows.bootstrap_snapshot_sections, []);
    assert.deepEqual(stateAtFailure.dependentRows.bootstrap_snapshot_jobs, []);
    assert.deepEqual(stateAtFailure.dependentRows.device_pairing_codes, []);
    assert.deepEqual(stateAtFailure.dependentRows.host_transfer_requests, []);
    assert.equal(stateAtFailure.receipts.length, 1,
      'the receipt must have been staged in the same transaction before failure');
    assert.deepEqual(deleteAttempts, [
      'bootstrap_snapshot_sections',
      'bootstrap_snapshot_jobs',
      'device_pairing_codes',
      'host_transfer_requests',
      'store_devices',
    ]);
    assert.equal(rollbackCount, 1);
    assert.equal(commitCount, 0);
    assert.deepEqual(
      state,
      preimage,
      'dependent rows and the transaction receipt must return to their exact preimage',
    );
  });
});
