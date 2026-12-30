import assert from 'node:assert/strict';
import test from 'node:test';
import pg from 'pg';

process.env.DATABASE_URL ||= 'postgres://audit:audit@127.0.0.1:5432/audit';
process.env.DIRECT_SYNC_STORE_ID = '';

function responseRecorder() {
  return {
    statusCode: 0,
    body: null,
    status(code) { this.statusCode = code; return this; },
    json(body) { this.body = body; return this; },
    setHeader() {},
  };
}

function pairingRequest(body) {
  return {
    method: 'POST',
    headers: {
      'x-device-id': 'sys022-host-device',
      'x-device-token': 'sys022-host-token',
      'x-forwarded-for': '127.0.0.1',
    },
    body,
    socket: { remoteAddress: '127.0.0.1' },
  };
}

function memoryPool() {
  const database = {
    codes: new Map(),
    receipts: new Map(),
  };
  const key = (store, branch, host, transport, requestId) =>
    [store, branch, host, transport, requestId].join('\u0000');
  const originalQuery = pg.Pool.prototype.query;
  pg.Pool.prototype.query = async (text, values = []) => {
    const statement = String(text).trim().toLowerCase();
    if (statement.startsWith('insert into api_rate_limits')) {
      return { rows: [{ attempts: 1 }] };
    }
    if (statement.includes('from app_subscriptions')) {
      return { rows: [{ enabled: true }] };
    }
    if (statement.includes('from store_devices') && statement.includes('limit 1')) {
      return { rows: [{
        device_id: values[2], role: 'host', transport: 'direct',
        active_transport: 'direct', revoked: false, suspended: false,
        device_token: 'sys022-host-token',
      }] };
    }
    if (statement.startsWith('insert into device_pairing_code_requests') &&
        statement.includes('select store_id')) {
      for (const row of database.codes.values()) {
        if (!row.request_id ||
            !(row.expires_at <= Date.now() || row.claimed_at != null)) continue;
        const id = key(row.store_id, row.branch_id, row.host_device_id,
          row.transport, row.request_id);
        database.receipts.set(id, {
          status: row.claimed_at == null ? 'expired' : 'consumed',
          expires_at: row.expires_at,
        });
      }
      return { rows: [] };
    }
    if (statement.startsWith('delete from device_pairing_codes')) {
      for (const [code, row] of database.codes) {
        if (row.expires_at <= Date.now() || row.claimed_at != null) {
          database.codes.delete(code);
        }
      }
      return { rows: [] };
    }
    if (statement.includes('from device_pairing_codes') &&
        statement.includes('request_id =')) {
      const [store, branch, host, transport, requestId] = values;
      const row = [...database.codes.values()].find((candidate) =>
        candidate.store_id === store && candidate.branch_id === branch &&
        candidate.host_device_id === host && candidate.transport === transport &&
        candidate.request_id === requestId && candidate.expires_at > Date.now() &&
        candidate.claimed_at == null);
      if (row) return { rows: [{ ...row }] };
      if (statement.includes('select status')) {
        const receipt = database.receipts.get(key(store, branch, host, transport, requestId));
        return { rows: receipt ? [{ status: receipt.status }] : [] };
      }
      return { rows: [] };
    }
    if (statement.startsWith('select code from device_pairing_codes')) {
      return { rows: database.codes.has(values[0]) ? [{ code: values[0] }] : [] };
    }
    if (statement.startsWith('insert into device_pairing_codes')) {
      const [code, store, branch, host, name, transport, requestId, ttlMinutes] = values;
      const scopeKey = key(store, branch, host, transport, requestId);
      const activeIntent = [...database.codes.values()].some((row) =>
        requestId && row.store_id === store && row.branch_id === branch &&
        row.host_device_id === host && row.transport === transport &&
        row.request_id === requestId);
      if (database.codes.has(code) || activeIntent) return { rows: [] };
      const row = {
        code, store_id: store, branch_id: branch, host_device_id: host,
        host_device_name: name, transport, request_id: requestId,
        expires_at: Date.now() + Number(ttlMinutes) * 60_000,
        claimed_at: null,
      };
      database.codes.set(code, row);
      return { rows: [{ ...row }] };
    }
    if (statement.startsWith('insert into device_pairing_code_requests')) {
      const [store, branch, host, transport, requestId, status, expiresAt] = values;
      const id = key(store, branch, host, transport, requestId);
      if (!database.receipts.has(id)) {
        database.receipts.set(id, { status, expires_at: expiresAt });
      }
      return { rows: [] };
    }
    return { rows: [] };
  };
  return {
    database,
    restore() { pg.Pool.prototype.query = originalQuery; },
  };
}

test('pairing authority replays the same active intent, rejects expired/consumed intents, and accepts old callers', async () => {
  const stub = memoryPool();
  try {
    const { default: handler } = await import('../server_api/sync/pairing/create.js');
    const base = {
      storeId: 'ST-SYS022', branchId: 'BR-SYS022',
      hostDeviceId: 'sys022-host-device', hostDeviceName: 'Audit Host',
      transport: 'direct', ttlMinutes: 5,
    };
    const call = async (body) => {
      const res = responseRecorder();
      await handler(pairingRequest(body), res);
      return res;
    };

    const first = await call({ ...base, requestId: 'sys022-authority-replay-01' });
    assert.equal(first.statusCode, 200);
    const replay = await call({ ...base, requestId: 'sys022-authority-replay-01' });
    assert.equal(replay.statusCode, 200);
    assert.equal(replay.body.code, first.body.code);
    assert.equal(stub.database.codes.size, 1);

    const explicitNew = await call({ ...base, requestId: 'sys022-authority-new-0002' });
    assert.equal(explicitNew.statusCode, 200);
    assert.notEqual(explicitNew.body.code, first.body.code);

    const oldCallOne = await call(base);
    const oldCallTwo = await call(base);
    assert.equal(oldCallOne.statusCode, 200);
    assert.equal(oldCallTwo.statusCode, 200);
    assert.notEqual(oldCallOne.body.code, oldCallTwo.body.code);

    const expiring = await call({ ...base, requestId: 'sys022-authority-expired-03' });
    const expiringRow = stub.database.codes.get(expiring.body.code);
    expiringRow.expires_at = Date.now() - 1;
    const expiredReplay = await call({ ...base, requestId: 'sys022-authority-expired-03' });
    assert.equal(expiredReplay.statusCode, 409);
    assert.equal(stub.database.codes.has(expiring.body.code), false);

    const consumed = await call({ ...base, requestId: 'sys022-authority-used-0004' });
    stub.database.codes.get(consumed.body.code).claimed_at = Date.now();
    const consumedReplay = await call({ ...base, requestId: 'sys022-authority-used-0004' });
    assert.equal(consumedReplay.statusCode, 409);
    assert.equal(stub.database.codes.has(consumed.body.code), false);
  } finally {
    stub.restore();
  }
});
