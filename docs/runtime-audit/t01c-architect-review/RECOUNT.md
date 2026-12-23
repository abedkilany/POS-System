# إعادة احتساب سجل T01c

استخدم `requirements.csv` لحساب التغطية و`evidence.json` للتحقق من الشواهد. يحمل `summary.json` القيم المشتقة وبيانات المراجع المثبّتة. تحفظ جميع الملفات نص UTF-8.

## وحدة الحساب

المفتاح هو `function_id + "." + axis`. تحتوي المصفوفة المعتمدة للمطابقة على كل صف `REQUIRED` من `obligations.json` عند SHA السجل المركزي. يستبعد مقام التغطية صفوف `N/A`. ترتبط كل مطالبة بمعرّف العامل وSHA وموضع تعريف الاختبار. ينطبق الحكم `ACCEPTED_NOT_RUN` على المحور المثبت ضمن ذلك الشاهد.

- `ACCEPTED_NOT_RUN` يقبل السلوك المؤلف ساكناً في نطاق الشاهد المذكور. لا توجد نتيجة تشغيل.
- `PARTIAL` يبقي الشاهد المرشح دون اعتماد كامل للمحور. يحدد `reason_code` ما إذا كان نطاق الشاهد محدوداً أو رابط التعريف قديماً أو بقي الحكم الدلالي معلقاً.
- `REJECTED` يسجل عيباً مثبتاً في قابلية استخدام الشاهد أو في ربط الحالة أو توقعها. يحتوي سجل الأدلة على الموضع والتعليل.
- `DUPLICATE` يسجل مطالبة تعتمد نفس جسم الاختبار أو استدعاء مساعد مطابق دون تحقق جديد للعملية المسماة. يوجد المرجع الأصلي في `duplicate_test_of`.
- `BLOCKED` يسجل عائق عقد أو مدخل قابل للوصول له شاهد. تظل الملاحظات غير المتحققة من تقارير العامل عند حالتها الأصلية في سجل الملاحظات.
- `MISSING` يسجل عدم وجود مطالبة عامل أو شاهد سلوكي يؤيد الزوج المطلوب. تظهر الروابط المصدرية أو الأدلة المساندة السابقة في أعمدتها عند توفرها.

## الحقول والحدود

- يسجل `official_baseline_status` الحالة التاريخية كما تظهر في صف المصفوفة. يعتمد `before_status` حكم هذه المراجعة. يشمل `after_status` الشواهد المؤهلة من جميع الفروع المثبّتة دون دمج.
- يسجل `historical_registry_cases` مواقع الـ979 حالة المسجلة في خط الأساس. استُخدمت مسارات التعريف في الملفات المجزأة وأجسام التعريفات عند رأس السجل. بعض المحددات التاريخية أسماء مركبة أو أسماء قوالب، وبقيت الروابط غير المحسومة في السجل. الحقل `raw_range_matches_archived_hash` مقارنة لنطاق الأسطر الخام فقط. طريقة التطبيع التاريخية للهاش لم تُعاد بناؤها، لذلك لا تدل هذه المقارنة وحدها على تغير نص الاختبار.
- حصيلة تعريفات الاختبار تعد مواضع `test` و`testWidgets` المسجلة في ملفات التسليم، دون تشغيل حلقات التسجيل أو توسيعها. حصيلة التفرد تستبعد مجموعات الاستدعاء المتطابقة المثبتة في `proven_duplicate_groups`. قد تحتاج تشابهات دلالية إضافية إلى حسم.
- تحمل مفاتيح `new_cases` معرّف العامل والمسار والسطر. حقل `assertions` يحدد أسطر التأكيد المباشر. يحتوي `endLine` حدود الشاهد. قد تمر بعض التأكيدات بمساعد، ويظهر اسمه في `shared_callback` حين يكون الاستدعاء مباشراً.
- تسرد `branches` تاريخ Git وفق الأساس المسجل لكل فرع. في Commits الدمج التاريخية، قائمة المسارات هي فرق ذلك الـCommit عن الأب الأول. تُفحص فروق محتوى الدفعة وتطابق ملفات العامل مع نسخة المدير كل على حدة.
- سجل `documented_remaining_evidence` يثبت ما ذُكر في التسليم عند الرأس. تحقق المراجع المستقل ظاهر في `findings` وحكم الصف. ولا يثبت إدراج احتمال خلل أن الخلل وقع أثناء التنفيذ.

## تحقق مستقل دون تشغيل اختبارات

من مجلد النتائج، أعد الحساب باستخدام قارئ CSV وJSON من مكتبة Python القياسية.

```python
import csv
import json
from collections import Counter

with open("requirements.csv", encoding="utf-8", newline="") as stream:
    rows = list(csv.DictReader(stream))
with open("gaps.csv", encoding="utf-8", newline="") as stream:
    gaps = list(csv.DictReader(stream))
with open("summary.json", encoding="utf-8") as stream:
    summary = json.load(stream)
with open("evidence.json", encoding="utf-8") as stream:
    evidence = json.load(stream)

keys = {row["requirement_id"] for row in rows}
expected_gaps = [row for row in rows if row["after_status"] != "ACCEPTED_NOT_RUN"]
assert len(keys) == len(rows) == summary["totals"]["required"]
assert expected_gaps == gaps
assert len({claim["requirement_id"] for claim in evidence["claims"]}) == len(evidence["claims"])
assert {claim["requirement_id"] for claim in evidence["claims"]} <= keys

for phase in ("before", "after"):
    counts = Counter(row[f"{phase}_status"] for row in rows)
    assert all(counts[state] == value for state, value in summary["totals"][phase].items())
    accepted = counts["ACCEPTED_NOT_RUN"]
    print(phase, dict(counts), f"{accepted}/{len(rows)}", f"{accepted / len(rows):.6%}")

accepted_new = sum(claim["status"] == "ACCEPTED_NOT_RUN" for claim in evidence["claims"])
duplicates = sum(len(group) - 1 for group in evidence["proven_duplicate_groups"])
print("worker claims", len(evidence["claims"]), "accepted", accepted_new)
print("test declarations", len(evidence["new_cases"]), "unique after proven duplicates",
      len(evidence["new_cases"]) - duplicates)
```

استخدم `git show SHA:path` لقراءة الشاهد عند السطر المحدد، و`git diff --name-status BASE SHA` لفحص ملكية المسارات. توفر SHA للفروع عند بدء المراجعة في `summary.json` والمفاتيح الأصلية في [مطابقة Issue #15](original-index.json).
