# M02 architect static review — production batch 01

These are source/test inspections only. No test, analyzer, build, application, or Actions command was run. Every candidate remains `NOT_RUN`.

## W2 PRD-024.concurrency — candidate `806555e2`

The widget witness opens two product forms and asserts both quick-grid IDs in the final settings row and mirror. The form submissions are tapped sequentially; there is no storage barrier or assertion that both handlers captured the same preimage before a write. It therefore does not establish a lost-update schedule. Keep `MISSING` / `NOT_RUN`.

Refs: `test/runtime_audit_t01c_m02_w2_quick_product_concurrency_test.dart`; `lib/features/products/products_page_methods_02.dart:606-679`; `lib/core/services/local_database_service_impl_03.dart:79-117`.

## W1 SEC-014.permissions — candidate `e28d8962`

The test seeds a suspended client with no active user and checks the suspended notice and “Check resume status” affordance. It does not tap the action, identify the actor policy, or observe a sync request/result. Visibility alone does not prove permission behavior. Keep `MISSING` / `NOT_RUN`.

Refs: `test/runtime_audit_t01c_m02_w1_suspended_client_resume_affordance_test.dart`; `lib/features/security/login_gate_page.dart:221-235`; `lib/features/security/login_gate_page_methods_01.dart:67-92`; `lib/core/sync_unified/unified_auto_sync_controller.dart:121-132`.

## W3 SEC-012.concurrency — candidate `a319e50d`

The completer barrier proves two mocked POST calls reach the transport before either response is released. Both responses are synthetic success; the candidate does not update or inspect server credential state, owner cache, or durable local state, and it bypasses the single-dialog `saving` guard. Keep `MISSING` / `NOT_RUN` pending an observable and supported multi-caller credential contract.

Refs: `test/runtime_audit_t01c_m02_w3_owner_password_concurrency_test.dart`; `lib/core/services/account_auth_service.dart:487-509`; `lib/features/account/store_account_dashboard_page.dart:60-111`.

## W2 SET-009.failure_atomicity — candidate `06795418`

The injected app identity settings failure leaves the changed device name in cache while the settings row and sync event retain their preimages. After removing the trigger, a full reload restores the durable device-name preimage. This is a failure split plus subsequent reload result; it does not establish atomic rollback or an approved recovery contract. Keep `MISSING` / `NOT_RUN`.

Refs: `test/runtime_audit_t01c_m02_w2_device_name_failure_atomicity_test.dart`; `lib/data/app_store_identity_users.dart:64-90`; `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`.
