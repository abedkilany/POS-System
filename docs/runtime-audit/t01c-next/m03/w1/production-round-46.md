# M03 W1 production round 46

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: unavailable for introspection; not verified.
- Execution state: `NOT_RUN`. No tests, analyzer, build, app, or Actions were run.
- Branch: `audit/t01c/next/m03/w1-production`.

## AUX-045.concurrency

Transferred from M03-W2. Added
`test/runtime_audit_t01c_m03_w1_assistant_new_chat_inflight_concurrency_test.dart`.
The witness configures the real Assistant settings path with a Gemini key,
model, and consent; then runs the actual `AssistantChatPage` with
`http.runWithClient` and a `MockClient` whose provider response is held by a
completer. Static verification of this control method is supported by the
existing M03 assistant attachment and provider-model refresh witnesses, which
use the same `http.runWithClient` mechanism with this application's actual
provider transport.

While the request is held, the test checks the exact Gemini interactions POST,
provider key header, disabled New Chat control, and a single durable pending
exchange under its original conversation ID. It taps New Chat while disabled
and checks that conversation and pending exchange remain unchanged. After
releasing a successful provider response, it checks the same conversation has
one completed exchange with the returned assistant text. This covers only the
in-flight UI and local conversation concurrency boundary. The witness was not
run.
