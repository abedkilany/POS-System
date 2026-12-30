import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import test from 'node:test';
import pg from 'pg';

const accountSecret = 't01c-peer-recovery-account-secret';
process.env.DATABASE_URL ||= 'postgres://audit:audit@127.0.0.1:5432/audit';
process.env.ACCOUNT_JWT_SECRET = accountSecret;

function accountToken() {
  const payload = Buffer.from(JSON.stringify({
    type: 'store_account', storeId: 'ST-T01C', branchId: 'MAIN',
    exp: Math.floor(Date.now() / 1000) + 300,
    sessionId: 't01c-peer-recovery-session', accountId: 't01c-owner',
  })).toString('base64url');
  const signature = createHmac('sha256', accountSecret).update(payload).digest('base64url');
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

function recoveryBody(requestId, recoveryKey = 'T01C-RECOVERY-KEY') {
  return {
    storeId: 'ST-T01C', branchId: 'MAIN', deviceId: 't01c-host-device',
    deviceName: 'Recovery host', platform: 'android', appVersion: '1.2.3',
    recoveryKey, requestId,
  };
}

function memoryPool({ failHostClaim = false } = {}) {
  const database = {
    receipts: new Map(), devices: new Map(), writes: [],
    directEnabled: true, storeOwned: true,
  };
  const keyOf = (account, store, branch, device, request) =>
    [account, store, branch, device, request].join('\u0000');
  const deviceKey = (store, branch, device) => [store, branch, device].join('\u0000');
  const originalQuery = pg.Pool.prototype.query;
  const originalConnect = pg.Pool.prototype.connect;
  pg.Pool.prototype.query = async (text) => {
    const statement = String(text).trim().toLowerCase();
    if (statement.includes('from auth_sessions')) return { rows: [{ id: 't01c-peer-recovery-session' }] };
    if (statement.startsWith('insert into api_rate_limits')) return { rows: [{ attempts: 1 }] };
    if (statement.includes('bool_or(direct_sync_enabled)')) {
      return { rows: [{ enabled: database.directEnabled }] };
    }
    if (statement.includes('from app_stores s')) return { rows: database.storeOwned ? [{
      id: 'ST-T01C', branch_id: 'MAIN', slug: 't01c', name: 'T01C Store',
      owner_account_id: 't01c-owner', username: 'owner', namespace_slug: 't01c',
    }] : [] };
    if (statement.includes('max(devices_limit)')) return { rows: [{ devices_limit: 2 }] };
    if (statement.includes('count(*)::int as linked')) return { rows: [{ linked: 0 }] };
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
            devices: new Map([...database.devices].map(([key, value]) => [key, { ...value }])),
            writes: [...database.writes],
          };
          return { rows: [] };
        }
        if (statement === 'commit') {
          database.receipts = working.receipts;
          database.devices = working.devices;
          database.writes = working.writes;
          working = null;
          return { rows: [] };
        }
        if (statement === 'rollback') { working = null; return { rows: [] }; }
        const state = working ?? database;
        if (statement.startsWith('insert into store_recovery_claims')) {
          const key = keyOf(...values.slice(0, 5));
          if (state.receipts.has(key)) return { rows: [], rowCount: 0 };
          state.receipts.set(key, {
            request_fingerprint: values[5], response_json: null,
            expires_at: new Date(Date.now() + 30 * 86400000),
          });
          return { rows: [{ request_id: values[4] }], rowCount: 1 };
        }
        if (statement.startsWith('select request_fingerprint, response_json')) {
          const receipt = state.receipts.get(keyOf(...values));
          return { rows: receipt ? [receipt] : [] };
        }
        if (statement.startsWith('select device_id, role, host_device_id, device_token')) {
          const device = state.devices.get(deviceKey(...values));
          return { rows: device ? [{ ...device }] : [] };
        }
        if (statement.startsWith('select device_id from store_devices')) {
          return { rows: [...state.devices.values()]
            .filter((row) => row.store_id === values[0] && row.branch_id === values[1] &&
              row.role === 'host' && row.device_id !== values[2])
            .map((row) => ({ device_id: row.device_id })) };
        }
        if (statement.startsWith('update store_devices')) {
          for (const row of state.devices.values()) {
            if (row.store_id === values[0] && row.branch_id === values[1] && row.device_id !== values[2]) {
              row.role = row.role === 'host' ? 'client' : row.role;
              row.host_device_id = values[2];
            }
          }
          state.writes.push('transfer-host');
          return { rows: [] };
        }
        if (statement.startsWith('insert into store_devices')) {
          if (failHostClaim) throw new Error('injected host claim write failure');
          state.devices.set(deviceKey(values[0], values[1], values[2]), {
            store_id: values[0], branch_id: values[1], device_id: values[2],
            role: 'host', host_device_id: values[2], device_token: values[6],
            revoked: false, suspended: false, wipe_pending: false,
          });
          state.writes.push('claim-host');
          return { rows: [] };
        }
        if (statement.startsWith('update store_recovery_claims set response_json')) {
          const receipt = state.receipts.get(keyOf(...values.slice(0, 5)));
          if (receipt) receipt.response_json = values[5];
          return { rows: [] };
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

function request(body) {
  return {
    method: 'POST', headers: { authorization: `Bearer ${accountToken()}` },
    body, socket: { remoteAddress: '127.0.0.1' },
  };
}

test('Direct recovery claim receipt replays atomically only while the claimed host remains current', async () => {
  const stub = memoryPool();
  try {
    const { default: handler } = await import('../server_api/sync/recovery/claim.js');
    const body = recoveryBody('claim-1');
    const first = responseRecorder();
    await handler(request(body), first);
    assert.equal(first.statusCode, 200);
    assert.equal(stub.database.writes.filter((write) => write === 'claim-host').length, 1);
    const [receipt] = [...stub.database.receipts.values()];
    assert.equal(typeof receipt.response_json, 'string');
    assert.equal(receipt.response_json.includes(first.body.deviceToken), false);

    const replay = responseRecorder();
    await handler(request(body), replay);
    assert.equal(replay.statusCode, 200);
    assert.equal(replay.body.deviceToken, first.body.deviceToken);
    assert.equal(stub.database.writes.filter((write) => write === 'claim-host').length, 1);

    stub.database.directEnabled = false;
    const noGrant = responseRecorder();
    await handler(request(body), noGrant);
    assert.equal(noGrant.statusCode, 403);
    stub.database.directEnabled = true;
    stub.database.storeOwned = false;
    const ownerChanged = responseRecorder();
    await handler(request(body), ownerChanged);
    assert.equal(ownerChanged.statusCode, 404);
    stub.database.storeOwned = true;

    const mismatch = responseRecorder();
    await handler(request(recoveryBody('claim-1', 'OTHER-KEY')), mismatch);
    assert.equal(mismatch.statusCode, 409);
    assert.equal(stub.database.writes.filter((write) => write === 'claim-host').length, 1);

    const expiredBody = recoveryBody('claim-expired');
    const expiredFirst = responseRecorder();
    await handler(request(expiredBody), expiredFirst);
    assert.equal(expiredFirst.statusCode, 200);
    const expiredReceipt = [...stub.database.receipts.values()][1];
    expiredReceipt.expires_at = new Date(Date.now() - 1000);
    const expiredReplay = responseRecorder();
    await handler(request(expiredBody), expiredReplay);
    assert.equal(expiredReplay.statusCode, 409);

    const host = stub.database.devices.get('ST-T01C\u0000MAIN\u0000t01c-host-device');
    host.role = 'client';
    const transferred = responseRecorder();
    await handler(request(body), transferred);
    assert.equal(transferred.statusCode, 409);
    assert.equal(stub.database.writes.filter((write) => write === 'claim-host').length, 2);
  } finally {
    stub.restore();
  }
});

test('Direct recovery claim rolls back receipt and host state after a late transaction failure', async () => {
  const stub = memoryPool({ failHostClaim: true });
  try {
    const { default: handler } = await import('../server_api/sync/recovery/claim.js');
    const failed = responseRecorder();
    await handler(request(recoveryBody('claim-fail')), failed);
    assert.equal(failed.statusCode, 500);
    assert.equal(stub.database.receipts.size, 0);
    assert.equal(stub.database.devices.size, 0);
    assert.equal(stub.database.writes.length, 0);
  } finally {
    stub.restore();
  }
});
