import { randomUUID } from 'node:crypto';
import { sql, withTransaction } from '../_db.js';

export async function ensureAdminRequestReceiptsTable() {
  await sql`
    create table if not exists admin_mutation_receipts (
      admin_account_id text not null,
      operation text not null,
      request_id text not null,
      target_account_id text not null,
      payload_fingerprint text not null,
      status_code integer not null default 200,
      response_json jsonb not null default '{}'::jsonb,
      created_at timestamptz not null default now(),
      primary key (admin_account_id, operation, request_id)
    )
  `;
}

function receiptConflict(message) {
  const error = new Error(message);
  error.statusCode = 409;
  return error;
}

export async function runAdminRequestReceipt({
  adminAccountId,
  operation,
  requestId,
  targetAccountId,
  payloadFingerprint,
  execute,
}) {
  // Older deployed clients did not send request IDs. Keep their one-shot
  // behavior while scoped idempotency is available to upgraded clients.
  const cleanRequestId = String(requestId || '').trim() ||
    `legacy-${randomUUID()}`;
  await ensureAdminRequestReceiptsTable();
  return withTransaction(async (client) => {
    const inserted = await client.query(
      `insert into admin_mutation_receipts
         (admin_account_id, operation, request_id, target_account_id,
          payload_fingerprint, status_code, response_json)
       values ($1, $2, $3, $4, $5, 200, '{}'::jsonb)
       on conflict (admin_account_id, operation, request_id) do nothing
       returning request_id`,
      [adminAccountId, operation, cleanRequestId, targetAccountId,
        payloadFingerprint],
    );
    if (inserted.rows.length === 0) {
      const existing = await client.query(
        `select target_account_id, payload_fingerprint, status_code, response_json
           from admin_mutation_receipts
          where admin_account_id = $1 and operation = $2 and request_id = $3`,
        [adminAccountId, operation, cleanRequestId],
      );
      const row = existing.rows[0];
      if (!row || row.target_account_id !== targetAccountId ||
          row.payload_fingerprint !== payloadFingerprint) {
        throw receiptConflict('Request id was already used for a different admin action.');
      }
      return {
        statusCode: row.status_code,
        body: { ...row.response_json, replayed: true },
      };
    }

    const result = await execute(client);
    await client.query(
      `update admin_mutation_receipts
          set status_code = $4, response_json = $5::jsonb
        where admin_account_id = $1 and operation = $2 and request_id = $3`,
      [adminAccountId, operation, cleanRequestId, result.statusCode,
        JSON.stringify(result.receiptBody ?? result.body)],
    );
    return result;
  });
}
