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

### M02 resumption review — 2026-12-25

`SEC-006.retry_idempotency` and `SEC-009.retry_idempotency` remain open. M02-W2's static candidates delete a user or role once, then repeat the same ID. The second call raises `StateError` after the first call removed the row; the candidate also expects exactly one durable delete event. This can establish that no duplicate event is added, but the owner contract has not said whether an error on retry is an acceptable idempotent outcome. Do not accept these pairs until that replay contract is resolved. The cases remain `NOT_RUN`.

`SEC-003.failure_atomicity` remains open. M02-W1 strengthened the failure candidate to compare cached session state with `active_user_v1` and `remember_login_v1` rows. Its expected result is a split between logged-out memory and retained durable identity after an injected write failure, not successful atomicity. Source ordering supports the risk analysis, but the unrun test does not establish a runtime result or satisfy failure atomicity. A behavior fix or owner-approved failure contract and follow-up witness are needed; no application change was authorized.


## M02 blocker snapshot — session handover

Current M02 blocked rows (18): `SET-001/002/003/004/005/006/007/008/020/022.retry_idempotency` (no approved profile replay identity/effect contract); `SEC-004.retry_idempotency` (no stable user-creation replay identity; repeated creation recalculates salted credentials and emits new sync/audit effects); `INV-006.retry_idempotency` (time-derived waste operation identity cannot distinguish retry from a second action); `INV-031.invalid_boundary` (indexed removal boundary is not publicly reachable); `MFG-001.retry_idempotency` and `MFG-005.retry_idempotency` (manufacturing request/dispatch identity unresolved); `MFG-006.failure_atomicity` (live projection/outbox mutate before durable write at `lib/data/app_store_manufacturing_order_lifecycle.dart:61-86`); `AUX-064.sync` (no normative reclassification sync representation); `AUX-072.reversal` (no post-commit backfill compensation contract).

The M02 continuation has five independently reviewed acceptances, including `SET-001.concurrency`, the three `SET-014` axes, and `INV-018.invalid_boundary`; the remaining M02 `PARTIAL`/`MISSING` inventory is now 193/49 (18 remain blocked). Per-key status/reason/basis and available technical references are listed in `M02-remaining.csv`. All evidence remains `NOT_RUN`.

`SEC-014` still has nine MISSING axes with no deterministic transport seam. `LoginGatePage._checkSuspensionStatus` directly awaits `UnifiedSyncFactory.activeEngine(widget.store).syncNow()` (`lib/features/security/login_gate_page_methods_01.dart:67-90`); the factory selects a LAN service or direct adapter from persisted identity and exposes no injectable engine/transport (`lib/core/sync_unified/unified_auto_sync_controller.dart:121-132`). Without application changes or a live transport, the test cannot deterministically produce resume, still-suspended, and failure results. The M02-W2 continuation note records this constraint; keep each axis open until a seam or authorized contract makes the route testable.


## M02 continuation update — 2026-12-25 16:50 UTC

The current open inventory is 166 PARTIAL, 49 MISSING, and 18 BLOCKED. New candidate outcomes remain open unless an independent decision is recorded. W1 SET-003/SET-006 failure witnesses exercise a shared runtime writer and show the injected write-failure split; they do not drive the Settings dialog, so those exact public-route pairs remain partial. BAR-004/005 permission witnesses establish the view-only editor gate but lack an authorized barcode-generation/clipboard witness. W2 MFG-012 physical reads persisted order state and builds PDF bytes, but the static platform print route has no app-level injectable transport or completion receipt (`lib/features/inventory/manufacturing_page_methods_01.dart:352-430`, `lib/core/services/manufacturing_pdf_service.dart:295-320`, `lib/core/services/print_service.dart:70-115`). W2 INV-025 candidate builds an empty report through the PDF service and does not drive the indexed print action, so its remaining axes stay open. W3 PRD-021 physical deletion is accepted only for persisted deletion state and neighboring-row preservation; cross-module and failure axes remain open. MFG-008 reversal is accepted for linked compensating movements and journal reversal; other axes remain open. All are `NOT_RUN`.


`INV-031.invalid_boundary` update: the stale captured-index callback is reproducible through a widget callback invoked twice before rebuild (`lib/features/inventory/warehouse_transfer_page.dart:620-624`). It can remove a second cart row or throw `RangeError`; expected duplicate-activation behavior still needs owner approval, so it remains BLOCKED. See `m02/cross-lane/INV-031-invalid-boundary-review.json`. `PRD-012.failure_atomicity` remains PARTIAL because the new injected-write candidate observes a cache/durable split rather than successful atomicity. `INV-027.concurrency` remains PARTIAL because both mocked local CSV files do not establish native file-picker concurrency.


`MFG-006.failure_atomicity` update: the W13 failure witness deterministically observes the live order projection and in-memory outbox ahead of unchanged SQLite order/event state (`lib/data/app_store_manufacturing_order_lifecycle.dart:61-86`, test `test/runtime_audit_w13_manufacturing_test.dart:887`). It shows a split-state defect rather than successful atomicity; implementation recovery support or a recovery contract is still needed. See `m02/cross-lane/MFG-006-failure-atomicity-review.json`.


`INV-016.failure_atomicity` is now accepted for the tested final audit-insert failure boundary in decision 197; broader count-reversal failure points remain open where separately indexed.


`MFG-012.normal` and `.physical_reads_writes` remain partial: existing widgets cover empty selection/cancel and direct PDF byte construction, but the selected-order action dispatches to static print calls without an injectable platform transport or observable completion receipt (`lib/features/inventory/manufacturing_page_methods_01.dart:352-430`, `lib/core/services/manufacturing_pdf_service.dart:295-320`, `lib/core/services/print_service.dart:70-115`). See `m02/cross-lane/MFG-012-normal-output-review.json` and `MFG-012-physical-output-review.json`.


`PRD-025.sync` remains PARTIAL: the CSV route writes local drafts/outbox events, but there is no available witness for remote receiver application or ACK; the worker also reported the candidate test locator is missing in this checkout. Keep the local queue behavior distinct from delivery semantics.


`BAR-003.failure_atomicity` remains MISSING: the UI loop performs separate writes, and each write changes cache/outbox before waiting for durable storage; an unrun second-row trigger candidate shows the relevant boundary but does not establish recovery (`m02/w1/BAR-003-failure-atomicity-review.json`).


`BAR-003.concurrency` remains MISSING: `_generating` is set after the confirmation await, allowing concurrent callbacks through; the unrun candidate checks unique cached/durable barcodes but not sync delivery (`m02/w1/BAR-003-concurrency-review.json`).


`SEC-013.failure_atomicity` remains MISSING: local identity recovery updates memory before SQLite persistence after a remote registration call; the unrun candidate cannot observe or compensate the control-plane registration result. Preserve this as a two-boundary failure gap (`m02/w1/SEC-013-failure-atomicity-review.json`). `PRD-002.normal` remains PARTIAL because product create uses the catalog owner directly and no public ProductsPage edit route is covered (`m02/w2/continuation-26.md`).


`BAR-005.permissions` remains PARTIAL: a view-only actor cannot enter the barcode editor, but no authorized clipboard write/copy result is observed (`m02/w1/BAR-005-permissions-review.json`). `SET-012.physical_reads_writes` remains PARTIAL because the current Settings test reloads the printer choice but does not read the durable local key/value row independently (`m02/w2/continuation-30.md`). `SET-016.cross_module`, `SET-002.cross_module`, and `PRD-021.cross_module` map service/API wiring and durable state but do not drive the indexed widget callback.


`INV-020.failure_atomicity` was accepted in decision 206 only for the late `warehouse_transfer_orders` update failure boundary inside transfer editing. The witness checks durable order/items, both warehouse quantities, active movement rows and posted-edit sync events remain unchanged; it does not certify other failure points. Execution remains `NOT_RUN`. `INV-005.cross_module` and `AUX-064.invalid_boundary` have new unexecuted candidates and are pending independent review.


`AUX-064.invalid_boundary` is accepted by decision 207 for the GL/physical-valuation mismatch guard and durable `blocked:*` marker only. `AUX-064.sync` remains BLOCKED because the normative sync representation is unspecified. No runtime execution occurred.


`INV-008.reversal` was accepted by decision 209 for the inventory-movement reversal scope: one linked reversal and stock restoration, original movement/history preservation, one sync event, duplicate guard and reopened state. No journal-line direction claim is made; execution remains `NOT_RUN`.


`INV-030.reversal` was accepted by decision 210 for local transfer-draft line inverse/edit-back only. The witness does not post a transfer or assert accounting reversal. Execution remains `NOT_RUN`.


`AUX-063.reversal` remains MISSING: failed startup transactions may be retried, but no source-level post-commit compensation/reversal path or approved contract exists for a completed cutover. Required evidence is a durable committed-cutover state and a supported compensation/recovery outcome; no application change is authorized in this round.


`BAR-003.failure_atomicity` remains MISSING: the candidate injects a second product write failure and observes a cached/durable split, but no batch transaction or approved compensation is present. Evidence remains NOT_RUN and does not establish successful atomicity.

## M02 session handoff — 2026-12-26 08:29 UTC

The session ended at 511 accepted / 644 M02 requirements. The remaining 133 are 87 PARTIAL, 28 MISSING, and 18 BLOCKED; they remain `NOT_RUN`. The session closeout does not declare T01c closed.

Current blockers and evidence gaps are grouped in `M02-remaining.csv`; representative reason-code counts are:

- 18 PARTIAL rows lack independent axis certification (`AXIS_NOT_INDEPENDENTLY_CERTIFIED`), 19 still have historical planning only (`HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF`), and 18 are W14 reconsidered axes. These require new exact operation witnesses, not further restatement of source plans.
- 8 PARTIAL rows show injected failure splits, including settings/profile, role deletion, support reset, registration, and barcode batch paths. They do not establish rollback, compensation, or an approved recovery contract.
- 28 MISSING rows include 16 with no worker claim, plus replay, transport, remote credential outcome, or recovery cases without the necessary observable seam or approved contract.
- 18 BLOCKED rows include 10 profile replay contracts, two manufacturing request-identity cases, and unresolved security replay, waste replay, hidden-index, cache/outbox ordering, reclassification sync, backfill compensation, and other owner-policy boundaries.
- `AUX-063.normal` remains PARTIAL because the production startup caller is guarded out of the supported SQLite test fixture; the service-level witness does not prove the native startup route. No app change was authorized to create a test seam.

All three approved worker refs and the architect ref are recorded in `branch-inventory.csv` and were checked against GitHub at handoff. Workers were stopped. Requested model/effort remains `gpt-6-luna` / `high`; no independent runtime receipts verify actual settings. No application code, tests, analyzer, build, app, or Actions ran.
## M02 final open inventory — 2026-12-25

The final M02 tracker contains 196 open pairs: 148 PARTIAL, 30 MISSING, and 18 BLOCKED. `M02-remaining.csv` is the row-level source of truth; each item retains its technical source references and reason. The unaccepted continuation findings include:

- Transport and cross-module outcomes: `SEC-014.cross_module` lacks a deterministic receiver/response fixture and observable durable ACK/state; `SEC-014.sync` lacks exact decoded response and applied state evidence.
- Concurrency: `PRD-024.concurrency` does not establish overlapping submissions with a shared preimage and receiver result; `SEC-012.concurrency` proves only mocked POST overlap, not credential/server/cache outcomes.
- Replay: repeated profile writes in `SET-012/014/015.retry_idempotency` show repeated durable update effects and no replay identity or approved contract.
- Failure recovery: reviewed role, settings, registration and profile writes show bounded failure splits in several `SEC-*` and `SET-*` rows but do not prove rollback, compensation, or an approved recovery outcome.
- MISSING/BLOCKED rows that require application seams or policy decisions are preserved as such in the CSV; no app code was changed to manufacture a seam. Continue by the specific technical references in each row.

All items remain `NOT_RUN`. This list records unresolved technical boundaries; it is not a substitute for the row-level evidence and does not close T01c.

## M02 continuation 14 — 2026-12-26

`INV-025.permissions` is closed for the warehouse inventory print action only. `SET-012.failure_atomicity` is PARTIAL, not closed: the existing witness proves a cache/durable-profile/outbox split on injected settings failure. `PRD-016.failure_atomicity` and `SEC-010.failure_atomicity` remain PARTIAL because their new witnesses demonstrate split/recovery behavior without atomic first-write rollback. `INV-014.failure_atomicity` remains PARTIAL because dirty recovery queue state and rollback are unproven. `SET-005.invalid_boundary` remains PARTIAL because the UI witness covers only the upper decimal-count range. The unresolved M02 queue is 132 requirements: 87 PARTIAL, 27 MISSING, 18 BLOCKED. All evidence remains `NOT_RUN`.


Worker evidence for this continuation was published on the existing refs with expected-parent protection: W1 `2830430d3335e3f58d58fb86aab5b454bf04089b`, W2 `ad1f3ebc47f116b9601b510673e5d88bbcb03b3b`, W3 `5e5c408754a8cfc529d83558a8b7c8349ecc8425`. No worker branch was created or force-updated.

## M02 continuation 15

The additional `INV-013.failure_atomicity` retry witness still observes a split on the first write; `PRD-007.retry_idempotency` observes two outbox events for replay; `INV-017.failure_atomicity` observes cancelled cache state with an open durable row after failure. These are partial findings only. No new policy or application repair was introduced.

## M02 continuation 16

`BAR-002.retry_idempotency` has a bounded retry witness but remains PARTIAL: two layout callbacks are observed after a `false` result, while the platform's physical side effect and idempotent delivery receipt remain unknown.
