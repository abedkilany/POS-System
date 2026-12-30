import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import test from 'node:test';
import pg from 'pg';

const databaseUrl = String(process.env.R17_TEST_DATABASE_URL || '').trim();
const request = {
  loginName: 'audit-owner@audit-store',
  resetCode: 'AUDITRESET01',
  newPassword: 'AuditNewResetPassword123',
  requestId: 'audit-support-reset-request-01',
};

function invoke(url, bodies) {
  const run = spawnSync(process.execPath, ['--input-type=module', '-e', `
    import handler from './server_api/auth/password-reset.js';
    const payloads = JSON.parse(process.env.AUDIT_SEC010_INPUT);
    const results = [];
    for (const body of payloads) {
      const response = {
        status(code) { this.code = code; return this; },
        json(value) { results.push({code: this.code, body: value}); return this; },
      };
      await handler({ method: 'POST', body }, response);
    }
    process.stdout.write(JSON.stringify(results));
    process.exit(0);
  `], {
    env: { ...process.env, DATABASE_URL: url, AUDIT_SEC010_INPUT: JSON.stringify(bodies) },
    encoding: 'utf8',
  });
  assert.equal(run.status, 0, run.stderr);
  return JSON.parse(run.stdout);
}

test('SEC-010 authority atomically consumes a grant and replays the confirmed reset once',
  { skip: !databaseUrl && 'Set R17_TEST_DATABASE_URL to a disposable PostgreSQL database.' },
  async () => {
    const schema = `r18_sec010_${randomBytes(6).toString('hex')}`;
    const adminPool = new pg.Pool({ connectionString: databaseUrl });
    let database;
    try {
      await adminPool.query(`create schema "${schema}"`);
      const scoped = new URL(databaseUrl);
      scoped.searchParams.set('options', `-c search_path=${schema}`);
      database = new pg.Pool({ connectionString: scoped.toString() });
      await database.query(`
        create table app_accounts (
          id text primary key, username text not null, namespace_slug text not null,
          password_hash text not null, account_type text not null, updated_at timestamptz
        );
        create table app_stores (
          id text primary key, owner_account_id text not null,
          slug text not null, name text not null, branch_id text not null
        );
        create table auth_sessions (
          id text primary key, account_id text not null, revoked_at timestamptz
        );
        create table password_reset_grants (
          id text primary key, account_id text not null references app_accounts(id),
          code_hash text not null unique, expires_at timestamptz not null, used_at timestamptz
        );
        insert into app_accounts values ('a', 'audit-owner', 'audit-store', 'old', 'store_owner', now());
        insert into app_stores values ('ST-AUDIT', 'a', 'audit-store', 'Audit store', 'BR-AUDIT');
        insert into auth_sessions values ('prior', 'a', null);
        create function reject_revoke() returns trigger language plpgsql as $$
          begin raise exception 'SEC-010 late revocation failure'; end
        $$;
        create trigger reject_revoke before update on auth_sessions
        for each row execute function reject_revoke();
      `);
      const codeHash = createHash('sha256').update(request.resetCode).digest('hex');
      await database.query(
        "insert into password_reset_grants values ('g','a',$1,now()+interval '5 minutes',null)",
        [codeHash],
      );
      const readback = async () => (await database.query(`
        select a.password_hash, g.used_at, g.completion_request_id, g.completion_result, s.revoked_at
        from app_accounts a
        join password_reset_grants g on g.account_id = a.id
        join auth_sessions s on s.account_id = a.id
        where s.id = 'prior'
      `)).rows[0];

      const [failed] = invoke(scoped.toString(), [request]);
      assert.equal(failed.code, 500);
      assert.equal((await readback()).password_hash, 'old');
      assert.equal((await readback()).used_at, null);
      assert.equal((await readback()).completion_result, null);
      assert.equal((await readback()).revoked_at, null);
      await database.query('drop trigger reject_revoke on auth_sessions');

      const [first] = invoke(scoped.toString(), [request]);
      assert.equal(first.code, 200);
      const committed = await readback();
      assert.notEqual(committed.password_hash, 'old');
      assert.ok(committed.used_at && committed.revoked_at);
      assert.equal(committed.completion_request_id, request.requestId);
      assert.deepEqual(committed.completion_result, first.body);
      assert.ok(!JSON.stringify(committed.completion_result).includes(request.newPassword));
      assert.ok(!JSON.stringify(committed.completion_result).includes(request.resetCode));

      const [replay, changed, another] = invoke(scoped.toString(), [
        request,
        { ...request, newPassword: 'DifferentAuditPassword456' },
        { ...request, requestId: 'other-audit-request-02' },
      ]);
      assert.deepEqual(replay, first);
      assert.equal(changed.code, 400);
      assert.equal(another.code, 400);
      assert.deepEqual(await readback(), committed);
    } finally {
      if (database) await database.end();
      await adminPool.query(`drop schema if exists "${schema}" cascade`);
      await adminPool.end();
    }
  },
);
