# M03-W3 proposal — `AUX-022.permissions`

- **Pinned central current:** `PARTIAL / TEST_ONLY`, reason `ADMIN_DELETE_403_IS_SERVICE_MAPPING_ONLY`; source snapshot `21992f8889976dc2c9a5988d39f2944eca8e1af2`; execution `NOT_RUN`.
- **Proposed:** retain `PARTIAL / TEST_ONLY`. Existing candidate `test/runtime_audit_t01c_m03_w3_admin_subscriber_delete_boundary_test.dart`, selector `M03 subscriber delete returns the endpoint permission denial`, file SHA-256 `465c921da454a28e7aca785fcdce1d4f735c8ba8120ec875c3c3ffc6ff183445`, asserts that a mock endpoint's 403 maps to an error result. It does not establish that an authenticated restricted actor is denied by the actual endpoint.
- **Indexed route:** `lib/features/admin/admin_subscribers_page_split_01.dart:400-425` dispatches the selected subscriber deletion; `lib/app_split_02.dart:563-577` is the platform-admin page route.
- **Limit:** backend authorization is external to this repository and is not controlled by a mock 403. No additional actor test can prove the server gate here. Keep open pending a backend-owned authorization witness.
- **Candidate is uncompiled and unexecuted.** No test, analyzer, build, app, or Actions was run.
