import assert from 'node:assert/strict';
import test from 'node:test';
import pg from 'pg';

process.env.DATABASE_URL ||= 'postgres://audit:audit@127.0.0.1:5432/audit';

test('unauthenticated subscriber requests do not initialize control-plane tables', async () => {
  const originalQuery = pg.Pool.prototype.query;
  const statements = [];
  pg.Pool.prototype.query = async function (text) {
    statements.push(String(text).trim().toLowerCase());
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

    await handler({ method: 'GET', headers: {}, body: {} }, response);

    assert.equal(response.statusCode, 401);
    assert.equal(response.body?.ok, false);
    assert.deepEqual(
      statements,
      [],
      'denied requests must not run schema DDL or data migration statements',
    );
  } finally {
    pg.Pool.prototype.query = originalQuery;
  }
});
