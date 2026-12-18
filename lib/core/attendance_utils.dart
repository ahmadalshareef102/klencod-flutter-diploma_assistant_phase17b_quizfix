import 'models.dart';
import 'utils.dart';

/// عدّاد حالات الحضور لطالب واحد في دورة واحدة.
///
/// نسبة الحضور = (حاضر + متأخر) ÷ (حاضر + متأخر + غائب).
/// حالة «بعذر» لا تُحتسب غياباً ولا حضوراً (تُستثنى من المقام).
class AttCounts {
  int present = 0;
  int absent = 0;
  int late = 0;
  int excused = 0;

  void add(AttStatus s) {
    switch (s) {
      case AttStatus.present:
        present++;
      case AttStatus.absent:
        absent++;
      case AttStatus.late:
        late++;
      case AttStatus.excused:
        excused++;
    }
  }

  int get recorded => present + absent + late + excused;

  /// null إذا لم يُسجَّل أي يوم محسوب.
  double? get rate {
    final d = present + late + absent;
    if (d == 0) return null;
    return (present + late) / d * 100;
  }
}

/// يجمع سجلات الحضور حسب الطالب.
Map<int, AttCounts> summarizeAttendance(List<Map<String, Object?>> rows) {
  final out = <int, AttCounts>{};
  for (final r in rows) {
    final st = attStatusFromKey(r['status'] as String?);
    if (st == null) continue;
    out.putIfAbsent(r['student_id'] as int, AttCounts.new).add(st);
  }
  return out;
}

/// نسبة مئوية للعرض: 87% أو «—».
String fmtRate(double? r) => r == null ? '—' : '${r.round()}%';

String _csvCell(String v) {
  if (v.contains(',') || v.contains('"') || v.contains('\n')) {
    return '"${v.replaceAll('"', '""')}"';
  }
  return v;
}

/// ملف CSV لسجل الحضور (يُفتح في Excel). يبدأ بـ BOM ليظهر العربي سليماً.
String buildAttendanceCsv({
  required List<Student> students,
  required List<Map<String, Object?>> rows,
}) {
  final dates = <String>{for (final r in rows) r['date'] as String}.toList()
    ..sort();
  final byStudent = <int, Map<String, String>>{};
  for (final r in rows) {
    final st = attStatusFromKey(r['status'] as String?);
    if (st == null) continue;
    byStudent.putIfAbsent(r['student_id'] as int, () => <String, String>{})[
        r['date'] as String] = st.label;
  }
  final counts = summarizeAttendance(rows);
  final b = StringBuffer('\uFEFF');
  b.writeln(<String>[
    'رقم الطالب',
    'الاسم',
    ...dates.map(fmtDate),
    'حاضر',
    'غائب',
    'متأخر',
    'بعذر',
    'نسبة الحضور',
  ].map(_csvCell).join(','));
  for (final s in students) {
    final c = counts[s.id] ?? AttCounts();
    final m = byStudent[s.id] ?? const <String, String>{};
    b.writeln(<String>[
      '${s.number}',
      s.name,
      ...dates.map((d) => m[d] ?? ''),
      '${c.present}',
      '${c.absent}',
      '${c.late}',
      '${c.excused}',
      fmtRate(c.rate),
    ].map(_csvCell).join(','));
  }
  return b.toString();
}
