# R18 central integration — 2026-12-30

Base: `4efb5d6db6d6b91571378a6703e3dc9b7edb3f9e`. All six architect branches were compared against this exact base. Their 60 changed paths are disjoint. The production Dart sources and test callers were inspected statically to identify integration/API and lifecycle risks. This is integration before formal acceptance. No acceptance ledger entries were changed. Execution remains NOT_RUN; no tests, Analyzer, build, app, Actions, or main merge.

## Integration disposition

| Branch | Head | Integrated paths | Held paths |
| --- | --- | ---: | ---: |
| audit/t01c/r18/a01 | `9c59946a7e7652ab941ec55c67fd5462eebcce7d` | 5 | 0 |
| audit/t01c/r18/a02 | `7f07f70141a434d97eef1bcf9ab9aaa0e2dad735` | 4 | 0 |
| audit/t01c/r18/a03 | `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` | 8 | 15 |
| audit/t01c/r18/a04 | `5fb894a9384fb8def00dd7d78e2dedea6ae5229a` | 2 | 0 |
| audit/t01c/r18/a05 | `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` | 11 | 3 |
| audit/t01c/r18/a06 | `def15476e1c70200c64a309ae8a8fe13797eee48` | 11 | 1 |

All reports are preserved, including claims from branches whose implementation is held. The integrated permission guards in both A03 monitoring implementations retain the existing `syncManage` boundary. The A05 costing guard keeps the production lock and existing test-store bypass. A06 share return propagation updates its production caller and existing typed Future.wait test; startup backfill cache publication is delayed until the SQL commit. A01, A04 and the remaining A05/A06 written witnesses are review inputs only. The SAL-004 authored test was corrected centrally to remove a duplicate AppStore disposal: the Phase 5 shutdown helper already prepares and disposes the store.

## Held implementation/test groups

- A03 transfer / approval / activation (SYS-018/019/020): the new SQLite transaction calls LocalDatabaseService.setString, which updates its scalar mirror immediately. The underlying _persistBusinessChangesAndSync catches rollback and restores sequence only. An outbox write failure after receipt/identity writes can leave a fictitious successful receipt or wrong cached identity/approval state. The new test injects at the first identity write and does not cover the later failure. Approval's fallback receipt also keys repeated future approvals of the same target to the same fallback when no pending timestamp exists. Preserve source/interface/UI/tests together until durable receipt and mirror rollback are fixed.
- A03 cleanup (AUX-004): typed deletion is a substantive improvement but cleanup still publishes in-memory removals before awaits; _saveSyncStateOnly uses immediate mirror updates within the outer transaction. Catch restores collection lists but not the scalar mirror, and legacy writes can partially commit. The direct deletion helper needs a bounded transactional persistence design, including safe handling of dependent records and rollback. Preserve source and four related witnesses together.
- A05 AUX-010/AUX-026: injected VentioApp always disposes its externally supplied AppStore, and M03Fixture.close subsequently disposes it again. Both new tests use SizedBox without importing flutter widgets/material. The 500ms startup timer is not driven by the witness's runAsync wait. Hold the startup seam and both tests together.
- A06 ACC-011: new test references DeviceRole/SyncMode without importing app_identity.dart. Its host and receiver are created through a helper that reopens the default database and does not clear cheque rows, rather than establishing independent receiver storage. Hold until a separate receiver fixture is authored.

All held changes are preserved on their original branches; do not cherry-pick those groups without correction. No execution or formal acceptance is implied.

## Exact file manifest

- INTEGRATED `docs/runtime-audit/t01c-next/R18_A01_REPORT.md` — `9c59946a7e7652ab941ec55c67fd5462eebcce7d` / `fb6d8aba98d8cc997a5a236efea235bf800d0d0f`
- INTEGRATED `docs/runtime-audit/t01c-next/R18_A01_SYS_REVIEW.md` — `9c59946a7e7652ab941ec55c67fd5462eebcce7d` / `54f8a43f0997c125e1fcebec37a91cced4cb507b`
- INTEGRATED `docs/runtime-audit/t01c-next/r18/A01_SECURITY_REVIEW.md` — `9c59946a7e7652ab941ec55c67fd5462eebcce7d` / `6e163d5ffea3bfebc69b2cb883d5357f7ef402fa`
- INTEGRATED `docs/runtime-audit/t01c-next/r18/A01_SETTINGS_REVIEW.md` — `9c59946a7e7652ab941ec55c67fd5462eebcce7d` / `6edb16fcc7968072e98dfb25c0d83da8599c34d2`
- INTEGRATED `test/runtime_audit_r17_a03_w1_sec005_user_update_retry_test.dart` — `9c59946a7e7652ab941ec55c67fd5462eebcce7d` / `2fa1982a9cad36a447424a0c703c7fbef6a63eb5`
- INTEGRATED `docs/runtime-audit/t01c-next/r18/A02_HANDOVER.md` — `7f07f70141a434d97eef1bcf9ab9aaa0e2dad735` / `614098b492302b98fc67d3da03971206dfb4f254`
- INTEGRATED `docs/runtime-audit/t01c-next/r18/A02_W1_EVIDENCE.md` — `7f07f70141a434d97eef1bcf9ab9aaa0e2dad735` / `bbbfbc0f3c94d8888642c5a401918aa93ced5242`
- INTEGRATED `docs/runtime-audit/t01c-next/r18/A02_W2_REPORT.md` — `7f07f70141a434d97eef1bcf9ab9aaa0e2dad735` / `1a3d5f1e6230b97be6079e256aa11d254349eed0`
- INTEGRATED `docs/runtime-audit/t01c-next/r18/A02_W3_REPORT.md` — `7f07f70141a434d97eef1bcf9ab9aaa0e2dad735` / `ca75df47b7fb9d8d44d93c79aa0ddf16b183ef76`
- INTEGRATED `docs/runtime-audit/t01c-next/A03_R18_PROGRESS.md` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `554946d27ef37107e9cb0a278932d84593cd0908`
- INTEGRATED `docs/runtime-audit/t01c-next/R18_A03_HANDOVER.md` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `dc74b1f1b20f107fafa5c3b3a29e6217c2872804`
- INTEGRATED `docs/runtime-audit/t01c-next/R18_A03_SHA256SUMS.txt` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `6b5e28657a0dc73aa6553e6454f7340004dc66f9`
- INTEGRATED `docs/runtime-audit/t01c-next/R18_A03_W3_PROGRESS.md` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `e2a205807fcbdf52251cc568eabb250ed10eb991`
- INTEGRATED `docs/runtime-audit/t01c-next/r18/A03_SEC_SYS_PROGRESS.md` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `b380302cf752693a75479c15e770e9391bdefc30`
- HELD `lib/core/contracts/sync_domain_port.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `5ff5b6780befc96890dd13d751754a2ac97d751e`
- HELD `lib/core/storage/sqlite/business_sqlite_store.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `09f2f2a10ad32573f54f88e2cbd74bb0c5e62455`
- HELD `lib/core/storage/sqlite/business_sqlite_store_sql_helpers.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `a2680fcf648e8e2e03d8242d873a62b0c9e957d3`
- HELD `lib/data/app_store_domains_sync.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `cb47380d65fd7f423285771425fcd1c65df678a9`
- HELD `lib/data/app_store_identity_users.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `5d72e5ecb0aefdd466ea2c7a8c12233337ef830d`
- HELD `lib/data/app_store_persistence_sync_core_maintenance.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `16597c8dbb219f1d040378dc843a51c244bb4350`
- HELD `lib/features/settings/settings_page_sync.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `b047b53d09401cb7ef4a866c64dc61141351f2c8`
- INTEGRATED `lib/features/settings/settings_page_sync_monitoring.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `4717bde1eada95cda54da3ae9ae3c6a44f3bf12c`
- HELD `lib/features/settings/settings_page_sync_pairing_actions.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `af193ac93beec3c56752aee16ac081379b3dc3bf`
- INTEGRATED `lib/features/shared/sync_monitoring_section_split_01.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `f9e4d925949b8653e2a4041671d402f1d4b5ac64`
- HELD `test/runtime_audit_r17_a04_w2_sys018_host_transfer_retry_test.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `cb8fcbdf95234b3dbb88d968fb58f3882239c812`
- HELD `test/runtime_audit_r17_a04_w2_sys019_host_approval_retry_test.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `4926d8aaa9213982b9a5cacb4572622470951fcc`
- HELD `test/runtime_audit_r17_a04_w3_sys020_activation_failure_atomicity_test.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `23794d115c81f9f45b5447ae9c1bacd39ddbc939`
- HELD `test/runtime_audit_r17_a05_w3_aux004_failure_atomicity_test.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `e4ea3e55f152c27a23fcce0b4b63dad99e85ba4c`
- HELD `test/runtime_audit_r17_a05_w3_aux004_physical_reads_writes_test.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `da3a680444188b52a763d4aef9f67d715a011d80`
- HELD `test/runtime_audit_r17_a05_w3_aux004_restart_test.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `3401b1ccb5f55daf8f05fe377ca573cd520fbe1b`
- HELD `test/runtime_audit_r17_a05_w3_aux004_reversal_test.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `759eda8bbb3a646763d27292932e017abbb554d3`
- INTEGRATED `test/runtime_audit_r18_a03_w3_aux076_permissions_test.dart` — `e794c0acd8a18b9ca1f150d2b4980b8595b05fa2` / `7baf6f217a58d0d74748062566bf4e8451966acc`
- INTEGRATED `docs/runtime-audit/t01c-next/R18_A04_PROGRESS.md` — `5fb894a9384fb8def00dd7d78e2dedea6ae5229a` / `533e0d4ab24aea443e13ac4cd3b19e751428296b`
- INTEGRATED `test/runtime_audit_r17_a04_w2_sys014_pairing_permission_test.dart` — `5fb894a9384fb8def00dd7d78e2dedea6ae5229a` / `9fb1a1b2fe82c10421cbbeca7231ccad46b48158`
- INTEGRATED `docs/runtime-audit/t01c-next/R18_A05_PRD023_EVIDENCE.md` — `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` / `37dffec85b3e058b9a2b3693f6f610ab34fb5b5d`
- INTEGRATED `docs/runtime-audit/t01c-next/R18_A05_REPORT.md` — `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` / `ec3d94cbb2ead0de4a130901816753304f2494af`
- INTEGRATED `docs/runtime-audit/t01c-next/R18_A05_SAL014_EVIDENCE.md` — `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` / `84b1498527e0ffec4218afdf5b880762a7112990`
- INTEGRATED `docs/runtime-audit/t01c-next/R18_A05_SET001_EVIDENCE.md` — `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` / `23be272bac7449fd764e9f2a5ecdd13bc87ce862`
- HELD `lib/app_split_01.dart` — `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` / `f0c3437f68e0500b0e9c169ec1982cb40ba1efc0`
- INTEGRATED `lib/core/services/inventory_costing_method_policy.dart` — `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` / `e7f7ce36ebabd5f6467548aa140f2f60f9ff8648`
- INTEGRATED `lib/data/app_store.dart` — `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` / `097c0a4ded5d5f6b7c98eb1349511ba3054af74c`
- INTEGRATED `lib/data/app_store_pricing_costing_policy.dart` — `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` / `e7905a8022af97505ee6eb2a36d2380e176b82a5`
- INTEGRATED `test/runtime_audit_r17_a03_w3_set001_identity_atomicity_test.dart` — `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` / `d56aec2e77c584bf42be17d33c52a3909a599619`
- HELD `test/runtime_audit_r18_a05_aux010_after_login_backup_test.dart` — `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` / `168a3dd114616058a5cbb789d8864a60f6f6a224`
- HELD `test/runtime_audit_r18_a05_aux026_after_login_backup_test.dart` — `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` / `ac45a3d72d2f32157f5002fdd143c52ace948ed2`
- INTEGRATED `test/runtime_audit_r18_a05_inv003_invalid_boundary_test.dart` — `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` / `afef037ef9428a62e7e8aef2848a2f29b60f5f43`
- INTEGRATED `test/runtime_audit_r18_a05_sal004_clear_cart_restart_test.dart` — `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` / `5a50dcc209d655ca468f5292a10803065e05f705` (central disposal correction)
- INTEGRATED `test/runtime_audit_sync_outbox_durability_test.dart` — `3cd791ac102ccc205588aee1e37928ee7f6dc0f2` / `07e370c8e80a3dc6ad5b00ba690cf3c87d20a060`
- INTEGRATED `docs/runtime-audit/t01c-next/r17/A01_W3_ACC008_019_PROGRESS.md` — `def15476e1c70200c64a309ae8a8fe13797eee48` / `a99fa9bb2057c5c1d542cfce9bb699d22d3a0b97`
- INTEGRATED `docs/runtime-audit/t01c-next/r17/EXP_SAL_SEC_REVIEW.md` — `def15476e1c70200c64a309ae8a8fe13797eee48` / `a3dd1734f891cdd710573980d845607291690473`
- INTEGRATED `docs/runtime-audit/t01c-next/r18/A06_HANDOVER.md` — `def15476e1c70200c64a309ae8a8fe13797eee48` / `b8328f636c23b8509c2012e5e380bc34cbb5f199`
- INTEGRATED `docs/runtime-audit/t01c-next/r18/A06_PROGRESS.csv` — `def15476e1c70200c64a309ae8a8fe13797eee48` / `4dfcf20e4b11927f274810524add4932c9d9a922`
- INTEGRATED `docs/runtime-audit/t01c-next/r18/EXP_SAL_SEC_PROGRESS.csv` — `def15476e1c70200c64a309ae8a8fe13797eee48` / `d954c6b68076948cf495a32451512c136f4e8e4d`
- INTEGRATED `lib/core/services/invoice_pdf_service.dart` — `def15476e1c70200c64a309ae8a8fe13797eee48` / `cf1905859c90aa76fea2b0861f7082d089e9003b`
- INTEGRATED `lib/core/services/invoice_pdf_service_impl_01.dart` — `def15476e1c70200c64a309ae8a8fe13797eee48` / `7647aafb87186d40d191df3a832430e6ba29ca11`
- INTEGRATED `lib/data/app_store_startup_migrations.dart` — `def15476e1c70200c64a309ae8a8fe13797eee48` / `cc1d7756f3357bd8b902d0abc5221c4bc10dd08b`
- INTEGRATED `lib/features/sales/sales_page_invoice_workflows.dart` — `def15476e1c70200c64a309ae8a8fe13797eee48` / `d89cb612dc1d7e7467df6ba84b78c5e9ee82f1e5`
- INTEGRATED `test/runtime_audit_r11_invoice_share_test.dart` — `def15476e1c70200c64a309ae8a8fe13797eee48` / `e55fb165e7588a4f9430a792bb6e3896c8f881d9`
- HELD `test/runtime_audit_r17_a01_w3_acc011_sync_test.dart` — `def15476e1c70200c64a309ae8a8fe13797eee48` / `c9fc537538d084a36351c732db23e535b5a0afd4`
- INTEGRATED `test/runtime_audit_r17_a07_w2_11_invoice_share_calculation_test.dart` — `def15476e1c70200c64a309ae8a8fe13797eee48` / `97e0d44dfc5828ce100ce14844183e3e613bc191`

Next: resolve held groups and review the exact integrated evidence for acceptance. Existing central ledger remains authoritative. No main merge.


## Subsequent central acceptance — batch 27

Six eligible function-axis pairs were accepted after scoped static review; see [acceptance receipts](r18/R18_CENTRAL_ACCEPTANCE_BATCH27.csv) and [remaining routing](R18_OPEN_ROUTING_BATCH27.csv). Five security witnesses were corrected for fixture disposal, event table selection, row-value comparison and rollback preimages. No other cases accepted; held implementation groups, SAL-004 pending widget/fixture validation and other incomplete evidence remain open. All execution NOT_RUN.
