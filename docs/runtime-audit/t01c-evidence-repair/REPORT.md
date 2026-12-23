# T01c — تقرير إصلاح أدلة التسليم

ارتفع الاعتماد الساكن الموثق من **1,270/3,428 (37.0478%)** إلى **1,323/3,428 (38.5939%)**. أضاف الإصلاح **53** زوجاً معتمداً، وبقي **2,105** زوجاً مفتوحاً. تبقى مرحلة T01c مفتوحة، وجميع الشواهد `NOT_RUN`.

فرع `audit/t01c/evidence-repair` ينطلق من [مراجعة المعماري](https://github.com/abedkilany/POS-System/commit/9adeb3c9066a58238a3ffd99f922bf100dad2917). تثبت روابط الملفات المؤلفة عند [Commit إصلاح المصدر](https://github.com/abedkilany/POS-System/commit/dc015c3112b3f4bc8c9a7420fe483de9cec566f9). السجل النشط يجمع **585** زوجاً معتمداً في المصدر المستوعب و**738** زوجاً معتمداً بشواهد سابقة على SHAs مثبّتة. الفجوات التاريخية المخططة غير المعتمدة دلالياً وعددها **828** داخلة في المتبقي.

## الإصلاحات المنفذة

- **W02** صُححت الاستعلامات الثلاثة إلى حقل `type` وفق DDL. استعيدت أدلة إعادة الفتح للتسليم المشترك ولرد النقد. أُعيد ربط رد الشراء العادي بحالة تستدعي خدمته مباشرة بعد إلغاء الشراء، وأُضيف شاهد حفظ مسودة مرة واحدة في Workstation. بقي `PUR-001.retry_idempotency` جزئياً لأن مسار حوار المشتريات منفصل، والالتزام يطلب كليهما. [إعادة فتح الشراء](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w02_purchase_gap_cases_test.dart#L1186) · [رد الشراء العادي](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w02_purchase_gap_cases_test.dart#L902) · [حفظ Workstation](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w02_purchase_gap_cases_test.dart#L193)
- **W03** أزيل اختبار انتقال مراكز التكلفة والفروع الذي يناقض لقطة المصدر. حُفظ فحص غياب مجموعتي البيانات، وأُعيدت صياغة حالة الفترة لتثبّت UTC لنطاق مرتب. قرار المالك OD-021 يطلب المزامنة للشركة نفسها، وبالتالي يبقى غياب التمثيل البرمجي عائق تنفيذ للمفاتيح الثلاثة. سلوك إدخال نطاق معكوس ينتظر سياسة واضحة. [لقطة البيانات المحلية](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w03_accounting_sync_test.dart) · [OD-021](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/docs/runtime-audit/OWNER_DECISIONS.md#L196)
- **W04** أُعيد توجيه دليلي حساب فتح الدرج وكتابته إلى تحويل التمويل نفسه، مع مبلغ 75، وحسابين منفصلين، وطرفي السجل النقدي، والأرصدة الناتجة. [شاهد التمويل والقيود](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w04_cash_cheque_behavior_test.dart#L528)
- **W07** حُذفت 22 عبارة تسجيل زائدة، وسُحبت 23 مطالبة بالصلاحيات لا تثبت الإجراء المسمّى. أبقيت فحوص البوابة العامة، ومنها حالة واحدة لواجهة لوحة التحكم، كأدلة نطاقها دخول الصفحة. بقيت الصلاحيات المسحوبة في قائمة العمل. [اختبارات واجهات التقارير والأصول](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w07_assets_reports_test.dart)
- **W12** تمت مصالحة فرق الطباعة مع المدير. الفرق سطر فارغ في نهاية الملف. أضيف شاهد `INV-018.sync` لحدث إنشاء التحويل المعلق بمستودعيه ومنتجه وكمية أربع وحدات. [حدث إنشاء التحويل](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w12_counts_transfers_test.dart#L468)
- **W13** حُدثت محددات ثماني مطالبات لتطابق تعريفاتها. صححت حدود `main` في ملفين كي تدخل سبعة تعريفات في التسجيل. طابقت أحداث `complete` و`reverse` و`edit_completed` مسارات المصدر. أُضيفت مطابقة عكس القيود وتعافي SQLite، وسُحبت فرضيتا تكرار الإنشاء دون هوية طلب. [إعادة فتح إكمال التصنيع](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w13_manufacturing_test.dart#L1564) · [عكس الحركة والقيد](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w13_manufacturing_test.dart#L1066)
- **W14** أُصلح العنصر غير الثابت داخل `const` ووُحّد محددا حالة سجل إعدادات العملة. أُعيد تقييم الـ65 مطالبة المتأثرة، فاعتمدت 24 وبقيت 41 جزئية. بقيت عشرة أزواج إضافية معطلة بقرار حدود إعادة الطلب. [حمولة إعدادات العملة](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w14_store_currency_test.dart#L143) · [إعادة فتح إعدادات المتجر](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w14_store_currency_test.dart#L913)
- **W16** استُوعب رأس العامل `31ba4d3f2523ae3062970b9360e2209c54160859` مع سجل تسليم محدث. حُوّل اختبار تغيير كلمة المالك إلى عميل HTTP محاكى للحفاظ على نطاقه المحلي، وأعيد تقييم الإذن والانتقال من واجهة الحساب إلى الطلب وتحديث بيانات الاعتماد المحلية. [شاهد واجهة الحساب](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w16_security_accounts_test.dart#L851)
- **W18** حُفظت زيادة العامل في اختبار حذف الصف، وفيها إعادة القراءة من استعلام العملاء ومن جدول SQLite. استُبدل شاهد صلاحية كتابة SQL بفحص مستخدم له صلاحية عرض فقط، مع تأكيد بقاء صف معزول دون تغيير. بقي فحص رفض DDL داعماً لسياسة صيغة الأوامر. [حالة الصف بعد إعادة الفتح](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w18_typed_row_delete_recovery_behavior_test.dart#L14) · [شاهد صلاحية الكتابة](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w18_sql_editor_permissions_reversal_behavior_test.dart#L61)
- **W21** أُضيف إلغاء فعلي لمسار PDF وأُعيدت حالة منتقي الملفات بعد تركيبات الاختبار. بقي فحص محتوى التقرير في PDF ضمن الفجوات الدلالية. [إلغاء تصدير PDF](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w21_assistant_exports_behavior_test.dart#L135)
- **W24** فُصل معرّف رفض استعادة النسخة الاحتياطية عن معرّف التصدير. يحتوي اختبار ACK الآن سجلاً لاحقاً غير مؤكد يبقى معلقاً، ويطابق اختبار الضغط معرّفات السجلات المحتفظ بها بعد إعادة الفتح. [شاهد إذن الاستعادة](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w24_recovery_queue_behavior_test.dart#L206) · [عزل تأكيد النظير](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w24_recovery_queue_behavior_test.dart#L614) · [حد احتفاظ سجل المزامنة](https://github.com/abedkilany/POS-System/blob/dc015c3112b3f4bc8c9a7420fe483de9cec566f9/test/runtime_audit_w24_recovery_queue_behavior_test.dart#L706)
- **الفهرسة** أُضيفت روابط الوظائف العكسية الستة إلى الفهرس وأُعيد عد الملخص التاريخي من صفوف المصفوفة نفسها. بقي سجل التخطيط القديم قابلاً للتدقيق. [فهرس الوظائف](../registry.json) · [المصفوفة التاريخية](../LEGACY_CASE_REVIEW.json) · [قرارات إعادة التقييم](reevaluations.json)

## حساب التغطية

| التصنيف | قبل الإصلاح | بعد الإصلاح |
| --- | ---: | ---: |
| `ACCEPTED_NOT_RUN` | 1,270 | 1,323 |
| `PARTIAL` | 1,225 | 1,241 |
| `REJECTED` | 75 | 0 |
| `DUPLICATE` | 20 | 0 |
| `BLOCKED` | 16 | 20 |
| `MISSING` | 822 | 844 |

الصفر في المرفوض والمكرر بعد الإصلاح يعني أن الادعاء المعيب صُحّح أو سُحب إلى فجوة مصنفة بحسب حالتها. تظل صلات التتبع إلى الأحكام السابقة في السجل. شملت الدفعة 42 ملف اختبار مستوعباً و340 عبارة تعريف داخل `main`، هي تعداد ساكن للمصدر.

## العوائق والحدود المتبقية

- **تنفيذ خارج نطاق الإصلاح** ثلاثة مفاتيح لمزامنة مراكز التكلفة والفروع وفق OD-021. الشاهد الحالي يثبت غياب مجموعتي اللقطة. تبقى مطالبات المزامنة معطلة إلى أن تتوفر قناة تطبيق تدعم القرار.
- **قرار مالك أو عقد غير محسوم** 17 زوجاً، تشمل تاريخ الفترة المعكوس، وتكرار عمليات الهدر والتصنيع والملف التعريفي، وتمثيل مزامنة ترحيل الجرد، وتعويض الترحيل، ومدخل حذف سطر التحويل غير القابل للوصول. تحتوي قائمة الفجوات معرفات الأزواج وسبب كل عائق.
- **استكمال الشاهد** تشمل الأعمال المفتوحة مساري إعادة محاولة إنشاء الشراء، أثر الأسعار عند فشل الكتابة، تصدير محتوى PDF، فحص التحديث من إعدادات التطبيق، واستقلال شاهد حساب سلامة التدقيق. بقيت الحالات التي تكتفي بخدمة محاكاة أو بإعداد مزامنة محلي ضمن حدودها. تفاصيل W09 وW10 وW15 وW17 وW19 وW20 وW22 وW23 محفوظة في [تصرفات نتائج التقرير السابق](finding-dispositions.json).
- **المراجعة التاريخية** تُسند 298 خانة حُسمت جزئياً إلى حزم مستقلة داخل التكليفات. لا تتكرر هذه الخانات في مقام 3,428، ويحتاج ربط كل خانة بزوج أو قرار إلى شاهد أو مرجع مالك صالح.

## التكليفات الجاهزة

| المدير | أزواج متبقية | من المخطط التاريخي | خانات تاريخية مستقلة |
| --- | ---: | ---: | ---: |
| [M01](M01.md) | 898 | 421 | 95 |
| [M02](M02.md) | 571 | 303 | 81 |
| [M03](M03.md) | 636 | 104 | 122 |

تغطي التكليفات كل زوج متبقٍ مرة واحدة. لكل مدير ثلاث حزم عمل وملف JSON يحفظ الملكية والمفاتيح والشواهد المرشحة. الحالة `READY_NOT_DISPATCHED`.

## استخدام السجل والتحقق منه

- [requirements.csv](requirements.csv) هو سجل العمل الحالي لكل المتطلبات الإلزامية. يبيّن `architect_status` الحكم قبل الإصلاح و`after_status` الحكم الحالي. الحقول `witness_revision` و`witness_path` و`witness_line` تحدد الشاهد.
- [gaps.csv](gaps.csv) هو ناتج اختيار الصفوف التي تحمل حكماً غير `ACCEPTED_NOT_RUN`. [summary.json](summary.json) يلخص جميع الأحكام وحصص المدراء. [reevaluations.json](reevaluations.json) يوثّق انتقالات الأحكام، وSHAs التسليم، ومحددات الحالات.
- لإعادة الحساب، اجمع الصفوف لكل قيمة في `architect_status` و`after_status`. مقام النسب هو عدد مفاتيح `requirement_id` الفريدة، وعدد الأزواج في التكليفات الثلاثة يساوي عدد صفوف الفجوات. خانات `historical_dispositions` لها عد مستقل.
- نجح فاحص الفهرسة الهيكلي وفاحص إغلاق T01a/T01b الساكن. طوبقت حدود التسجيل ومواقع الشواهد والملكية دون تشغيل Flutter أو Analyzer أو Build أو GitHub Actions. بقيت تغييرات الفرع في الاختبارات والتوثيق، وفرعا السجل المركزي و`main` خارج هذه الدفعة.
