/// المرحلة 13: اختصارات الرئيسية القابلة للترتيب.
/// الترتيب يُحفظ في settings (يدخل النسخ الاحتياطي والمزامنة)،
/// ولا تغيير في مخطط قاعدة البيانات.

/// كل الاختصارات المعروفة بترتيبها الافتراضي.
const List<String> defaultShortcutOrder = <String>[
  'search',
  'add_student',
  'attendance',
  'cards',
  'courses',
  'lectures',
  'questions',
  'exams',
  'fees',
  'scan',
  'backup',
];

/// اختصارات حساسة تُخفى في وضع عرض الطالب مهما كان ترتيبها
/// (رسوم واختبارات ونسخ احتياطي وإضافة طالب وبطاقات).
const Set<String> sensitiveShortcuts = <String>{
  'add_student',
  'cards',
  'lectures',
  'exams',
  'fees',
  'scan',
  'backup',
};

/// يقرأ الترتيب المحفوظ ويكمله: مجهول يُحذف، ومكرر يُحذف،
/// واختصار جديد (من تحديث لاحق) يظهر في آخر القائمة بترتيبه الافتراضي.
List<String> parseShortcutOrder(String? raw) {
  final out = <String>[];
  if (raw != null) {
    for (final id in raw.split(',')) {
      final t = id.trim();
      if (defaultShortcutOrder.contains(t) && !out.contains(t)) out.add(t);
    }
  }
  for (final id in defaultShortcutOrder) {
    if (!out.contains(id)) out.add(id);
  }
  return out;
}

String serializeShortcutOrder(List<String> order) => order.join(',');

/// ينقل عنصراً في القائمة (للسحب في واجهة الترتيب).
/// [newIndex] بمعنى ReorderableListView: بعد إزالة العنصر.
List<String> moveShortcut(List<String> order, int oldIndex, int newIndex) {
  final out = List<String>.of(order);
  if (oldIndex < 0 || oldIndex >= out.length) return out;
  var target = newIndex;
  if (target > oldIndex) target -= 1;
  if (target < 0) target = 0;
  if (target > out.length - 1) target = out.length - 1;
  final item = out.removeAt(oldIndex);
  out.insert(target, item);
  return out;
}
