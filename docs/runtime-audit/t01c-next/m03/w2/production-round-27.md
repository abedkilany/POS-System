# M03-W2 production round 27

- Requested model: `gpt-6-luna / high`.
- Runtime model and reasoning configuration: unverified; runtime introspection is unavailable.
- Execution: `NOT_RUN` (test, analyzer, build, application, and actions were not invoked).
- Candidate key: `AUX-002.failure_atomicity`.
- Test declaration: `test/runtime_audit_t01c_m03_w2_update_failure_preserves_previous_test.dart`, selector `AUX-002 failed newer download preserves the prior installer record`.
- Witness: first download a valid installer, then make a distinct newer-release request fail with HTTP 503; assert the original file bytes and durable record remain readable.
- Limits: Windows-only declaration; it covers the local installer-download commit boundary and does not establish installer execution or release publication behavior.
