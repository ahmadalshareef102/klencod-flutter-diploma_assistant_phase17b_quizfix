import 'package:flutter/material.dart';

import '../core/adaptive.dart';
import '../core/app_state.dart';
import '../core/models.dart';
import '../core/schedule.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';
import 'cohort_sheet.dart';

class CoursesScreen extends StatelessWidget {
  const CoursesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(
        title: Text(app.currentCohort?.isCourse == true ? 'الدورة' : 'المواد'),
        actions: const <Widget>[CohortChip(), SizedBox(width: 12)],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addCourse(context),
        icon: const Icon(Icons.add),
        label: const Text('إضافة مادة/دورة'),
      ),
      body: app.courses.isEmpty
          ? const EmptyState(
              icon: Icons.menu_book_rounded,
              title: 'لا توجد دورات',
              message: 'اختر دفعة لعرض دوراتها.',
            )
          : AdaptiveListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: app.courses.length,
              spacing: 10,
              itemBuilder: (_, i) {
                final c = app.courses[i];
                return _CourseTile(
                  course: c,
                  status: c.statusAt(now),
                  onTap: () => showCourseSheet(context, c),
                );
              },
            ),
    );
  }
}

Future<void> _addCourse(BuildContext context) async {
  final app = AppScope.read(context);
  final name = await askText(context,
      title: 'مادة / دورة جديدة', label: 'الاسم', confirmText: 'إضافة');
  if (name == null) return;
  if (!context.mounted) return;
  final h = await askText(context,
      title: 'عدد الساعات', label: 'الساعات (اختياري)', initial: '0');
  final hours = int.tryParse(toWesternDigits((h ?? '0').trim())) ?? 0;
  await app.addCourse(name, hours);
}

class _CourseTile extends StatelessWidget {
  final Course course;
  final CourseStatus status;
  final VoidCallback onTap;

  const _CourseTile({
    required this.course,
    required this.status,
    required this.onTap,
  });

  (String, Color) get _badge {
    switch (status) {
      case CourseStatus.running:
        return ('جارية', AppColors.green);
      case CourseStatus.upcoming:
        return ('قادمة', AppColors.cyan);
      case CourseStatus.finished:
        return ('منتهية', AppColors.amber);
      case CourseStatus.unscheduled:
        return ('غير مجدولة', Colors.blueGrey);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (label, color) = _badge;
    return AppCard(
      onTap: onTap,
      child: Row(
        children: <Widget>[
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: AppColors.gradient,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              '${course.idx}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  course.name,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  '${fmtDate(course.startDate)}  ←  ${fmtDate(course.endDate)}',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
                Text(
                  [
                    if (course.hours > 0) '${course.hours} ساعة',
                    course.lectures > 0
                        ? '${course.lectures} محاضرة'
                        : 'عدد المحاضرات غير محدد',
                  ].join(' · '),
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Pill(label, color: color),
        ],
      ),
    );
  }
}

Future<void> showCourseSheet(BuildContext context, Course course) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _CourseSheet(course: course),
  );
}

class _CourseSheet extends StatefulWidget {
  final Course course;
  const _CourseSheet({required this.course});

  @override
  State<_CourseSheet> createState() => _CourseSheetState();
}

class _CourseSheetState extends State<_CourseSheet> {
  late final TextEditingController _name;
  late final TextEditingController _lectures;
  late final TextEditingController _hours;
  DateTime? _start;
  DateTime? _end;
  bool _endManual = false;
  bool _lecturesManual = false;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final c = widget.course;
    _name = TextEditingController(text: c.name);
    _lectures = TextEditingController(text: c.lectures > 0 ? '${c.lectures}' : '');
    _hours = TextEditingController(text: c.hours > 0 ? '${c.hours}' : '');
    _start = c.startDate == null ? null : DateTime.tryParse(c.startDate!);
    _end = c.endDate == null ? null : DateTime.tryParse(c.endDate!);
    _endManual = !c.autoEnd && c.endDate != null;
    _lecturesManual = !c.autoLectures && c.lectures > 0;
  }

  /// يعيد حساب المحاضرات والنهاية تلقائياً ما لم يُدخلها المستخدم يدوياً.
  void _recompute() {
    final hpd = AppScope.read(context).hoursPerDay;
    if (!_lecturesManual) {
      final h = int.tryParse(toWesternDigits(_hours.text.trim())) ?? 0;
      final n = lecturesFor(h, hpd);
      _lectures.text = n > 0 ? '$n' : '';
    }
    if (!_endManual) {
      final n = int.tryParse(toWesternDigits(_lectures.text.trim())) ?? 0;
      _end = (_start != null && n > 0) ? endForLectures(_start!, n) : null;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _lectures.dispose();
    _hours.dispose();
    super.dispose();
  }

  Future<void> _pick(bool isStart) async {
    final initial = (isStart ? _start : _end) ?? _start ?? DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2045),
    );
    if (d == null) return;
    setState(() {
      if (isStart) {
        _start = d;
        _recompute();
      } else {
        _end = d;
        _endManual = true;
      }
    });
  }

  Future<void> _save() async {
    final app = AppScope.read(context);
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'اكتب اسم الدورة');
      return;
    }
    if (_start != null && _end != null && _end!.isBefore(_start!)) {
      setState(() => _error = 'تاريخ النهاية قبل تاريخ البداية');
      return;
    }
    final lecturesText = toWesternDigits(_lectures.text.trim());
    final lectures = lecturesText.isEmpty ? 0 : int.tryParse(lecturesText);
    if (lectures == null || lectures < 0) {
      setState(() => _error = 'عدد المحاضرات غير صحيح');
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await app.saveCourse(
        id: widget.course.id,
        name: name,
        startDate: _start == null ? null : isoDate(_start!),
        endDate: (_end == null || !_endManual) ? null : isoDate(_end!),
        lectures: _lecturesManual ? lectures : 0,
        hours: int.tryParse(toWesternDigits(_hours.text.trim())) ?? 0,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'تعذّر الحفظ: $e';
        });
      }
    }
  }

  Future<void> _delete() async {
    final app = AppScope.read(context);
    final ok = await confirmDialog(
      context,
      title: 'حذف',
      message:
          'سيتم حذف «${widget.course.name}» مع حضورها ودرجاتها واختباراتها. لا يمكن التراجع.',
      confirmText: 'حذف',
      danger: true,
    );
    if (!ok) return;
    await app.deleteCourse(widget.course.id);
    if (mounted) Navigator.pop(context);
  }

  Widget _dateButton(String label, DateTime? value, bool isStart) {
    return Expanded(
      child: OutlinedButton.icon(
        onPressed: () => _pick(isStart),
        icon: const Icon(Icons.event_outlined, size: 18),
        label: Text(
          value == null ? label : fmtDate(isoDate(value)),
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'الدورة ${widget.course.idx}',
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                decoration:
                    fieldDecoration('اسم الدورة', icon: Icons.menu_book_outlined),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  _dateButton('تاريخ البداية', _start, true),
                  const SizedBox(width: 10),
                  _dateButton('تاريخ النهاية', _end, false),
                ],
              ),
              if (_start != null || _end != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () => setState(() {
                      _start = null;
                      _end = null;
                      _endManual = false;
                    }),
                    child: const Text('مسح التواريخ'),
                  ),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: _lectures,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {
                  _lecturesManual = _lectures.text.trim().isNotEmpty;
                  _recompute();
                }),
                decoration: fieldDecoration('عدد المحاضرات',
                    icon: Icons.event_note_outlined),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _hours,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(_recompute),
                decoration: fieldDecoration('عدد الساعات التدريبية',
                    icon: Icons.schedule_outlined),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: <Widget>[
                  Expanded(
                    child: Text(
                      'الحساب التلقائي: ${fmtHpd(AppScope.read(context).hoursPerDay)} يومياً، والجمعة عطلة'
                      '${(_endManual || _lecturesManual) ? ' (يوجد تعديل يدوي)' : ''}',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  if (_endManual || _lecturesManual)
                    TextButton(
                      onPressed: () => setState(() {
                        _endManual = false;
                        _lecturesManual = false;
                        _recompute();
                      }),
                      child: const Text('حساب تلقائي'),
                    ),
                ]),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 10),
                Text(_error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.check),
                label: const Text('حفظ'),
              ),
              TextButton.icon(
                onPressed: _saving ? null : _delete,
                icon: const Icon(Icons.delete_outline, color: AppColors.red),
                label: const Text('حذف',
                    style: TextStyle(color: AppColors.red)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String fmtHpd(double v) {
  final t = v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
  return v == 2 ? 'ساعتان' : '$t ساعة';
}
