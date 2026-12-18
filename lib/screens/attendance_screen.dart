import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../core/export_utils.dart';

import '../core/adaptive.dart';
import '../core/app_state.dart';
import '../core/platform.dart';
import '../core/attendance_pdf.dart';
import '../core/attendance_utils.dart';
import '../core/db.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';
import 'cohort_sheet.dart';
import 'attendance_scan_screen.dart';
import 'course_picker.dart';

Color attColor(AttStatus s) {
  switch (s) {
    case AttStatus.present:
      return AppColors.green;
    case AttStatus.absent:
      return AppColors.red;
    case AttStatus.late:
      return AppColors.amber;
    case AttStatus.excused:
      return AppColors.cyan;
  }
}

IconData attIcon(AttStatus s) {
  switch (s) {
    case AttStatus.present:
      return Icons.check_circle_rounded;
    case AttStatus.absent:
      return Icons.cancel_rounded;
    case AttStatus.late:
      return Icons.schedule_rounded;
    case AttStatus.excused:
      return Icons.assignment_late_rounded;
  }
}

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  int? _courseId;
  DateTime _date = DateTime.now();
  Map<int, String> _status = <int, String>{};
  List<Map<String, Object?>> _rows = <Map<String, Object?>>[];
  String _key = '';

  Course? _resolveCourse(AppState app) {
    for (final c in app.courses) {
      if (c.id == _courseId) return c;
    }
    return app.currentCourse ?? (app.courses.isEmpty ? null : app.courses.first);
  }

  Future<void> _reload() async {
    final app = AppScope.read(context);
    final c = _resolveCourse(app);
    if (c == null) return;
    try {
      final st = await AppDb.instance.attendanceOn(c.id, isoDate(_date));
      final rows = await AppDb.instance.attendanceAll(c.id);
      if (!mounted) return;
      setState(() {
        _status = st;
        _rows = rows;
      });
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر تحميل الحضور: $e');
    }
  }

  Future<void> _set(Student s, AttStatus st) async {
    final app = AppScope.read(context);
    final c = _resolveCourse(app);
    if (c == null || s.id == null) return;
    final next = _status[s.id!] == st.name ? null : st;
    setState(() {
      if (next == null) {
        _status.remove(s.id!);
      } else {
        _status[s.id!] = next.name;
      }
    });
    try {
      await AppDb.instance
          .setAttendance(c.id, s.id!, isoDate(_date), next?.name);
      await _reload();
      app.bump();
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر الحفظ: $e');
    }
  }

  Future<void> _all(AttStatus? st) async {
    final app = AppScope.read(context);
    final c = _resolveCourse(app);
    if (c == null || app.students.isEmpty) return;
    if (st == null) {
      final ok = await confirmDialog(
        context,
        title: 'مسح تحضير اليوم',
        message: 'سيُمسح تسجيل الحضور لكل الطلاب في ${fmtDate(isoDate(_date))}.',
        confirmText: 'مسح',
        danger: true,
      );
      if (!ok) return;
    }
    try {
      await AppDb.instance.setAttendanceBulk(
        c.id,
        app.students.map((s) => s.id!).toList(),
        isoDate(_date),
        st?.name,
      );
      await _reload();
      app.bump();
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر الحفظ: $e');
    }
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2045),
    );
    if (d != null) setState(() => _date = d);
  }

  void _shift(int days) =>
      setState(() => _date = _date.add(Duration(days: days)));

  /// المرحلة 13: مسح بطاقات الطلاب QR لتسجيل الحضور.
  Future<void> _scanCards() async {
    final app = AppScope.read(context);
    final c = _resolveCourse(app);
    if (c == null) return;
    await Navigator.push<int>(
      context,
      AppRoute<int>(
          builder: (_) => AttendanceScanScreen(course: c, date: _date)),
    );
    if (mounted) await _reload();
  }

  /// المرحلة 16: كشف حضور مسجل PDF لفترة يختارها المدرس.
  Future<void> _printSheet(Course c) async {
    final app = AppScope.read(context);
    if (_rows.isEmpty) {
      showSnack(context, 'لا يوجد سجل حضور لطباعته');
      return;
    }
    final period = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('كشف حضور للطباعة — الفترة'),
        children: <Widget>[
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 0),
            child: const Text('كل السجل'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 30),
            child: const Text('آخر 30 يوماً'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 7),
            child: const Text('آخر 7 أيام'),
          ),
        ],
      ),
    );
    if (period == null || !mounted) return;
    try {
      final from = period == 0
          ? null
          : isoDate(DateTime.now().subtract(Duration(days: period - 1)));
      final bytes = await buildAttendanceSheetPdf(
        institute: app.instituteName,
        cohortName: app.currentCohort?.name ?? '',
        course: c,
        students: app.students,
        rows: _rows,
        fromIso: from,
      );
      await printPdfBytes(bytes, 'كشف حضور ${c.name}');
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّرت الطباعة: $e');
    }
  }

  /// المرحلة 16: كشف تحضير فارغ للطباعة والتحضير اليدوي.
  Future<void> _printBlank(Course c) async {
    final app = AppScope.read(context);
    try {
      final bytes = await buildBlankAttendancePdf(
        institute: app.instituteName,
        cohortName: app.currentCohort?.name ?? '',
        course: c,
        students: app.students,
      );
      await printPdfBytes(bytes, 'كشف تحضير فارغ ${c.name}');
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّرت الطباعة: $e');
    }
  }

  Future<void> _export(Course c) async {
    final app = AppScope.read(context);
    if (_rows.isEmpty) {
      showSnack(context, 'لا يوجد سجل حضور لتصديره');
      return;
    }
    try {
      final csv = buildAttendanceCsv(students: app.students, rows: _rows);
      final dir = await getTemporaryDirectory();
      final f = File(p.join(dir.path, 'attendance_${c.idx}_${fileStamp()}.csv'));
      await f.writeAsString(csv);
      await shareFilePath(f.path, text: 'سجل حضور: ${c.name}');
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر التصدير: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final course = _resolveCourse(app);
    if (course != null) {
      final key =
          '${app.cohortId}|${course.id}|${isoDate(_date)}|${app.students.length}';
      if (key != _key) {
        _key = key;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _reload();
        });
      }
    }

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الحضور والغياب'),
          actions: <Widget>[
            if (course != null && !isDesktop)
              IconButton(
                tooltip: 'مسح بطاقات الحضور QR',
                icon: const Icon(Icons.qr_code_scanner_rounded),
                onPressed: _scanCards,
              ),
            if (course != null && !app.studentMode)
              PopupMenuButton<String>(
                tooltip: 'طباعة وتصدير الحضور',
                icon: const Icon(Icons.print_rounded),
                onSelected: (v) {
                  if (v == 'sheet') _printSheet(course);
                  if (v == 'blank') _printBlank(course);
                  if (v == 'csv') _export(course);
                },
                itemBuilder: (_) => const <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(
                    value: 'sheet',
                    child: Text('كشف حضور PDF للطباعة'),
                  ),
                  PopupMenuItem<String>(
                    value: 'blank',
                    child: Text('كشف تحضير فارغ للطباعة'),
                  ),
                  PopupMenuItem<String>(
                    value: 'csv',
                    child: Text('تصدير السجل (CSV)'),
                  ),
                ],
              ),
            const CohortChip(),
            const SizedBox(width: 12),
          ],
          bottom: const TabBar(
            tabs: <Tab>[
              Tab(text: 'تحضير اليوم'),
              Tab(text: 'السجل والنسب'),
            ],
          ),
        ),
        body: course == null
            ? const EmptyState(
                icon: Icons.fact_check_rounded,
                title: 'لا توجد دورات',
                message: 'اختر دفعة لتسجيل حضورها.',
              )
            : app.students.isEmpty
                ? const EmptyState(
                    icon: Icons.groups_rounded,
                    title: 'لا يوجد طلاب',
                    message: 'أضف طلاب الدفعة من تبويب «الطلاب» ثم سجّل حضورهم.',
                  )
                : Column(
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: CoursePicker(
                          courses: app.courses,
                          selectedId: course.id,
                          onChanged: (c) {
                            setState(() => _courseId = c.id);
                          },
                        ),
                      ),
                      Expanded(
                        child: TabBarView(
                          children: <Widget>[
                            _TodayTab(
                              students: app.students,
                              status: _status,
                              date: _date,
                              onSet: _set,
                              onAll: _all,
                              onPickDate: _pickDate,
                              onShift: _shift,
                              onToday: () =>
                                  setState(() => _date = DateTime.now()),
                              onScan: isDesktop ? null : _scanCards,
                            ),
                            _HistoryTab(
                              students: app.students,
                              rows: _rows,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _TodayTab extends StatelessWidget {
  final List<Student> students;
  final Map<int, String> status;
  final DateTime date;
  final Future<void> Function(Student, AttStatus) onSet;
  final Future<void> Function(AttStatus?) onAll;
  final VoidCallback onPickDate;
  final void Function(int) onShift;
  final VoidCallback onToday;
  final VoidCallback? onScan;

  const _TodayTab({
    required this.students,
    required this.status,
    required this.date,
    required this.onSet,
    required this.onAll,
    required this.onPickDate,
    required this.onShift,
    required this.onToday,
    this.onScan,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final counts = AttCounts();
    for (final s in students) {
      final st = attStatusFromKey(status[s.id]);
      if (st != null) counts.add(st);
    }
    final unmarked = students.length - counts.recorded;
    final now = DateTime.now();
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;

    // ترويسة ثابتة ثم بطاقات الطلاب ببناء كسول (دفعات كبيرة).
    final header = <Widget>[
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: 'اليوم السابق',
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: () => onShift(-1),
              ),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onPickDate,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      children: <Widget>[
                        Text(
                          fmtDate(isoDate(date)),
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          isToday ? 'اليوم · اضغط لتغيير التاريخ' : 'اضغط لتغيير التاريخ',
                          style: TextStyle(
                              fontSize: 11, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (!isToday)
                IconButton(
                  tooltip: 'اليوم',
                  icon: const Icon(Icons.today_rounded),
                  onPressed: onToday,
                ),
              IconButton(
                tooltip: 'اليوم التالي',
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: () => onShift(1),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: AppColors.green,
                    minimumSize: const Size.fromHeight(46)),
                onPressed: () => onAll(AttStatus.present),
                icon: const Icon(Icons.done_all_rounded),
                label: const Text('الكل حاضر'),
              ),
            ),
            if (onScan != null) ...<Widget>[
              const SizedBox(width: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 46)),
                onPressed: onScan,
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text('مسح بطاقات'),
              ),
            ],
            const SizedBox(width: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 46)),
              onPressed: () => onAll(null),
              icon: const Icon(Icons.layers_clear_rounded),
              label: const Text('مسح'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            Pill('حاضر ${counts.present}', color: AppColors.green),
            Pill('غائب ${counts.absent}', color: AppColors.red),
            Pill('متأخر ${counts.late}', color: AppColors.amber),
            Pill('بعذر ${counts.excused}', color: AppColors.cyan),
            if (unmarked > 0) Pill('بدون تسجيل $unmarked', color: Colors.blueGrey),
          ],
        ),
        const SizedBox(height: 12),
    ];
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: students.length + 1,
      itemBuilder: (_, i) {
        if (i == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: header,
          );
        }
        final s = students[i - 1];
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _StudentAttCard(
            student: s,
            current: attStatusFromKey(status[s.id]),
            onSet: (st) => onSet(s, st),
          ),
        );
      },
    );
  }
}

class _StudentAttCard extends StatelessWidget {
  final Student student;
  final AttStatus? current;
  final ValueChanged<AttStatus> onSet;

  const _StudentAttCard({
    required this.student,
    required this.current,
    required this.onSet,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              CircleAvatar(
                radius: 16,
                backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                child: Text('${student.number}',
                    style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  student.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              for (final st in AttStatus.values) ...<Widget>[
                Expanded(
                  child: _StatusButton(
                    status: st,
                    selected: current == st,
                    onTap: () => onSet(st),
                    idleColor: cs.onSurfaceVariant,
                  ),
                ),
                if (st != AttStatus.excused) const SizedBox(width: 6),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusButton extends StatelessWidget {
  final AttStatus status;
  final bool selected;
  final VoidCallback onTap;
  final Color idleColor;

  const _StatusButton({
    required this.status,
    required this.selected,
    required this.onTap,
    required this.idleColor,
  });

  @override
  Widget build(BuildContext context) {
    final color = attColor(status);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected ? color : color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? color : color.withValues(alpha: 0.25),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(attIcon(status),
                size: 18, color: selected ? Colors.white : color),
            const SizedBox(height: 2),
            Text(
              status.label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _HistoryTab extends StatelessWidget {
  final List<Student> students;
  final List<Map<String, Object?>> rows;

  const _HistoryTab({required this.students, required this.rows});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final counts = summarizeAttendance(rows);
    final days = <String>{for (final r in rows) r['date'] as String}.length;

    final rates = <double>[
      for (final s in students)
        if (counts[s.id]?.rate != null) counts[s.id]!.rate!,
    ];
    final avg = rates.isEmpty
        ? null
        : rates.reduce((a, b) => a + b) / rates.length;

    if (rows.isEmpty) {
      return const EmptyState(
        icon: Icons.history_rounded,
        title: 'لا يوجد سجل بعد',
        message: 'سجّل حضور أي يوم من تبويب «تحضير اليوم» لتظهر النسب هنا.',
      );
    }

    final header = <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: StatCard(
                icon: Icons.event_available_rounded,
                label: 'أيام مسجلة',
                value: '$days',
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: StatCard(
                icon: Icons.percent_rounded,
                label: 'متوسط الحضور',
                value: fmtRate(avg),
                color: AppColors.green,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Text(
            'نسبة الحضور = (حاضر + متأخر) ÷ (حاضر + متأخر + غائب). حالة «بعذر» لا تُحتسب غياباً.',
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
        ),
    ];
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: students.length + 1,
      itemBuilder: (_, i) {
        if (i == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: header,
          );
        }
        final s = students[i - 1];
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _HistoryRow(student: s, counts: counts[s.id] ?? AttCounts()),
        );
      },
    );
  }
}

class _HistoryRow extends StatelessWidget {
  final Student student;
  final AttCounts counts;
  const _HistoryRow({required this.student, required this.counts});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final r = counts.rate;
    final color = r == null
        ? Colors.blueGrey
        : r >= 85
            ? AppColors.green
            : r >= 70
                ? AppColors.amber
                : AppColors.red;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  student.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              Pill(fmtRate(r), color: color),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'حاضر ${counts.present} · غائب ${counts.absent} · متأخر ${counts.late} · بعذر ${counts.excused}',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: r == null ? 0 : r / 100,
              minHeight: 7,
              color: color,
              backgroundColor: color.withValues(alpha: 0.15),
            ),
          ),
        ],
      ),
    );
  }
}
