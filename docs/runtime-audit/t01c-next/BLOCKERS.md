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

`CSH-002.reversal` لا يزال مفتوحاً: `closeCashDrawer` ينفذ انتقال الجلسة من `open` إلى `closed`، ولم يظهر مسار إعادة فتح أو عكس مستقل. لا يُستعار شاهد عكس حركة مالية أخرى لهذه الوظيفة. يلزم قرار مالك حول انطباق محور العكس أو مسار تعويضي معرّف؛ لا يتغير المحور إلى `N/A` في هذه الجولة.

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

`EXP-013.failure_atomicity` و`EXP-016.failure_atomicity` تبقيان `MISSING`: مراجعة مصدر M01-W1 تشير إلى أن قوائم الفئات/الأنواع في الذاكرة تتغير قبل حفظ سجل الإعدادات. هذا ترتيب مصدر ساكن فقط ولا يثبت نتيجة فشل وقت التشغيل؛ يلزم حفظ ذري أو rollback/تعويض مع شاهد مناسب. كما تبقى محاور concurrency منفصلة مفتوحة لغياب إثبات دعم إعادة الإنشاء المتزامن. لا تعديل تطبيق مسموح في هذه الجولة، والتنفيذ `NOT_RUN`.

`SEC-013.retry_idempotency` تبقى `MISSING`: شاهد M02-W1 يكرر مسار الاسترداد المحلي على استجابة خادم mock ثابتة، ولا يثبت منع التكرار على الخادم أو هوية إعادة طلب معتمدة. يلزم عقد idempotency من المالك/الخادم وشاهد عليه. `SET-021.concurrency` تبقى `MISSING` أيضاً؛ مرشح التبريد المشترك لا يثبت عدد وترتيب مخرجات الصوت/الاهتزاز. لم تُشغّل هذه الشواهد، والتنفيذ `NOT_RUN`.

`SYS-025.failure_atomicity` تبقى `PARTIAL`: مرشح M03-W2 يضع فشل كتابة خريطة رموز wipe-pending بعد كتابة مجموعة IDs، ويكشف احتمال بقاء نصف حالة. الشاهد غير مشغّل، وحالة split ليست سلوكاً مقبولاً للذرّية؛ يلزم معاملة واحدة أو تعويض/قرار مالك ثم شاهد يثبت الحالة النهائية المتفق عليها. التنفيذ `NOT_RUN`.

`SYS-019.retry_idempotency` تبقى `MISSING`: مرشح M03-W2 يعيد نية موافقة نقل المضيف ثم يفحص صفوف `pending_sync_changes`؛ توقعه الحالي أربع نوايا لطرف واحد، ما يوحي بتكرار طابور محتمل لا يثبت سلوك idempotent. الشاهد غير مشغّل ولا يُقبل كنجاح؛ يلزم مفتاح إعادة/تجميع طابور متفق عليه من التطبيق والمالك ثم شاهد يثبت صفاً منطقياً واحداً. التنفيذ `NOT_RUN`.

### SET-012.retry_idempotency (M02-W2)

This pair remains `MISSING` / `NOT_RUN`. The unexecuted candidate submits the same print-profile update twice, then compares the durable profile-row count and sync-event count. Static source review shows `updateStoreProfile` unconditionally calls `_recordSyncChange` for each invocation before `_saveDirty`; the candidate therefore expects two durable update events for one repeated profile value, while the profile key remains singular. This does not establish idempotent sync effects. Resolving it requires an idempotency rule or application change outside this test-only round; do not accept the candidate as a passing witness.

## M01 active test production — technical blockers

The following open axes have concrete source constraints. These are not blocked merely because a prior test is absent; they need an implementation change, an owner contract, or a new observable seam before a passing behavioral witness can establish the requested outcome. All candidate tests remain `NOT_RUN`.

- `AUX-068.failure_atomicity` remains open: `_backfillPostedDocumentSnapshotsIfNeeded` assigns `_sales[index]` / `_purchases[index]` while the SQLite transaction is still in progress, before the transaction can finish (`lib/data/app_store_startup_migrations.dart:523-585`, especially `:548-550`). An abort on a later row rolls back SQLite but leaves earlier in-memory snapshot assignments. A consistent failure outcome needs app-side rollback/compensation and a witness after that fix.
- `AUX-068.permissions` was statically accepted only for the authorized read-only `salesView` path in architect decision 212: the page loads and the exact backfill is observed in SQLite without `salesCreate`. A residual source concern remains for actors without `salesView`, because `SalesPage.initState` starts `ensureSalesLoaded()` at `lib/features/sales/sales_page.dart:246` before the `canViewSales` gate in `build()` at `:330-334`. The separate unrun denied-actor assertion is not certified by the accepted witness and could trigger loading before denial. No application change was made.
- `AUX-068.invalid_boundary` and `.reversal` remain open: the backfill entry point has no user-supplied value or threshold to drive an invalid input (`lib/data/app_store_startup_migrations.dart:523-585`); its guards only skip deleted rows or rows with an existing snapshot. It is an internal repair operation with no compensating/reversal API, so these axes need an owner applicability contract or a changed interface.
- `AUX-029.concurrency` remains open: the login startup route schedules recovery after a fixed delay (`lib/app_split_01.dart:133`); the outbox path uses an in-flight/pending flag and schedules a follow-up capture unawaited (`lib/data/app_store_persistence_sync_core_outbox.dart:184-239`). There is no exposed completion/barrier seam to deterministically assert the follow-up's final durable state. For `.failure_atomicity`, W1 added an unrun regression candidate that injects a cursor write failure after the event write at `lib/data/app_store_persistence_sync_core_outbox.dart:224-232`; because the event and cursor are separate writes, a retry may duplicate the logical delta. The test is not passing evidence; an atomic/idempotent recovery fix or approved owner contract is needed.
- `EXP-013.failure_atomicity`, `EXP-014.failure_atomicity`, `EXP-016.failure_atomicity`, and `EXP-017.failure_atomicity` remain open: `_saveCatalog` writes category and type preference keys sequentially with no transaction (`lib/features/expenses/expenses_page_split_03.dart:177-183`), after the manager has already changed in-memory lists (`:475-482`). W1's unrun `EXP-014.failure_atomicity` candidate rejects the type-map write after the category key has already persisted, leaving the two durable settings at different revisions. Its `EXP-017.failure_atomicity` candidate rejects the type-map write after the manager has mutated the shared type list, leaving the durable setting unchanged while the renamed type remains visible after reopening the manager. These are concrete split-write/cache divergence characterizations, not atomic success or rollback evidence. A transactional write-order/rollback fix or owner-approved outcome and a post-fix witness are needed before acceptance.
- `ACC-013.sync` remains open because the accounting snapshot registry omits `cheques` (`lib/core/services/local_database_service.dart:106-123`), so the bounced-cheque family has no mapped sync payload. `ACC-018.sync` remains open because the same registry has no `fixed_assets` projection; no table payload is available to witness (`lib/core/services/local_database_service.dart:106-126`).
- `ACC-013.reversal` remains open because the bounce path updates cheque status/notes and writes an audit record without a compensating ledger/reversal route (`lib/core/services/accounting_service_cash_transfers.dart:525-550`). `ACC-018.reversal` and `ACC-019.reversal` remain open because fixed-asset depreciation posts history but exposes no compensating/reversal route (`lib/core/services/accounting_service_fixed_assets.dart:260-304,389-443`).
- `ACC-017.sync` remains open because fixed-asset rows are stored in `fixed_assets` (`lib/core/services/accounting_service_fixed_assets.dart`) but the `phase8AccountingSnapshotTables` registry in `lib/core/services/local_database_service.dart:101-123` has no `fixed_assets` projection. `ACC-019.sync` remains open because depreciation rows are stored in `fixed_asset_depreciation` (`lib/core/services/accounting_service_fixed_assets.dart:421-441`) and the same registry has no schedule projection. Journal synchronization alone cannot prove delivery of either indexed fixed-asset dataset; a mapped payload or alternate end-to-end delivery witness is needed.
- `CSH-002.reversal` remains open because `closeCashDrawer` transitions the session to `closed` and no reopen or compensation operation is exposed (`lib/core/services/accounting_service_cash_drawers.dart:176-...`). The required reversal policy must be specified before a passing witness can be defined.
- `CUS-007.retry_idempotency` and `.concurrency` remain open: `AccountStatementPdfService.printAccountStatement` delegates each invocation to `PrintService.printPdf` without a stable request identity or serialization guard (`lib/core/services/account_statement_pdf_service.dart:55-84`). Repeating the action requests another external print job; no owner rule states that should be deduplicated.
- `CSH-011.calculation` remains open: `CashShiftReportPdfService.buildShiftPdf` returns opaque PDF bytes and computes cash-in/out inside the renderer (`lib/core/services/cash_shift_report_pdf_service.dart:58-63`). There is no structured result exposed to assert the exact displayed amounts; PDF-header/dispatch witnesses do not establish calculation accuracy.
- `CUS-008.retry_idempotency` and `DLV-004.retry_idempotency` remain open: both print actions dispatch external jobs without a durable request identity (`lib/features/customers/customers_page.dart:231-280`, `lib/features/sales/delivery_notes_page.dart:160-175`). New unrun replay candidates observe two dispatches after two completed requests; that documents current behavior but does not prove an approved idempotent contract. `DLV-004.concurrency` has no in-flight guard at `delivery_notes_page.dart:160-175`; the unrun overlapping-tap candidate observes multiple dispatches. Keep both open pending owner policy or an app change.
- `CSH-012.retry_idempotency` and `.concurrency` remain open: the receipt action in `lib/features/accounts/account_ledger_widgets.dart` has no in-flight latch and `CashReceiptPdfService.printReceipt` dispatches each call. W3's unrun repeat/overlap candidate observes duplicate print jobs while the cash-ledger row remains one; no owner-approved deduplication contract is present.
- `SUP-001.retry_idempotency` remains open: `addOrUpdateSupplier` changes `_suppliers` and records sync before `_saveDirty`, so a failed first insert may leave state that makes the replay emit an update. The candidate observes a changed event shape and does not prove one idempotent create (`lib/data/app_store_catalog_parties_expenses_catalog_parties.dart:73-145`).
- `SAL-017.permissions` remains open with a concrete application gap: cart item removal is always enabled by `onPressed: () => _removeCartItem(index)` without a sales management permission condition (`lib/features/sales/sales_page_cart_panel.dart:99`). M01 cannot make this a passing denied-action witness without changing application code.
- `QUO-004.permissions` remains open with a concrete application gap: quotation printing wires `_printQuotation` unconditionally at `lib/features/sales/quotations_page.dart:226`; no `salesPrint` gate is present on that action.
- `QUO-002.reversal` remains open because conversion marks/links the quotation to a sale but exposes no conversion reversal or unlink operation (`lib/data/app_store_sales_returns.dart:4-62` and the conversion path in `lib/features/sales/quotations_page.dart`). Reversing the sale does not restore the quotation state.
- `AUX-062.restart` was accepted in architect decision 217. Its witness closes and reopens the validated SQLite file before initializing a fresh `AppStore`, then checks the compacted sale snapshot and historical logo asset. Execution remains `NOT_RUN`.
- `RPT-019.invalid_boundary` remains open because its candidate only inspects DateRangePicker boundary properties and an in-range initial value; it never attempts an out-of-range selection or asserts the visible rejection. This is insufficient behavioral evidence for the invalid-boundary axis.

### Final architect scope recheck — 2026-12-25

The final audit reopened four `ACCEPTED_NOT_RUN` decisions because their unexecuted witnesses did not meet the indexed axis contract: `ACC-019.sync` (journal inclusion did not prove the `fixed_asset_depreciation` row was synchronized), `DLV-004.concurrency` and `CSH-012.concurrency` (multiple print dispatches were observed without an owner-approved concurrency contract), and `RPT-019.invalid_boundary` (the exact lower valid date was selected, but no out-of-range input or visible rejection was asserted). The witnesses and prior decisions remain in Git history; the current ledger leaves these keys open. All execution statuses remain `NOT_RUN`.

### M01 purchase-return cash refund blockers

`PUR-012.retry_idempotency` and `PUR-012.concurrency` remain `PARTIAL` / `NOT_RUN`. Static source review found that both the AppStore wrapper and `PaymentVoucherService.refundPurchaseReturnCash` check remaining refundable entitlement before loading an existing refund by idempotency key. After a full refund, a same-key replay returns zero before the existing row can be returned; the unrun candidate expects 40. The service also computes refundable entitlement before entering its SQLite transaction and does not recheck it inside the transaction, so two different-key concurrent requests are not statically shown to serialize entitlement consumption. The registered test assertions remain unrun and cannot override the inspected ordering. Resolving these pairs requires an in-transaction entitlement check and stable-key lookup order (or an owner-approved alternative), followed by witnesses for the agreed behavior.

`SUP-002.retry_idempotency` remains `PARTIAL` / `NOT_RUN`. The new same-ID replay candidate verifies one local supplier row and the final supplier fields, but `addOrUpdateSupplier` calls `_recordSyncChange` on every invocation (`lib/data/app_store_catalog_parties_expenses_catalog_parties.dart:73-145`). The candidate does not inspect event cardinality or downstream delivery, so it cannot certify the required replay side effects. Keep it open until a stable replay model and the resulting sync behavior are witnessed.

`SUP-006.calculation` remains `MISSING` / `NOT_RUN`. The supplier statement button calls `printAccountStatementForAccount` (`lib/features/accounts/account_ledger_widgets.dart:161-171`), which passes account transactions and selected date bounds into the statement service (`lib/features/accounts/account_statement_actions.dart:26-50`). The PDF builder filters non-deleted transactions to the interval, sorts them and derives opening/running balances (`lib/core/services/account_statement_pdf_service.dart:20-52,144-178,216-222`); its private PDF builder derives debit, credit and closing totals (`:230-249`). The public builder returns only PDF bytes, with no semantic result to assert. Closure needs fixture-derived amount, interval and sign checks against an independently observable output; a print dispatch or internal state alone does not prove the calculation.

`ACC-013.failure_atomicity` remains `PARTIAL` / `NOT_RUN`. `bounceCheque` updates the cheque and notifies mutation listeners before the separate audit insert (`lib/core/services/accounting_service_cash_transfers.dart:533-550`). The unrun W1 candidate injects failure at the audit insert and expects a bounced cheque to remain in SQLite and the in-memory listing with no audit row (`test/runtime_audit_t01c_m01_w1_cheque_bounce_atomicity_test.dart:32-65`). That characterizes a split write rather than proving an atomic accepted outcome. A transaction/compensation or owner-approved failure contract and a witness of the agreed final state are needed before closure.

`SAL-017.restart` remains `PARTIAL` / `NOT_RUN`: each `SalesPageState` constructs its own in-memory `SaleCart` (`lib/features/sales/sales_page.dart:121-124`); `_removeCartItem` mutates only that cart and its local selection (`lib/features/sales/sales_page_shortcuts_cart.dart:163-173`). The held-cart persistence path is separate, and this removal callback does not save a held cart or another durable record. Rebuilding a fresh `AppStore`/`SalesPage` and seeing an empty cart cannot prove restart persistence for the specific removed line because no persisted cart identity exists at this action boundary. Keep the row open pending an owner applicability contract or a changed durable contract.

`SUP-001.retry_idempotency` remains `PARTIAL` / `NOT_RUN`: `addOrUpdateSupplier` mutates/indexes `_suppliers` and records a create/update sync change before awaiting `_saveDirty` (`lib/data/app_store_catalog_parties_expenses_catalog_parties.dart:87-125`). A failed first save can leave the in-memory ID present, so replay can be classified as an update; an unchanged repeat also records another update event. The unrun candidate observes that event shape and one durable supplier row (`test/runtime_audit_t01c_m01_w1_supplier_create_retry_test.dart:14-75`), which characterizes duplicate side effects rather than proving idempotency. The method has no stable request key or deduplication path; closure needs an owner replay contract or implementation support and an exact witness.

`EXP-012.failure_atomicity` remains `MISSING` / `NOT_RUN`: `_saveCatalog` writes the category setting and type setting sequentially with separate awaited writes and no transaction (`lib/features/expenses/expenses_page_split_03.dart:177-183`). The unrun W3 candidate injects failure on the second key and observes the category JSON changed while the type JSON remains at its prior value (`test/runtime_audit_t01c_m01_w3_expense_catalog_failure_atomicity_test.dart:73-115`). This is a split-write characterization, not an accepted atomic outcome. A transactional save or agreed compensation behavior and a witness of the intended complete final state are needed.

`ACC-011.sync` remains `MISSING` / `NOT_RUN`: a negative W3 witness creates and persists an issued cheque, then observes no cheque collection in the in-memory or serialized `cash_accounting_delta` payload (`test/runtime_audit_t01c_m01_w3_cheque_sync_gap_test.dart`). The accounting snapshot collection maps in `lib/core/services/local_database_service.dart:106-146` include vouchers and journal data but omit `cheques`. This is an implementation gap, not a passing sync witness; closure needs an authorized cheque payload path or an owner-approved scope change and corresponding evidence.

`ACC-012.reversal` remains `MISSING` / `NOT_RUN`: the available transitions settle or bounce a pending cheque, but the unrun W3 candidate settles the cheque first and then attempts the bounce; the same cheque ID/amount remains `cleared` with unchanged notes and no linked compensating journal (`test/runtime_audit_t01c_m01_w3_cheque_settlement_reversal_gap_test.dart:21-55`). This is a negative gap witness, not safe reversal behavior. An owner-approved recovery contract or an implementation path for a settled cheque is needed before a positive reversal witness can close the pair.
