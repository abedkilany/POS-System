# عوائق إغلاق T01c

نقطة الانطلاق هي `b621e7efb353d42f00a1fa99c1ae7e238adb425b`. تبقى المطالبات أدناه ضمن المتطلبات الإلزامية ما دام الدليل المطلوب أو القرار المعتمد غائباً. أُبقيت قرارات المالك التاريخية كما هي.

| النطاق | أزواج | القرار أو الشاهد المطلوب |
| --- | ---: | --- |
| `ACC-015.sync` و`ACC-021.sync` و`ACC-022.sync` | 3 | قرار OD-021 يطلب مزامنة بيانات الحسابات داخل الشركة. يلزم مسار تسليم يدعم مراكز التكلفة والفروع. شاهد الاستبعاد من اللقطة يثبت حدود المسار الحالي. تعديل التطبيق خارج تفويض الجولة. |
| `ACC-020.invalid_boundary` | 1 | تحديد سلوك النطاق المعكوس، مع فصل تحقق واجهة الفترة الشهرية عن سلوك خدمة الإدخال المباشر. |
| `ACC-011.sync` | 1 | قرار OD-021 يطلب مزامنة الشيكات بين الأجهزة المصرح بها داخل الشركة. خريطة لقطة المزامنة الحالية لا تضم `cheques`، ولا يوجد شاهد ناجح للمستقبل. يتطلب الإغلاق تنفيذ دعم التطبيق أو قرار مالك صريح يغيّر النطاق؛ يبقى المفتاح `MISSING`. |
| `SET-001/002/003/004/005/006/007/008/020/022.retry_idempotency` | 10 | تحديد هوية إعادة الطلب والسلوك المتوقع لنسخة الحالة ووقت التعديل وسجل المزامنة. |
| `SEC-004.retry_idempotency` | 1 | لا توجد هوية طلب مستقرة لإعادة إنشاء المستخدم؛ تكرار المعرّف وكلمة المرور يدخل مسار تحديث ويغيّر التجزئة المملّحة وينشئ آثار مزامنة وتدقيق جديدة. يلزم حد إعادة معتمد أو هوية طلب ثابتة. |
| `INV-006.retry_idempotency` | 1 | تحديد الفرق بين إعادة نفس طلب الهدر وتسجيل هدر مستقل. |
| `MFG-001.retry_idempotency` و`MFG-005.retry_idempotency` | 2 | تحديد حد إعادة إرسال الوصفة أو أمر التصنيع أو اعتماد حارس لحظة الإرسال كما في الواجهة. |
| `INV-031.invalid_boundary` | 1 | تحديد مدخل قديم قابل للوصول عند إزالة صف مسودة التحويل أو توثيق قرار انطباق مصرح به. |
| `AUX-064.sync` | 1 | تحديد تمثيل المزامنة الذي يعكس إعادة التصنيف وكيف يلاحظه النظير. |
| `AUX-072.reversal` | 1 | تحديد آلية التعويض أو الاسترجاع بعد اعتماد الترحيل، مع فصلها عن الاسترجاع قبل اكتمال المعاملة. |

انظر [قرار مزامنة الحسابات](../OWNER_DECISIONS.md#od-021--sync-scope-for-accounting-datasets-outside-the-snapshot-map) و[أدلة العوائق المثبّتة](../t01c-evidence-repair/finding-dispositions.json) و[السجل السابق لكل مفتاح](../t01c-evidence-repair/gaps.csv).

## العوائق عند آخر نقطة مراجعة

تحفظ المصفوفة أدناه كل مفتاح محجوب. سبب القرار ومصادره عند كل مفتاح في [سجل الفجوات](gaps.csv).

| سبب السجل | الأزواج |
| --- | --- |
| `ACCOUNTING_MASTER_SYNC_IMPLEMENTATION` | `ACC-015.sync`, `ACC-021.sync`, `ACC-022.sync` |
| `ACCOUNTING_PERIOD_DATE_POLICY` | `ACC-020.invalid_boundary` |
| `IMPLEMENTATION_AGING_CUTOFF_OMITS_REVERSED_ORIGINAL` | `RPT-008.reversal`, `RPT-009.reversal` |
| `IMPLEMENTATION_BACKUP_SETTINGS_SPLIT_WRITES` | `SYS-027.failure_atomicity` |
| `IMPLEMENTATION_CACHES_AND_OUTBOX_BEFORE_WRITE` | `MFG-006.failure_atomicity` |
| `IMPLEMENTATION_LATE_AUDIT_OUTSIDE_TRANSACTION` | `ACC-001.failure_atomicity`, `ACC-002.failure_atomicity`, `ACC-003.failure_atomicity`, `ACC-004.failure_atomicity`, `ACC-011.failure_atomicity`, `ACC-015.failure_atomicity`, `ACC-020.failure_atomicity`, `ACC-021.failure_atomicity`, `ACC-022.failure_atomicity` |
| `IMPLEMENTATION_QUOTE_LINK_AFTER_SALE_COMMIT` | `QUO-002.failure_atomicity` |
| `SECURITY_USER_REPLAY_CONTRACT_UNRESOLVED` | `SEC-004.retry_idempotency` |
| `M03-MERGE-ENTRY` | `SYS-003.normal`, `SYS-003.permissions` |
| `M03-RESTORE-SELECTION` | `SYS-002.cross_module`, `SYS-002.retry_idempotency`, `SYS-002.reversal` |
| `M03-SYNC-ATOMICITY` | `AUX-059.failure_atomicity`, `AUX-065.failure_atomicity`, `AUX-066.failure_atomicity` |
| `M03-TRACE-PERSISTENCE` | `SYS-043.physical_reads_writes`, `SYS-043.failure_atomicity`, `SYS-043.restart` |
| `MANUFACTURING_REQUEST_IDENTITY` | `MFG-001.retry_idempotency`, `MFG-005.retry_idempotency` |
| `W11-WASTE-REPLAY` | `INV-006.retry_idempotency` |
| `W12-BACKFILL-COMPENSATION` | `AUX-072.reversal` |
| `W12-HIDDEN-INDEX` | `INV-031.invalid_boundary` |
| `W12-RECLASSIFICATION-SYNC` | `AUX-064.sync` |
| `W14-PROFILE-REPLAY-CONTRACT` | `SET-001.retry_idempotency`, `SET-002.retry_idempotency`, `SET-003.retry_idempotency`, `SET-004.retry_idempotency`, `SET-005.retry_idempotency`, `SET-006.retry_idempotency`, `SET-007.retry_idempotency`, `SET-008.retry_idempotency`, `SET-020.retry_idempotency`, `SET-022.retry_idempotency` |

تظل `ACC-011.failure_atomicity` جزئية: يكتب `createCheque` صف الشيك قبل استدعاء كاتب سجل التدقيق، من دون معاملة جامعة ظاهرة في المسار. اختبار الفشل الجديد يحقن رفض إدخال التدقيق ويحدد بقاء صف الشيك وغياب صف التدقيق كالسلوك المتوقع؛ الاختبار لم يُشغّل، لذلك يبقى هذا استنتاجاً ساكناً وفجوة مفتوحة. [مصدر الإنشاء](../../lib/core/services/accounting_service_cash_transfers.dart#L448-L490) · [اختبار العائق](../../test/runtime_audit_t01c_m01_w3_cheque_audit_failure_test.dart)

تظل `ACC-011.sync` مفقودة: يدرج OD-021 الشيكات صراحةً ضمن بيانات المحاسبة المطلوبة للمزامنة، بينما تخلو `phase8AccountingSnapshotTables` من جدول `cheques`. الشاهد الساكن يبيّن غياب العائلة من لقطة `cash_accounting_delta`؛ لا يوجد مسار نجاح لاعتماده ما دام تعديل التطبيق خارج التفويض. [قرار OD-021](../DECISIONS.md#od-021--sync-scope-for-accounting-datasets-outside-the-snapshot-map) · [خريطة اللقطة](../../lib/core/services/local_database_service.dart#L106-L126) · [شاهد الفجوة غير المشغّل](../../test/runtime_audit_t01c_m01_w3_cheque_sync_gap_test.dart)

يحفظ تحويل عرض السعر الفاتورة وحركة المخزون قبل كتابة رابط العرض وحدث التحويل. قد يترك إخفاق الكتابة الثانية فاتورة مرحّلة وعرضاً مسجلاً كمسودة. يتطلب إغلاق الفجوة قرينة على ذرّية الكتابتين أو مسار استرداد معتمداً يعيد ربط الفاتورة القائمة دون تكرار الترحيل. [مسار التحويل](https://github.com/abedkilany/POS-System/blob/f64672fe8bf7bcff7cdd76178a9664e7e3d025a4/lib/data/app_store_sales_returns.dart#L70-L115) · [معاملة ترحيل البيع](https://github.com/abedkilany/POS-System/blob/f64672fe8bf7bcff7cdd76178a9664e7e3d025a4/lib/core/services/sale_posting_service.dart#L45-L100)

يُحفظ تفعيل النسخ الاحتياطي المحلي ومساره ومدد الاحتفاظ عبر خمس كتابات منفصلة. قد يترك إخفاق إحدى الكتابات القيم السابقة في بعض المفاتيح والجديدة في بعضها الآخر. يلزم تعديل مسار الحفظ أو توثيق قرار معتمد بشأن هذا السلوك. [حفظ الإعدادات](https://github.com/abedkilany/POS-System/blob/718deba70fb89df1a913d8ba328654b92ade84c1/lib/core/services/local_auto_backup_service_io.dart#L92-L103) · [الحفظ الفعلي في SQLite](https://github.com/abedkilany/POS-System/blob/718deba70fb89df1a913d8ba328654b92ade84c1/lib/core/storage/sqlite/business_sqlite_store_purchase_reports.dart#L809-L836)


## Continuation 02 review notes

- `AUX-012.normal` remains open: the owning background route calls `runDueBackup`, whose automatic path is guarded by a hard-coded local 2 AM threshold. A direct `createBackupNow` call does not establish the parent route, and no injectable clock seam exists in the current authorized scope. `AUX-012.permissions` has a separate static witness for the client guard. No application seam was changed.
- The stale `CUS-003.sync` locator was a customer-create witness for a customer-delete requirement. A delete-path witness now independently reads the soft-deleted row and exact delete event payload; this repairs the witness conflict without changing execution status.
- No new owner decision was inferred. Existing owner and implementation blockers remain as listed above.

## عوائق متابعة المعماري 08

`SAL-017.permissions` تبقى `PARTIAL`: مراجعة M01 الحالية أكدت أن زر حذف سطر المسودة في `sales_page_cart_panel.dart` يستدعي `_removeCartItem(index)` دون شرط إذن، والتابع يعدّل حالة السلة محلياً. لا يوجد شاهد يثبت رفض الفاعل المقيّد عند الإجراء نفسه؛ يلزم إصلاح/قرار مالك قبل القبول الكامل. التطبيق لا يتغير في هذه الجولة. تبقى `SAL-017.invalid_boundary` جزئية: لم يظهر مدخل فهرس غير صالح يمكن للمستخدم الوصول إليه في المسار الحالي، ولا يكفي استدعاء الحالة الخاصة لإثبات حد سلوكي قابل للوصول. لا تتغير حالة أي من المفتاحين بهذه الملاحظة، وتستمر المراجعة على بقية المتطلبات.

Static trace for the same permissions gap also finds no guard on the cart decrement/remove alternatives: the minus control calls `_decreaseOrMarkCartItem(index)` (`lib/features/sales/sales_page_cart_panel.dart:46-54`), its second invocation at quantity one removes the line (`lib/features/sales/sales_page_shortcuts_cart.dart:138-161`), and the delete control calls `_removeCartItem(index)` (`sales_page_cart_panel.dart:93-100`; implementation `sales_page_shortcuts_cart.dart:163-174`). The page registers the hardware-key handler (`sales_page.dart:256`); in LTR, ArrowLeft reaches `_decreaseOrMarkSelectedCartItem()` (`sales_page_shortcuts_cart.dart:74-80`), which has no permission check before invoking the same removal path. Candidate witness `test/runtime_audit_t01c_m01_w1_sale_cart_remove_permission_gap_test.dart` exercises both owner-route affordances as a sales.view-only actor and remains `NOT_RUN`; it is an open technical blocker characterization, not acceptance evidence. Resolving the missing `sales.create`/cart-edit guard is outside this evidence-only branch.

`CSH-002.reversal` لا يزال مفتوحاً: `closeCashDrawer` يتحقق من جلسة `open` ثم يحدّثها إلى `closed` (`lib/core/services/accounting_service_cash_drawers.dart:200-212,264-288`)، ولا يوجد في هذا الملف مسار إعادة فتح/عكس. قد يسجل الإغلاق فرقاً محاسبياً أو تحويلاً إلى الخزنة قبل تحديث الجلسة ضمن المعاملة نفسها (`:228-259`)؛ ويلزم عكس الحركة المرتبطة مع حفظ رابط وتعليل وتاريخ قابلين للتتبع، ولا يوجد مسار جلسة يحقق ذلك. `CashReversalService.reverseReference` يعالج أنواع مراجع دفتر النقد/الإيصالات/المدفوعات، ولا يحدّث `cash_drawer_sessions` (`lib/core/services/cash_reversal_service.dart:29-165`). تسليم الوردية في واجهة المبيعات يغلق الجلسة ثم يفتح جلسة جديدة بمعرّف جديد (`lib/features/sales/sales_page_shift_dialogs.dart:245-267`)، وليس تعويضاً مرتبطاً بالجلسة الأصلية. لذلك لا يُستعار شاهد عكس حركة مالية أخرى لهذه الوظيفة. يلزم قرار مالك حول انطباق محور العكس أو مسار تعويضي معرّف؛ لا يتغير المحور إلى `N/A` في هذه الجولة. جميع الفحوص تبقى `NOT_RUN`.

`INV-032.restart` بقي جزئياً: تحرير كمية/وحدة سطر التحويل يحدث في مسودة محلية قبل إنشاء الطلب، ولا يوجد مسار حفظ أو استرجاع بعد إعادة التشغيل في الوظيفة. يلزم حسم المالك لما إذا كان استمرار هذه المسودة مطلوباً قبل اعتماد محور إعادة التشغيل؛ لا يُستنتج قرار انطباق من سلوك الذاكرة الحالي.

`PRD-016.failure_atomicity` تبقى `PARTIAL`: شاهد W1 السابق يحقن فشل SQLite عند حفظ تجاوز سعر المنتج، بينما تبقى قيمة التجاوز في مخبأ العملية وتغيب من الصف الدائم. يلزم تعديل مسار كتابة الكاش/قاعدة البيانات أو قرار مالك يحدد السلوك المعتمد؛ لا تُغلق ذرّية الفشل بشاهد تحقق النطاق وحده.

`PRD-015.retry_idempotency` تبقى `PARTIAL`: إعادة طلب زيادة السعر نفسها تولّد معرّف دفعة جديداً وتعيد تطبيق النسبة على السعر الحالي، فتتضاعف الزيادة. يلزم معرّف إعادة مستقر أو سياسة مالك معتمدة قبل اعتبار الإعادة آمنة؛ لم يُعتمد شاهد أحادي التنفيذ الحالي كإثبات لإعادة الطلب.

`INV-012.concurrency` تبقى جزئية: مسار إنشاء جلسة الجرد يفحص الجلسة النشطة قبل انتظار قراءة مخزون كل منتج، ولا يضيف الجلسة حتى نهاية الحلقة. قد يتجاوز طلبان متزامنان الفحص قبل تثبيت أي جلسة. لم يُعتمد ادعاء إغلاق أو استثناء؛ يلزم قفل/هوية طلب داخل التطبيق أو شاهد سلوكي صحيح بعد معالجة السباق.

`INV-012.failure_atomicity` تبقى `PARTIAL`: مصدر `createInventoryCountSession` يضيف الجلسة إلى `_inventoryCounts` ويسجلها dirty قبل انتظار حفظ SQLite. مرشح W1 يحقن رفض إدراج الصف ثم يقارن الذاكرة والصفوف الدائمة، لكن لم يُشغّل؛ لا يمكن ادعاء سلوك runtime. يلزم إصلاح ترتيب الحفظ/التراجع في التطبيق أو قرار مالك يحدد السلوك المقبول، ثم شاهد بعد الإصلاح. الحالة تبقى مفتوحة و`NOT_RUN`.

`SET-003.failure_atomicity` تبقى جزئية: تحديث الفرع يحدّث كاش StoreProfile وحالة المزامنة قبل اكتمال حفظ SQLite؛ يمكن لفشل الحفظ أن يترك الإسقاط في الذاكرة/المزامنة متقدماً على الصف الدائم. يلزم ذرّية كتابة معتمدة في التطبيق، وتبقى حالة السجل الجزئية كما هي.


## Continuation 11 review notes

`SET-006.failure_atomicity` remains `PARTIAL`: `updateStoreProfile` changes the in-memory profile and accounting money policy and records the sync change before awaiting `_saveDirty`. A persistence failure can leave those projections ahead of the durable profile. An application ordering fix and a post-fix witness are outside this audit scope. The W14 invalid-input test only normalizes a `FinancialCurrency.fromJson` value; it does not exercise the indexed Settings action. A W1 Settings dialog witness now proves rejection leaves both cache and the persisted profile unchanged before a valid currency save; `SET-006.invalid_boundary` was accepted in continuation 12.

`SET-020.failure_atomicity` remains `PARTIAL`: the Add Branch action delegates to `updateStoreProfile`, which mutates profile cache and sync state before the durable write. A persistence failure can leave branch cache/outbox ahead of SQLite. An application fix and post-fix witness are outside this scope.

`RPT-012.calculation` remains `PARTIAL`: source review found the transfer output directly projects persisted amounts without report-layer formula, aggregation, or period calculation. An owner-backed applicability decision is needed before closing that calculation axis.

`AUX-055.invalid_boundary` has no user input or threshold; a corrupted/missing database table can leave partially cleared in-memory collections during reload. `AUX-056` requires the release/Windows update route unavailable in this Linux debug test environment. `AUX-052.normal` lacks a deterministic provider transport seam and the current empty-model path has no guard. These M03 implementation/environment blockers are listed with source references in `m03/blockers.json`; open pairs remain unaccepted.


### W14 failure-witness conflict (continuation 12)

The W14 `SET-003/006/020.failure_atomicity` case is `NOT_RUN` and expects the cached StoreProfile to remain unchanged and the sync list to stay empty after an injected SQLite settings insert failure. The static owner path first assigns the cache and accounting policy, then `_recordSyncChange` appends the sync change, then awaits `_saveDirty`; the hot path clears dirty queue lists before awaiting writes and no visible rollback catch surrounds that sequence. Keep these rows `PARTIAL`; the unrun expectation is not sufficient to overturn the source ordering.

`SYS-044.permissions` remains `MISSING`: `_handleLanAccessResponse` accepts the remote wipe marker without checking its store/branch/device scope against the local client identity, then sends an ACK using local identity values. A scoped remote trigger or an owner decision is needed. `SYS-044.failure_atomicity` remains open because ACK failures are swallowed and reset proceeds, while a reset failure after ACK has no deterministic injection seam. See `m03/blockers.json`.

### Continuation 21 — PRD-016 failure atomicity

`PRD-016.failure_atomicity` remains `PARTIAL` and requires an application/owner resolution. The W1 witness injects an SQLite abort on a new product-price override, observes active LBP `180000` in the in-memory cache, and independently reads no matching durable override row. Source ordering assigns the cache before awaiting persistence. This is a concrete cache/SQLite divergence; no application fix was made in this audit round.

### Continuation 22 — W14 Settings profile write failure

`SET-003.failure_atomicity`, `SET-006.failure_atomicity`, and `SET-020.failure_atomicity` remain `PARTIAL` / `NOT_RUN`. The W14 witness injects an abort during the `store_profile_v5` settings insert, then expects the cached profile and sync list to remain unchanged. Static source order contradicts that expectation: `updateStoreProfile` assigns `_storeProfile`, records a sync change, and only then awaits `_saveDirty`; the dirty-write path copies and clears its in-memory queues before awaiting persistence. The unrun witness cannot prove rollback over this path. Resolving the divergence requires an application change or owner-approved behavior contract, both outside this audit scope. [Profile mutation and save ordering](../../lib/data/app_store_persistence_sync_core_maintenance.dart#L343-L357) · [Sync enqueue](../../lib/data/app_store_persistence_sync_core_outbox.dart#L92-L160) · [Dirty persistence](../../lib/data/app_store_persistence_sync_core_dirty_writes.dart#L438-L477) · [NOT_RUN witness](../../test/runtime_audit_w14_store_currency_test.dart#L855-L910)

`BAR-003.failure_atomicity` remains `MISSING`: the M02-W1 unexecuted candidate injects a failure on the second missing-barcode product and asserts the first product's barcode is present in memory and SQLite while the second is present only in memory. This candidate documents a likely partial-batch / memory-durability split; it is not passing evidence for failure atomicity. The app needs a transaction or compensation strategy (and a matching witness) before acceptance. Execution stays `NOT_RUN`.

`INV-001.failure_atomicity` و`INV-011.failure_atomicity` بقيتا `PARTIAL`: مرشحا M02-W1 يحقنان فشل SQLite عند إنشاء مخزن أو حفظ مراجعة تصحيح مخزون، ثم يقارنان الذاكرة والطابور بالصفوف الدائمة. كلاهما غير مشغّل ولا يدّعي نتيجة مرصودة. يلزم تحديد سلوك التراجع/التعويض للذاكرة والطابور، أو إصلاح التطبيق ثم إضافة شاهد يثبت الذرّية قبل القبول. التنفيذ `NOT_RUN`.

`SEC-003.failure_atomicity` و`SEC-013.failure_atomicity` ما زالتا `MISSING`: مرشحات M02-W1 تحقن فشل حفظ مفتاح جلسة الخروج أو هوية المالك، ثم تقارن حالة الذاكرة بالقيم الدائمة. لم تُشغّل الشواهد ولا تحسم النتيجة؛ يلزم عقد مالك لسلوك فشل تسجيل المالك/تسجيل الخروج، ومعالجة أي اختلاف بين الذاكرة وSQLite قبل قبول ذرّية هذه المسارات. التنفيذ `NOT_RUN`.

`INV-013.failure_atomicity` بقيت `PARTIAL`: مرشح M02-W1 يحقن فشل إدراج/تحديث سطر الجرد أثناء ترحيل كمية محسوبة وملاحظة، ثم يقارن الذاكرة بالصف الدائم. الشاهد غير مشغّل ولا يحسم حالة الالتزام أو التراجع؛ يلزم عقد مالك لمعالجة اختلاف جلسة الجرد والصف الدائم، أو إصلاح التطبيق وشاهد rollback قبل القبول. التنفيذ `NOT_RUN`.

`AUX-019.permissions` تتطلب قرار أمن/مالك: مراجعة M03-W3 وجدت أن `AssistantChatPage._openProviderSettings` يدفع صفحة مفاتيح المزوّد مباشرة من مسار المحادثة دون فحص صلاحية ظاهر، رغم أن مدخل Settings العام مقيّد. لم يُشغّل اختبار ولم يُستنتج سلوك runtime؛ يلزم تحديد صلاحية الوصول المطلوبة لكل مسار، ثم إصلاح التطبيق أو تقديم شاهد مناسب. تبقى الحالة مفتوحة و`NOT_RUN`.

`EXP-013.failure_atomicity` و`EXP-014.failure_atomicity` و`EXP-016.failure_atomicity` و`EXP-017.failure_atomicity` تبقى `MISSING`: `_saveCatalog` يحفظ مفاتيح category/type بالتتابع دون معاملة (`lib/features/expenses/expenses_page_split_03.dart:177-183`)، ومدير الأنواع يعدل القائمة المشتركة قبل الحفظ (`:475-482`). فشل كتابة المفتاح الثاني يمكن أن يترك المفتاحين الدائمين على مراجعتين مختلفتين أو يترك الحالة المعروضة متباينة عن القيمة الدائمة. المطلوب نتيجة فشل ذرية أو rollback/تعويض مدعوم بشاهد؛ توصيف split-write وحده لا يثبت القبول. تبقى محاور concurrency منفصلة مفتوحة أيضاً؛ لا تعديل تطبيق مسموح في هذه الجولة والتنفيذ `NOT_RUN`.

For `EXP-014.failure_atomicity`, `test/runtime_audit_t01c_m01_w1_expense_category_edit_failure_gap_test.dart` is a separate unrun edit-path characterization. It renames the existing Utilities category through the owner form, injects failure on the category settings write, compares durable category/type settings before and after, and checks whether the renamed value remains visible in the expense form. The shared catalog is mutated before `_saveCatalog` is awaited; this does not show atomic recovery and remains `MISSING` / `NOT_RUN` pending an owner-defined failure outcome or implementation fix.

`EXP-016.failure_atomicity` has a related but separate unrun type-create characterization in `test/runtime_audit_t01c_m01_w1_expense_catalog_atomicity_test.dart:128-194`. A rejected type-settings write leaves the durable type JSON unchanged while the new type remains visible in the form. This identifies the failure-state divergence but does not establish an atomic rollback contract; the key remains `MISSING` / `NOT_RUN`.

`EXP-017.failure_atomicity` has a separate unrun type-rename candidate in `test/runtime_audit_t01c_m01_w1_expense_type_edit_failure_gap_test.dart:16-130`. It injects a failed type-setting write, compares durable type JSON before/after, and checks whether the renamed type remains visible in the form. The candidate is negative divergence evidence only and leaves the key `MISSING` / `NOT_RUN`.

`PUR-012.concurrency` remains `PARTIAL` / `NOT_RUN`. The existing refund race candidate starts two different-key calls in `Future.wait`, then asserts aggregate refund 40, one cash row, and one balanced journal. It does not force a barrier or assert exactly one successful caller / sync-event cardinality. Static review of `payment_voucher_service_methods_03.dart:503-557` shows entitlement is queried before the transaction and is not rechecked in it. The indexed overlapping-boundary behavior is therefore unestablished without a deterministic overlap witness and implementation/owner resolution.

The W1 candidate `test/runtime_audit_t01c_m01_w1_expense_catalog_atomicity_test.dart` adds a focused failure witness for `EXP-013.failure_atomicity`: SQLite triggers reject the category setting write, the test independently reads both durable settings before/after, and the newly added category remains visible in the open expense form while absent from durable JSON. It demonstrates a candidate failure-state divergence, not a successful atomic outcome; the case remains `MISSING` and `NOT_RUN` pending a defined rollback/compensation contract or implementation fix.

`SEC-013.retry_idempotency` تبقى `MISSING`: شاهد M02-W1 يكرر مسار الاسترداد المحلي على استجابة خادم mock ثابتة، ولا يثبت منع التكرار على الخادم أو هوية إعادة طلب معتمدة. يلزم عقد idempotency من المالك/الخادم وشاهد عليه. `SET-021.concurrency` تبقى `MISSING` أيضاً؛ مرشح التبريد المشترك لا يثبت عدد وترتيب مخرجات الصوت/الاهتزاز. لم تُشغّل هذه الشواهد، والتنفيذ `NOT_RUN`.

`SYS-025.failure_atomicity` تبقى `PARTIAL`: مرشح M03-W2 يضع فشل كتابة خريطة رموز wipe-pending بعد كتابة مجموعة IDs، ويكشف احتمال بقاء نصف حالة. الشاهد غير مشغّل، وحالة split ليست سلوكاً مقبولاً للذرّية؛ يلزم معاملة واحدة أو تعويض/قرار مالك ثم شاهد يثبت الحالة النهائية المتفق عليها. التنفيذ `NOT_RUN`.

`SYS-019.retry_idempotency` تبقى `MISSING`: مرشح M03-W2 يعيد نية موافقة نقل المضيف ثم يفحص صفوف `pending_sync_changes`؛ توقعه الحالي أربع نوايا لطرف واحد، ما يوحي بتكرار طابور محتمل لا يثبت سلوك idempotent. الشاهد غير مشغّل ولا يُقبل كنجاح؛ يلزم مفتاح إعادة/تجميع طابور متفق عليه من التطبيق والمالك ثم شاهد يثبت صفاً منطقياً واحداً. التنفيذ `NOT_RUN`.

### SET-012.retry_idempotency (M02-W2)

This pair remains `MISSING` / `NOT_RUN`. The unexecuted candidate submits the same print-profile update twice, then compares the durable profile-row count and sync-event count. Static source review shows `updateStoreProfile` unconditionally calls `_recordSyncChange` for each invocation before `_saveDirty`; the candidate therefore expects two durable update events for one repeated profile value, while the profile key remains singular. This does not establish idempotent sync effects. Resolving it requires an idempotency rule or application change outside this test-only round; do not accept the candidate as a passing witness.

`SUP-006.calculation` remains `MISSING`: the supplier statement button calls `printAccountStatementForAccount` (`lib/features/accounts/account_ledger_widgets.dart:161-171`), which passes the account transactions and selected date bounds into the statement service (`lib/features/accounts/account_statement_actions.dart:26-50`). The PDF builder filters non-deleted transactions to that interval, sorts them, and derives the opening and running balances (`lib/core/services/account_statement_pdf_service.dart:20-52,144-178,216-222`); `_buildPdf` derives debit, credit, and closing totals (`:230-249`). The public builder returns only PDF bytes, with no semantic row or amount result to assert directly. Closure needs an independent output witness with fixture-derived expected amounts and checks for interval and sign; observing only the print call or internal state would not establish the calculation contract. No such witness is present on this branch; status stays open and execution is `NOT_RUN`.

The following W1 missing axes remain open on the current architect ledger. `AUX-029.failure_atomicity`: event and cursor are separate writes (`lib/data/app_store_persistence_sync_core_outbox.dart:224-232`), so cursor-write failure can leave the event committed and replay can duplicate the logical delta; closure needs atomic/idempotent recovery evidence. `AUX-068.failure_atomicity`: startup backfill assigns `_sales[index]` / `_purchases[index]` during its SQLite transaction (`lib/data/app_store_startup_migrations.dart:523-585`, especially `:548-550`), so a later abort can roll back SQLite while retaining earlier memory assignments; a rollback/compensation outcome is missing. `AUX-068.reversal`: the same internal backfill has no compensating/reversal API and no caller-provided input boundary (`:523-585`); an owner applicability contract or changed interface is required. `ACC-013.sync` and `ACC-018.sync`: the accounting snapshot registry omits `cheques` and `fixed_assets` (`lib/core/services/local_database_service.dart:106-126`), leaving no mapped payload for those datasets. `ACC-013.reversal`: the bounced-cheque path changes status/notes and audits but has no compensating ledger route (`lib/core/services/accounting_service_cash_transfers.dart:525-550`). `ACC-018.reversal`: depreciation records a posted `fixed_asset_depreciation` journal reference and the corresponding durable depreciation row in one transaction (`lib/core/services/accounting_service_fixed_assets.dart:389-443`). Its owner UI exposes only run-all/run-for-asset actions (`lib/features/accounting/accounting_page_advanced_assets.dart:4-60`); the journal list exposes drilldown and edit only for eligible manual journals (`lib/features/accounting/accounting_page_journal_entries.dart:435-460`). Although the generic `reverseEntryForReference` service exists, no owner route ties it to a depreciation row or restores its accumulated/book-value history. This is a route/applicability gap, not a behavioral reversal witness. These are source constraints, not passing behavior; all remain `MISSING` / `NOT_RUN` pending an implementation/owner resolution and appropriate behavioral evidence.

`ACC-013.failure_atomicity` remains `PARTIAL`: `bounceCheque` performs the cheque update and mutation notification before the separate audit insert (`lib/core/services/accounting_service_cash_transfers.dart:533-550`). The existing W1 candidate injects failure at the audit insert and expects the bounced cheque to remain in SQLite and the service listing while no audit row exists (`test/runtime_audit_t01c_m01_w1_cheque_bounce_atomicity_test.dart:32-65`). This is direct failure injection for the durable and service-visible split, but not evidence of atomicity. The application listener starts accounting sync capture asynchronously after the mutation notification (`lib/app_split_01.dart:52-55`), and the phase-8 snapshot table map omits `cheques` (`lib/core/services/local_database_service.dart:106-126`), so the candidate does not establish queue cardinality or a durable bounced-cheque payload. A queue assertion would need a controlled capture boundary; do not infer it from the listener call. Execution stays `NOT_RUN`; the failure witness cannot close the axis without the missing queue outcome and a post-resolution witness.

`SAL-017.restart` remains `PARTIAL`: each `SalesPageState` constructs its own in-memory `SaleCart` (`lib/features/sales/sales_page.dart:121-124`); `_removeCartItem` only removes from that cart and updates local selection state (`lib/features/sales/sales_page_shortcuts_cart.dart:163-173`). The explicit held-cart persistence path is separate (`sales_page_held_carts_scanner.dart`), and this removal callback does not write a held cart or another durable record. The existing restart candidate rebuilds a fresh `AppStore`/`SalesPage` and observes an empty cart; because there is no persisted cart identity at this action boundary, the empty fresh page cannot prove that the specific removed line's state survived a restart. Keep the row open pending an owner applicability contract or a changed durable contract; do not accept the empty-page assertion as exact restart evidence.

`SUP-001.retry_idempotency` remains open after source review: `addOrUpdateSupplier` mutates/indexes `_suppliers` and records a create/update sync change before awaiting `_saveDirty` (`lib/data/app_store_catalog_parties_expenses_catalog_parties.dart:87-125`). A failed first save can therefore leave the in-memory ID present; replay classifies that same ID as an update, and a repeated unchanged successful submission records another update event. The existing W1 candidate checks that event shape and one durable supplier row (`test/runtime_audit_t01c_m01_w1_supplier_create_retry_test.dart:14-75`), so it characterizes a side-effect mismatch rather than proving idempotency. There is no stable request key or deduplication path at this method boundary. Execution stays `NOT_RUN`; acceptance needs an owner replay contract or implementation support followed by an exact behavioral witness.
