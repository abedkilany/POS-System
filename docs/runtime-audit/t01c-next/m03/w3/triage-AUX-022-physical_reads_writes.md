# M03-W3 proposal — `AUX-022.physical_reads_writes`

- **Pinned central current:** `PARTIAL / TEST_ONLY`, reason `ADMIN_DELETE_LOCAL_CACHE_READBACK_ONLY`; source snapshot `21992f8889976dc2c9a5988d39f2944eca8e1af2`; execution `NOT_RUN`.
- **Proposed:** retain `PARTIAL / TEST_ONLY`. Existing candidate `test/runtime_audit_t01c_m03_w3_admin_subscriber_delete_physical_reads_test.dart`, selector `M03 subscriber deletion leaves the persisted local admin cache unchanged`, file SHA-256 `629882a885e9bae8853fe2420f1bbf516b88f1cb2acf44394fac9c5bd81a5b9c`, drives the AdminSubscribersPage delete flow against a mock receiver and independently reads the SQLite `AccountAuthCache` row before and after. It proves the client's local cache is not changed by that response.
- **Indexed route:** `lib/features/admin/admin_subscribers_page_split_01.dart:400-425`.
- **Limit:** the receiving service is mocked; its durable subscriber/account tables cannot be read from this repository. Do not extend this local assertion into a claim about server persistence. Keep open for a receiver-owned physical read/write witness.
- **Candidate is uncompiled and unexecuted.** No test, analyzer, build, app, or Actions was run.
