import 'dart:convert';

import 'attendance_utils.dart';
import 'exam_models.dart';
import 'fees.dart';
import 'models.dart';
import 'schedule.dart';
import 'utils.dart';

/// المرحلة 9: لوحة المتابعة والتنبيهات.
///
/// كل الحسابات هنا من البيانات الحالية فقط (حضور، رسوم، درجات، اختبارات،
/// تواريخ الدورات) دون أي إدخال إضافي ودون تغيير مخطط قاعدة البيانات:
/// حدود التنبيه وحالة التجاهل/التأجيل تُحفظ في جدول settings الحالي.

enum DashAlertKind { absence, fees, courseEnding, gradesMissing }

class DashAlert {
  /// معرّف ثابت يتضمن قيمة الحالة (عدد الغياب/المتبقي/عدد الناقص)
  /// حتى يعود التنبيه للظهور إذا تغيّرت البيانات بعد تجاهله.
  final String id;
  final DashAlertKind kind;
  final String title;
  final String detail;

  /// الأكبر يظهر أولاً.
  final int severity;

  const DashAlert({
    required this.id,
    required this.kind,
    required this.title,
    required this.detail,
    required this.severity,
  });
}

class ChartPoint {
  final String label;
  final double value;
  final String valueLabel;
  const ChartPoint(this.label, this.value, this.valueLabel);
}

class DashboardData {
  final String todayLecture;
  final String todayLectureDetail;
  final String nextExam;
  final String nextExamDetail;
  final int dueCount;
  final double dueTotal;
  final List<DashAlert> alerts;
  final List<ChartPoint> attendanceChart;
  final List<ChartPoint> gradeChart;
  final List<ChartPoint> feesChart;

  const DashboardData({
    required this.todayLecture,
    required this.todayLectureDetail,
    required this.nextExam,
    required this.nextExamDetail,
    required this.dueCount,
    required this.dueTotal,
    required this.alerts,
    required this.attendanceChart,
    required this.gradeChart,
    required this.feesChart,
  });
}

int dashAbsenceLimit(Map<String, String> settings) {
  final v = int.tryParse(toWesternDigits(settings['dash_absence_limit'] ?? ''));
  return (v == null || v < 1) ? 3 : v;
}

int dashCourseEndDays(Map<String, String> settings) {
  final v =
      int.tryParse(toWesternDigits(settings['dash_course_end_days'] ?? ''));
  return (v == null || v < 0) ? 7 : v;
}

/// حالة إخفاء التنبيهات: JSON بصيغة {"alertId": "forever"|"yyyy-MM-dd"}.
Map<String, String> parseAlertState(String? raw) {
  try {
    final d = jsonDecode(raw ?? '');
    if (d is Map) {
      return <String, String>{
        for (final e in d.entries) '${e.key}': '${e.value}',
      };
    }
  } catch (_) {}
  return <String, String>{};
}

bool alertHidden(String id, Map<String, String> state, DateTime now) {
  final v = state[id];
  if (v == null) return false;
  if (v == 'forever') return true;
  final until = DateTime.tryParse(v);
  if (until == null) return false;
  final today = DateTime(now.year, now.month, now.day);
  return !today.isAfter(until);
}

class _Band {
  final String label;
  final double min;
  const _Band(this.label, this.min);
}

/// نفس سلّم التقدير الافتراضي والقابل للتعديل في شاشة الدرجات (grade_scale).
List<_Band> _gradeBands(Map<String, String> settings) {
  const fallback = <_Band>[
    _Band('ممتاز', 90),
    _Band('جيد جداً', 80),
    _Band('جيد', 70),
    _Band('مقبول', 60),
    _Band('راسب', 0),
  ];
  try {
    final raw = jsonDecode(settings['grade_scale'] ?? '');
    if (raw is List) {
      final list = raw
          .whereType<Map>()
          .map((e) => _Band('${e['label']}', (e['min'] as num).toDouble()))
          .toList();
      if (list.length == 5) return list;
    }
  } catch (_) {}
  return fallback;
}

const List<String> _monthNames = <String>[
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
];

DashboardData computeDashboard({
  required List<Student> students,
  required List<Course> courses,
  required Map<int, List<Map<String, Object?>>> attendanceByCourse,
  required List<Exam> exams,
  required Map<int, FeeSummary> feeSummaries,
  required List<Map<String, Object?>> payments,
  required List<Map<String, Object?>> gradeRows,
  required Map<String, String> settings,
  required String currency,
  DateTime? now,
}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final alerts = <DashAlert>[];

  // ---------- مهام اليوم: محاضرة اليوم ----------
  final running = courses
      .where((c) => c.statusAt(today) == CourseStatus.running)
      .toList();
  String todayLecture;
  String todayLectureDetail;
  if (isHoliday(today)) {
    todayLecture = 'اليوم الجمعة — عطلة';
    todayLectureDetail = running.isEmpty
        ? 'لا توجد دورة جارية حالياً'
        : 'الدورة الجارية: ${running.first.name}';
  } else if (running.isNotEmpty) {
    todayLecture = running.map((c) => c.name).join('، ');
    final end = running.first.endDate;
    todayLectureDetail =
        end == null ? 'محاضرة اليوم' : 'تنتهي الدورة في ${fmtDate(end)}';
  } else {
    final upcoming = courses
        .where((c) => c.statusAt(today) == CourseStatus.upcoming)
        .toList()
      ..sort((a, b) => (a.startDate ?? '').compareTo(b.startDate ?? ''));
    if (upcoming.isNotEmpty) {
      todayLecture = 'لا محاضرة اليوم';
      todayLectureDetail =
          'القادمة: ${upcoming.first.name} في ${fmtDate(upcoming.first.startDate)}';
    } else {
      todayLecture = 'لا محاضرة اليوم';
      todayLectureDetail = 'لا توجد دورة جارية أو قادمة مجدولة';
    }
  }

  // ---------- مهام اليوم: اختبار قادم ----------
  final futureExams = exams.where((e) {
    final d = DateTime.tryParse(e.date);
    return d != null && !DateTime(d.year, d.month, d.day).isBefore(today);
  }).toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  String nextExam;
  String nextExamDetail;
  if (futureExams.isEmpty) {
    nextExam = 'لا اختبار قادم';
    nextExamDetail = 'لم يُجدول اختبار بتاريخ اليوم أو بعده';
  } else {
    final e = futureExams.first;
    final d = DateTime.parse(e.date);
    final days = DateTime(d.year, d.month, d.day).difference(today).inDays;
    nextExam = e.title;
    nextExamDetail = days == 0
        ? 'اليوم ${fmtDate(e.date)}'
        : 'بعد $days ${days == 1 ? 'يوم' : 'أيام'} — ${fmtDate(e.date)}';
  }

  // ---------- الرسوم المستحقة ----------
  var dueCount = 0;
  var dueTotal = 0.0;
  for (final s in students) {
    final f = feeSummaries[s.id];
    if (f != null && f.hasFee && f.remaining > 0.01) {
      dueCount++;
      dueTotal += f.remaining;
    }
  }

  // ---------- تنبيه: غياب تجاوز الحد ----------
  final absenceLimit = dashAbsenceLimit(settings);
  final absentByStudent = <int, int>{};
  final countsByStudent = <int, AttCounts>{};
  for (final rows in attendanceByCourse.values) {
    final counts = summarizeAttendance(rows);
    counts.forEach((studentId, c) {
      absentByStudent[studentId] = (absentByStudent[studentId] ?? 0) + c.absent;
      final total = countsByStudent.putIfAbsent(studentId, AttCounts.new);
      total.present += c.present;
      total.absent += c.absent;
      total.late += c.late;
      total.excused += c.excused;
    });
  }
  for (final s in students) {
    final absent = absentByStudent[s.id] ?? 0;
    if (absent >= absenceLimit) {
      final rate = countsByStudent[s.id]?.rate;
      alerts.add(DashAlert(
        id: 'absence_${s.id}_$absent',
        kind: DashAlertKind.absence,
        title: 'غياب متكرر: ${s.name}',
        detail:
            'غاب $absent ${absent == 1 ? 'مرة' : 'مرات'} (الحد $absenceLimit) — نسبة حضوره ${fmtRate(rate)}',
        severity: 80 + absent,
      ));
    }
  }

  // ---------- تنبيه: رسوم متبقية بعد بدء الدراسة ----------
  // لا يوجد تاريخ استحقاق أقساط في البيانات، فتُعد الرسوم المتبقية
  // «متأخرة» متى بدأت دورة من دورات الدفعة (جارية أو منتهية).
  final studyStarted = courses.any((c) {
    final st = c.statusAt(today);
    return st == CourseStatus.running || st == CourseStatus.finished;
  });
  if (studyStarted) {
    for (final s in students) {
      final f = feeSummaries[s.id];
      if (f != null && f.hasFee && f.remaining > 0.01) {
        alerts.add(DashAlert(
          id: 'fees_${s.id}_${f.remaining.round()}',
          kind: DashAlertKind.fees,
          title: 'رسوم متبقية: ${s.name}',
          detail:
              'المتبقي ${fmtMoney(f.remaining)} $currency من ${fmtMoney(f.due)} $currency',
          severity: 60,
        ));
      }
    }
  }

  // ---------- تنبيه: دورة قاربت تنتهي ----------
  final endDays = dashCourseEndDays(settings);
  for (final c in courses) {
    if (c.statusAt(today) != CourseStatus.running) continue;
    final e = c.endDate == null ? null : DateTime.tryParse(c.endDate!);
    if (e == null) continue;
    final days = DateTime(e.year, e.month, e.day).difference(today).inDays;
    if (days >= 0 && days <= endDays) {
      alerts.add(DashAlert(
        id: 'course_end_${c.id}_${c.endDate}',
        kind: DashAlertKind.courseEnding,
        title: 'دورة قاربت تنتهي: ${c.name}',
        detail: days == 0
            ? 'تنتهي اليوم ${fmtDate(c.endDate)}'
            : 'تنتهي بعد $days ${days == 1 ? 'يوم' : 'أيام'} — ${fmtDate(c.endDate)}',
        severity: 70 - days,
      ));
    }
  }

  // ---------- تنبيه: درجات مادة منتهية لم تُرصد ----------
  final gradedByCourse = <int, Set<int>>{};
  for (final r in gradeRows) {
    gradedByCourse
        .putIfAbsent(r['course_id'] as int, () => <int>{})
        .add(r['student_id'] as int);
  }
  for (final c in courses) {
    if (c.statusAt(today) != CourseStatus.finished) continue;
    final graded = gradedByCourse[c.id] ?? const <int>{};
    final missing =
        students.where((s) => !graded.contains(s.id)).length;
    if (missing > 0 && students.isNotEmpty) {
      alerts.add(DashAlert(
        id: 'grades_${c.id}_$missing',
        kind: DashAlertKind.gradesMissing,
        title: 'درجات لم تُرصد: ${c.name}',
        detail:
            'انتهت الدورة في ${fmtDate(c.endDate)} وبقي $missing من ${students.length} طالباً بلا درجة',
        severity: 90,
      ));
    }
  }

  alerts.sort((a, b) {
    final bySeverity = b.severity.compareTo(a.severity);
    return bySeverity != 0 ? bySeverity : a.title.compareTo(b.title);
  });

  // ---------- رسم: حضور الدفعة لكل دورة ----------
  final attendanceChart = <ChartPoint>[];
  for (final c in courses) {
    final rows = attendanceByCourse[c.id] ?? const <Map<String, Object?>>[];
    var present = 0, late = 0, absent = 0;
    for (final counts in summarizeAttendance(rows).values) {
      present += counts.present;
      late += counts.late;
      absent += counts.absent;
    }
    final denom = present + late + absent;
    if (denom == 0) continue;
    final rate = (present + late) / denom * 100;
    attendanceChart.add(ChartPoint(c.name, rate, fmtRate(rate)));
  }

  // ---------- رسم: توزيع التقديرات (المكتملة درجاتهم فقط) ----------
  final bands = _gradeBands(settings);
  final bandCounts = <String, int>{for (final b in bands) b.label: 0};
  if (courses.isNotEmpty) {
    final scoreByStudentCourse = <int, Map<int, double>>{};
    for (final r in gradeRows) {
      scoreByStudentCourse.putIfAbsent(
          r['student_id'] as int, () => <int, double>{})[r['course_id'] as int] =
          (r['score'] as num).toDouble();
    }
    for (final s in students) {
      final mine = scoreByStudentCourse[s.id];
      if (mine == null || mine.length < courses.length) continue;
      var sum = 0.0;
      var complete = true;
      for (final c in courses) {
        final v = mine[c.id];
        if (v == null) {
          complete = false;
          break;
        }
        sum += v;
      }
      if (!complete) continue;
      final avg = sum / courses.length;
      var label = bands.last.label;
      for (final b in bands) {
        if (avg >= b.min) {
          label = b.label;
          break;
        }
      }
      bandCounts[label] = (bandCounts[label] ?? 0) + 1;
    }
  }
  final gradeChart = <ChartPoint>[
    for (final b in bands)
      ChartPoint(b.label, (bandCounts[b.label] ?? 0).toDouble(),
          '${bandCounts[b.label] ?? 0}'),
  ];

  // ---------- رسم: تحصيل الرسوم آخر 6 أشهر ----------
  final feesChart = <ChartPoint>[];
  for (var i = 5; i >= 0; i--) {
    final month = DateTime(today.year, today.month - i, 1);
    var sum = 0.0;
    for (final p in payments) {
      final d = DateTime.tryParse((p['date'] as String?) ?? '');
      if (d != null && d.year == month.year && d.month == month.month) {
        sum += ((p['amount'] as num?) ?? 0).toDouble();
      }
    }
    feesChart.add(ChartPoint(
      '${_monthNames[month.month - 1]} ${month.year}',
      sum,
      fmtMoney(sum),
    ));
  }

  return DashboardData(
    todayLecture: todayLecture,
    todayLectureDetail: todayLectureDetail,
    nextExam: nextExam,
    nextExamDetail: nextExamDetail,
    dueCount: dueCount,
    dueTotal: dueTotal,
    alerts: alerts,
    attendanceChart: attendanceChart,
    gradeChart: gradeChart,
    feesChart: feesChart,
  );
}
