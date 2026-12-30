import assert from 'node:assert/strict';
import { createHmac, pbkdf2Sync, randomBytes } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import test from 'node:test';
import pg from 'pg';

const databaseUrl = String(process.env.R18_TEST_DATABASE_URL || '').trim();

function scopedDatabaseUrl(schema) {
  const url = new URL(databaseUrl);
  url.searchParams.set('options', `-c search_path=${schema}`);
  return url.toString();
}

function accountToken(secret) {
  const payload = Buffer.from(JSON.stringify({
    sessionId: 'ses-owner-current',
    accountId: 'audit-password-owner',
    username: 'owner',
    namespace: 'audit-store',
    storeId: 'ST-PASSWORD-AUDIT',
    branchId: 'BR-PASSWORD-AUDIT',
    type: 'store_account',
    exp: Math.floor(Date.now() / 1000) + 900,
  })).toString('base64url');
  return `${payload}.${createHmac('sha256', secret).update(payload).digest('base64url')}`;
}

function invokeHandler(scopedUrl, secret, body, mode = 'concurrent') {
  const script = `
    import { default as handler } from './server_api/account/change-password.js';
    const body = ${JSON.stringify(body)};
    const token = ${JSON.stringify(accountToken(secret))};
    function recorder() {
      return {
        statusCode: 0, body: null,
        status(code) { this.statusCode = code; return this; },
        json(value) { this.body = value; return this; },
        setHeader() {},
      };
    }
    async function call(payload) {
      const response = recorder();
      await handler({ method: 'POST', headers: { authorization: 'Bearer ' + token }, body: payload }, response);
      return { statusCode: response.statusCode, body: response.body };
    }
    if (${JSON.stringify(mode)} === 'distinct') {
      const alternateBody = {
        ...body,
        requestId: body.requestId + '-competing',
        newPassword: 'OwnerOther456',
      };
      const [first, competing] = await Promise.all([call(body), call(alternateBody)]);
      const winnerBody = first.statusCode === 200 ? body : alternateBody;
      const winner = first.statusCode === 200 ? first : competing;
      const loser = first.statusCode === 401 ? first : competing;
      const [duplicateA, duplicateB] = await Promise.all([
        call(winnerBody), call(winnerBody),
      ]);
      const differentIntent = await call({
        ...winnerBody,
        newPassword: 'ChangedAgain456',
      });
      process.stdout.write(JSON.stringify({
        first, competing, winner, loser, winnerBody,
        duplicateA, duplicateB, differentIntent,
      }));
    } else {
      const replay = await call(body);
      process.stdout.write(JSON.stringify({ replay }));
    }
    process.exit(0);
  `;
  const result = spawnSync(process.execPath, ['--input-type=module', '-e', script], {
    encoding: 'utf8',
    env: {
      ...process.env,
      DATABASE_URL: scopedUrl,
      ACCOUNT_JWT_SECRET: secret,
      ADMIN_JWT_SECRET: 'audit-password-admin-secret',
    },
  });
  assert.equal(result.status, 0, result.stderr);
  return JSON.parse(result.stdout);
}

test('SEC-012 distinct concurrent intents select one password update, revoke peers, and replay the receipt after restart', {
  skip: databaseUrl
    ? false
    : 'set R18_TEST_DATABASE_URL to a dedicated disposable Postgres database',
}, async () => {
  const schema = `t01c_password_${randomBytes(6).toString('hex')}`;
  const secret = 'audit-password-signing-secret';
  const adminPool = new pg.Pool({ connectionString: databaseUrl });
  let scopedPool;
  try {
    await adminPool.query(`create schema "${schema}"`);
    const scopedUrl = scopedDatabaseUrl(schema);
    scopedPool = new pg.Pool({ connectionString: scopedUrl });
    await scopedPool.query(`
      create table app_accounts (
        id text primary key, username text not null, full_name text not null default '',
        namespace_slug text not null, password_hash text not null,
        status text not null default 'active', account_type text not null default 'store_owner',
        updated_at timestamptz not null default now()
      );
      create table app_stores (
        id text primary key, owner_account_id text not null, slug text not null,
        name text not null, branch_id text not null
      );
      create table auth_sessions (
        id text primary key, account_id text not null, revoked_at timestamptz,
        expires_at timestamptz not null
      );
      create table password_update_events (
        event_id bigserial primary key, account_id text not null,
        updated_at timestamptz not null default now()
      );
      create function audit_password_update() returns trigger language plpgsql as $$
      begin
        insert into password_update_events (account_id) values (new.id);
        return new;
      end;
      $$;
      create trigger count_owner_password_updates
      after update of password_hash on app_accounts
      for each row execute function audit_password_update();
    `);
    const initialPassword = 'OwnerBefore456';
    const salt = 'audit-salt';
    const hash = pbkdf2Sync(initialPassword, salt, 120000, 32, 'sha256').toString('hex');
    await scopedPool.query(
      `insert into app_accounts (id, username, namespace_slug, password_hash) values ($1, $2, $3, $4)`,
      ['audit-password-owner', 'owner', 'audit-store', `pbkdf2_sha256$120000$${salt}$${hash}`],
    );
    await scopedPool.query(
      `insert into app_stores (id, owner_account_id, slug, name, branch_id) values ($1, $2, $3, $4, $5)`,
      ['ST-PASSWORD-AUDIT', 'audit-password-owner', 'audit-store', 'Audit Store', 'BR-PASSWORD-AUDIT'],
    );
    await scopedPool.query(
      `insert into auth_sessions (id, account_id, expires_at) values
         ('ses-owner-current', 'audit-password-owner', now() + interval '1 day'),
         ('ses-owner-other', 'audit-password-owner', now() + interval '1 day')`,
    );

    const body = {
      requestId: 'audit-owner-password-intent-1',
      accountId: 'audit-password-owner',
      storeId: 'ST-PASSWORD-AUDIT',
      branchId: 'BR-PASSWORD-AUDIT',
      currentPassword: initialPassword,
      newPassword: 'OwnerAfter789',
    };
    const firstProcess = invokeHandler(scopedUrl, secret, body, 'distinct');
    assert.equal(firstProcess.winner.statusCode, 200);
    assert.equal(firstProcess.loser.statusCode, 401);
    assert.deepEqual(
      [firstProcess.first.statusCode, firstProcess.competing.statusCode].sort(),
      [200, 401],
    );
    assert.equal(firstProcess.duplicateA.statusCode, 200);
    assert.equal(firstProcess.duplicateB.statusCode, 200);
    assert.deepEqual(firstProcess.duplicateA.body, firstProcess.winner.body);
    assert.deepEqual(firstProcess.duplicateB.body, firstProcess.winner.body);
    assert.equal(firstProcess.differentIntent.statusCode, 409);

    const replayProcess = invokeHandler(
      scopedUrl, secret, firstProcess.winnerBody, 'replay',
    );
    assert.equal(replayProcess.replay.statusCode, 200);
    assert.deepEqual(replayProcess.replay.body, firstProcess.winner.body);
    const account = await scopedPool.query(
      `select password_hash from app_accounts where id = $1`,
      ['audit-password-owner'],
    );
    const writes = await scopedPool.query(
      `select event_id from password_update_events where account_id = $1`,
      ['audit-password-owner'],
    );
    assert.equal(writes.rows.length, 1, 'same-intent retries and competing intent do not write twice');
    const storedHash = account.rows[0].password_hash;
    assert.notEqual(storedHash, `pbkdf2_sha256$120000$${salt}$${hash}`);
    const [, iterations, newSalt, newHash] = storedHash.split('$');
    const changedHash = pbkdf2Sync(
      firstProcess.winnerBody.newPassword,
      newSalt,
      Number(iterations),
      32,
      'sha256',
    ).toString('hex');
    assert.equal(changedHash, newHash);

    const sessions = await scopedPool.query(
      `select id, revoked_at from auth_sessions where account_id = $1 order by id`,
      ['audit-password-owner'],
    );
    assert.equal(sessions.rows.find((row) => row.id === 'ses-owner-current').revoked_at, null);
    assert.ok(sessions.rows.find((row) => row.id === 'ses-owner-other').revoked_at);
    const receiptRows = await scopedPool.query(
      `select request_id from account_password_change_receipts where account_id = $1`,
      ['audit-password-owner'],
    );
    assert.equal(receiptRows.rows.length, 1, 'losing intent does not leave an incomplete receipt');
    const receipts = await scopedPool.query(
      `select request_fingerprint, protected_response from account_password_change_receipts
       where account_id = $1 and request_id = $2`,
      ['audit-password-owner', firstProcess.winnerBody.requestId],
    );
    assert.equal(receipts.rows.length, 1);
    assert.equal(receipts.rows[0].protected_response.includes(body.newPassword), false);
    assert.equal(receipts.rows[0].protected_response.includes(body.currentPassword), false);
    assert.equal(receipts.rows[0].request_fingerprint.includes(body.newPassword), false);
    assert.equal(receipts.rows[0].request_fingerprint.includes(body.currentPassword), false);
    const envelope = JSON.parse(receipts.rows[0].protected_response);
    assert.equal(envelope.operation, 'account_owner_password_change');
    assert.equal(envelope.version, 1);
  } finally {
    if (scopedPool) await scopedPool.end();
    await adminPool.query(`drop schema if exists "${schema}" cascade`);
    await adminPool.end();
  }
});
