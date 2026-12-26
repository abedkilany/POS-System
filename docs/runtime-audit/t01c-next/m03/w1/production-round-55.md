# M03 W1 production round 55 — AUX-006 assistant exchange start

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: worker assignment is `gpt-6-luna / high`; environment introspection is unavailable.
- Execution state: `NOT_RUN`. No tests, analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Source snapshot reviewed: `02b8cef554d2caf26b485b6813e366963d97ee49`.
- Proposed disposition: `AUX-006.failure_atomicity` remains `PARTIAL / IMPLEMENTATION_DEFECT`; the split is source-backed and the witness remains unrun.

## Source trace and invariant

`AssistantChatHistoryStore.beginExchange` looks up or creates the conversation at `assistant_chat_history_store.dart:144-184`; for a new conversation it commits the `assistant_conversations` insert at lines 167-184. It then creates a turn ID and separately inserts a pending row into `assistant_chat_turns` at lines 186-195 and following. There is no enclosing transaction over the conversation and first-turn writes. The expected invariant is that a failed begin operation leaves no durable conversation/turn pair partially created, or leaves a consistent recoverable conversation with an explicit pending/error state.

Existing unrun witness: `test/runtime_audit_t01c_m03_w1_assistant_start_failure_atomicity_test.dart`, selector `failed assistant exchange insert leaves no turn but an orphan conversation`, lines 9-42; SHA-256 `e5ab7e2ba7b94d42cf718ac611bde274dff5c4fb9c142ac759f9b075d6226f05`. It injects a SQLite abort on the turn insert, queries both tables independently, finds one conversation and zero turns, and verifies `listConversations` omits the zero-turn record. It establishes this bounded durable split in the unrun witness, not recovery or cleanup behavior.

Source SHA-256: `03a91e893ba6cb0d30eac39b8104a54c21d61035678bc6433d42c9f04c45152a` (`assistant_chat_history_store.dart`).

## Proposed future remediation and test

No source change is authorized. Minimal future fix candidate: wrap creation of a new conversation and its first pending turn in one SQLite transaction. Preserve the existing-conversation path's intended semantics. A focused future failure witness should keep the injected turn-insert abort and assert both tables match their preimages after the transaction fails; a success witness should still read back exactly one conversation and one pending turn. Current evidence remains `NOT_RUN`.
