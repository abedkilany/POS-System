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


## M03 final open-item disposition — 2026-12-25

تظل 194 حالة M03 مفتوحة: 115 MISSING و73 PARTIAL و6 BLOCKED. لكل صف سبب ومرجع/مراجع كود محددة محفوظة في `gaps.csv` وحقول `reason`, `source_contracts`, و`architect_sources` في `requirements.csv`. لا يجوز تحويل غياب شاهد سابق إلى سبب توقف بحد ذاته؛ استئناف العمل يبدأ بشاهد سلوكي جديد حيث تسمح seams الحالية.

**عناصر BLOCKED الستة:** `SYS-003.permissions` (لا worker claim قابل للمراجعة؛ مسارات import/restore في `app_store_backup_recovery_import.dart` و`app_store_recovery_import.dart`)، ثلاثة محاور `SYS-043` الخاصة بالقراءة/الكتابة والفشل وإعادة التشغيل (مصدر split في `sync_monitoring_section_split_01.dart:685-690`)، `AUX-027.normal` (قراءة مباشرة لـ`DateTime.now()` وبوابة ثابتة 02:15 داخل `runDueBackup` بلا clock injection)، و`AUX-066.failure_atomicity` (مسار `direct_sync_protocol_service.dart:252-293` لا يقدم seam موثوقاً لإثبات الذرّية المطلوبة). إزالة العائق تتطلب تعديل تطبيق/حقن اعتماد أو قرار مالك؛ ذلك خارج نطاق هذه الجولة.

**أهم PARTIAL التي تتطلب استكمالاً أو تغيير عقد/تطبيق:** `SYS-031.failure_atomicity` (Drive disconnect يزيل enabled/access/refresh قبل فشل حفظ العدّ الشهري؛ `google_drive_backup_service_split_02.dart:88-104`)، `AUX-034.failure_atomicity` (503 يترك ملف تنزيل مؤقتاً صفري البايت؛ `app_update_service_io.dart:271-317`)، `SYS-022.retry_idempotency` (إعادة إنشاء pairing تنتج رمزين/claim مختلفين)، `SYS-018.retry_idempotency` (تكرار tap ينشئ حدثي `host_transfer/request` محليين)، `AUX-075` retry/concurrency/failure (الـservice يعيد POST ولا يرى حالة receiver؛ `direct_control_plane_service_methods_04.dart:626-671`)، `SYS-023.sync` (clear pending محلي بلا event/ACK)، `SYS-024.invalid_boundary` (معرّف suspend فارغ يمرر إلى control plane بلا تحقق محلي)، `AUX-076.permissions` (مسار Monitoring `syncView` يكتب registry محلياً بعد read ولا يثبت gate لـsyncManage)، و`SYS-005.failure_atomicity` (اختلاف ترتيب durable/live identity عند الإجهاض). توجد أيضاً حدود parser لـ`AUX-051`، وسياسة/بوابة مسارات Settings لـ`AUX-078`، وبقايا temp file عند إلغاء `AUX-033`; التفاصيل الدقيقة لكل محور ومراجع الشاهد محفوظة في CSV.

مرشحات W1/W3 الأخيرة التي لا تغير الرصيد محفوظة على فروع العمال: `AUX-076.cross_module` تكراري/مكمل لمحور مقبول، و`SYS-018.retry_idempotency` يثبت مشكلة تكرار ويبقي PARTIAL؛ لا تُحذف ولا تُعتمد تلقائياً. جميعها `NOT_RUN`.
## M03 continuation review notes

- `SYS-007.failure_atomicity` is now `PARTIAL`, not closed. The unrun Settings reset candidate and source ordering identify a possible split between the in-memory reset/rotated identity and durable product preimage after a `products_v4` abort. Resolving full atomicity requires an application transaction/compensation change or an owner-approved failure contract.
- `AUX-021.retry_idempotency` is now `PARTIAL`, not closed. Replaying the same subscriber update repeats account/store/subscription UPDATE statements and `updated_at` writes. No stable request identity or owner-approved timestamp/replay contract is established.
- `AUX-050.permissions` remains open. An unrun restricted-actor witness reaches export of a saved assistant report; the owner-approved authorization policy for that saved artifact path is not established.
- `AUX-076.sync` remains MISSING because the latest candidate duplicates accepted local registry adoption evidence and does not establish a distinct sync receiver contract. `AUX-045.concurrency` remains MISSING because its candidate duplicates the accepted New Chat retry case without an independent concurrent persistence operation.

All related evidence remains `NOT_RUN`; no application code was changed.
- `AUX-050.permissions` is now `PARTIAL` / open. The unrun widget candidate proves that a user with no permissions can export a saved assistant sales report through the actual Assistant UI and a nonempty workbook is written. The export callback has no explicit permission gate, but owner-approved access for previously saved assistant reports is unresolved; do not treat the result as a permission acceptance.
- `AUX-077.permissions` is now `PARTIAL` / open. The unrun Settings Sync witness shows a `settingsView` + `syncView` actor with no `syncManage` permission revealing a live persisted Direct pairing code. Owner-approved access policy for exposing the code is unresolved.


- `AUX-026.failure_atomicity`, `.concurrency`, `AUX-027.cross_module`, `.restart`, and `.retry_idempotency` remain PARTIAL where witnesses reach only early failure or downstream worker paths without the automatic due gate. `AUX-022.restart` is PARTIAL because the fresh page mount re-reads a mock server state but is not a process restart. `AUX-022.physical_reads_writes` is PARTIAL because SQLite readback proves the local auth cache is unchanged while receiver storage remains mocked. `AUX-082.failure_atomicity` is PARTIAL because a queue-write abort leaves the in-memory repair present and the durable queue absent.
- The W1 local backup restart and Direct rollback physical readback are now accepted; both independently inspect state after a fresh file-backed fixture. W2 continues on reassignments `AUX-022.restart` and `AUX-082.failure_atomicity`.


- W2 additionally owns `AUX-011.invalid_boundary` for a distinct blank-host automatic LAN sync boundary. This was transferred from M03-W3 after static review found no existing test of the request/no-request outcome.


- `AUX-022.restart` and `AUX-082.failure_atomicity` were reassigned to W2 and now have PARTIAL witnesses: a page remount is short of process restart; an injected queue-write abort exposes a memory/durable split. W2 also closed `AUX-011.invalid_boundary` with an accepted blank-host no-request/no-queue-mutation witness.


- `AUX-009.permissions` is accepted only for the missing-credential actor: the UI shows a sign-in error, no subscriber rows, and makes no HTTP request. It does not certify every authenticated role policy. `AUX-069.normal` and `.restart` now have successful pairing and failed rollback reopen witnesses, respectively; accepted execution remains `NOT_RUN`.


- `AUX-069.retry_idempotency` remains MISSING: the one-time pairing code is single-use and the client has no idempotency key. A retry after claim plus snapshot failure is not an established replay contract; a fresh code is a new intent.
- `AUX-032` normal/permissions/physical/restart candidates remain unclosed because the update downloader requires Windows, while this worker environment is non-Windows and has no injectable platform seam. The platform guard is documented; no app/build execution is allowed.


- `AUX-012.normal`/`.sync` remain MISSING because app-after-login waits 15 seconds and dispatches to child backup workers with fixed wall-clock thresholds; no clock seam exists, so child tests do not establish the parent wrapper route.
- `AUX-025.sync` is PARTIAL: the direct Host endpoint accepts a serialized Client push and returns an ACK, but the witness bypasses the automatic controller and live peer session. `SYS-005.reversal` is PARTIAL because an injected identity-write abort leaves memory and SQLite divergent, with no compensating state/history proof.


- W1’s previous lane is exhausted for directly testable MISSING keys. `AUX-024.concurrency` is reassigned from W3 to W1 for a new LAN auto-controller overlap case; it remains MISSING until a static witness is reviewed.


- `AUX-067.cross_module` is now accepted for the listener-recovery no-replay boundary: only ICE/realtime reconnect requests recur, and the in-memory and durable pending Host outbox remains unchanged.


- `AUX-002.retry_idempotency` is PARTIAL after a Windows-gated repeated-download witness confirmed stable local artifact path, bytes, and installer record. It sends two GETs and does not establish partial-transfer retry or request deduplication.


- `SYS-006.reversal` is PARTIAL after a failure injected at the applied-generation marker, following Host snapshot application. The witness observes imported state without marker/ACK or compensating rollback; reversal remains open.


- `AUX-011.permissions` remains MISSING: the automatic LAN and Direct controllers gate on role/setup/transport settings but do not inspect session permission capabilities. The source and requirements do not define whether background sync should be allowed or denied for a restricted user, so no owner policy can be inferred from a controller witness.
- `SYS-028.retry_idempotency` remains MISSING: manual `Backup now` creates timestamped encrypted exports without a stable operation ID or replay key. A same-second filename collision is not an established retry contract.


- `AUX-033.invalid_boundary` is PARTIAL after direct service cancellation leaves no installer record but retains partial temporary bytes. The witness bypasses the Settings cancel handler that clears downloaded state; that UI cleanup path remains open.


- `AUX-002.failure_atomicity` is PARTIAL: the prior installer bytes and record survive an HTTP 503 for a newer release, but the service opens the new target before receiving the response and the witness does not check the failed target’s cleanup.


- `AUX-067.sync` remains MISSING: a listener-only Direct restart without an authenticated peer emits no business sync event or ACK. The accepted reconnect witness already asserts signaling reconnect and unchanged queues, so repeating it would not establish the indexed sync contract.
- `AUX-075.cross_module` moved to W2 to inspect whether the monitoring repair request reaches a distinct durable remote receiver state beyond W1’s accepted local adoption witnesses.


- `AUX-075.cross_module` remains open: the repo has the `/api/sync/devices/repair-host-links` request builder but no matching server receiver/persistence route, and the actual Settings service defaults to a retired HTTP client. A mocked response would prove only request serialization/fabricated response, not remote state.
- W2 reports no remaining distinct safe MISSING witness in its current route set after the transfers; remaining keys require a receiver/seam, compensation, an external installer, or duplicate existing evidence.


- `AUX-005.retry_idempotency` is now accepted for local SQLite retry identity using an existing same-exchange-ID concurrent retry witness. The page-level provider transport remains outside the accepted scope.


- W2’s latest lane review found no distinct supported remaining declaration: unresolved updater cross-module/reversal cases overlap existing evidence or lack compensation, installer launch is external, and Direct receiver paths lack an observable server implementation. `AUX-075.cross_module` remains open for the absent receiver/persistence route.


- `AUX-070.cross_module` remains open: the accepted local Host relay witnesses observe only outbound host_publish; no remote receiving consumer or persisted receiver state exists in the repository. A loopback server response cannot establish that external state.


- Reopened `AUX-070.sync/normal/failure_atomicity/restart/physical_reads_writes`, `AUX-075.sync/restart`, and `AUX-077.sync`: the actual Settings paths instantiate `DirectControlPlaneService(store)` with `_RetiredDirectSyncHttpClient` as the default; its `send` throws and zone-level `http.runWithClient` cannot override this explicitly supplied instance. The asserted loopback server requests are therefore unreachable in those witnesses. These are static source findings only, and execution stays `NOT_RUN`. `AUX-070.invalid_boundary` remains accepted because the local-only guard returns before Direct HTTP.


## Session-close blocker summary

At the final M03 continuation checkpoint, 149 M03 pairs remain open (98 PARTIAL, 45 MISSING, 6 BLOCKED). No new assignment was made during closeout. Open routes cluster around absent/retired Direct HTTP receivers, undefined idempotency or compensation contracts, external installer effects, platform-gated updater behavior, and permissions without an owner-defined automatic-sync policy. W2 Round 33 and W3 Round 17 are preserved on their existing worker branches and cited in HANDOVER. Every remaining execution state is `NOT_RUN`.


## M03 continuation 82 — feasibility review

أعاد العمال الثلاثة مراجعة مفاتيح M03 المفتوحة بحسب `after_status`. لم يظهر مسار إغلاق صالح إضافي ضمن القيود.

- تبقى `AUX-012.normal/sync` مرتبطة بمشغل النسخ الاحتياطي بعد الدخول الذي يعتمد وقتاً ثابتاً ولا يوفّر seam للساعة؛ وتبقى `SYS-028.retry_idempotency` بلا هوية طلب ثابتة.
- تبقى مسارات Direct التي تتطلب مستهلكاً دائماً أو حدث مزامنة/ACK غير قابلة للإثبات؛ العميل الافتراضي المتقاعد لا يصل إلى الخادم المحلي الوهمي. عمليات التعويض والاسترجاع المحددة بلا هوية أو مسار تطبيق.
- تبقى تنزيلات Windows/المتصفح خارج حدود أثر التطبيق القابل للفحص، ولا يتوفر قارئ PDF لمحتوى تقرير AUX-051. حذف سجلات التشخيص لا يملك مسار استرجاع.
- كل التنفيذ `NOT_RUN`. الرؤوس والتفاصيل في [continuation-82.md](t01c-next/m03/continuation-82.md).
