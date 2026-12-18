import '../core/platform.dart';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/adaptive.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/exam_logic.dart';
import '../core/exam_models.dart';
import '../core/exam_pdf.dart';
import '../core/export_utils.dart';
import '../core/models.dart';
import '../core/student_documents.dart'
    show buildExamResultsSheet, ExamSheetRow;
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';
import 'grades_screen.dart' show GradeBand, defaultGradeBands;
import 'questions_screen.dart' show qTypeColor;
import 'result_page.dart';
import 'scan_screen.dart';

/// تفاصيل اختبار: أوراق PDF، ملف HTML، المسح، ونتائج الطلاب.
class ExamDetailScreen extends StatefulWidget {
  final int examId;
  const ExamDetailScreen({super.key, required this.examId});

  @override
  State<ExamDetailScreen> createState() => _ExamDetailScreenState();
}

class _ExamDetailScreenState extends State<ExamDetailScreen> {
  Exam? _exam;
  List<Student> _students = <Student>[];
  Map<int, ExamResult> _results = <int, ExamResult>{};
  String _courseName = '';
  bool _loading = true;
  bool _busy = false;
  int _seenVersion = -1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final db = AppDb.instance;
      final e = await db.examById(widget.examId);
      if (e == null) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      final cid = await db.cohortIdOfCourse(e.courseId);
      final students = cid == null ? <Student>[] : await db.students(cid);
      final res = await db.examResults(widget.examId);
      var cname = 'الدورة';
      if (mounted) {
        for (final c in AppScope.read(context).courses) {
          if (c.id == e.courseId) cname = c.name;
        }
      }
      if (!mounted) return;
      setState(() {
        _exam = e;
        _students = students;
        _results = <int, ExamResult>{for (final r in res) r.studentId: r};
        _courseName = cname;
        _loading = false;
      });
    } catch (err) {
      if (mounted) {
        setState(() => _loading = false);
        showSnack(context, 'تعذّر تحميل الاختبار: $err');
      }
    }
  }

  // ---------------- التصدير ----------------

  Future<void> _chooseOutput({
    required String title,
    VoidCallback? onPrint,
    required VoidCallback onShare,
    String shareLabel = 'مشاركة / حفظ الملف',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            if (onPrint != null)
              ListTile(
                leading: const Icon(Icons.print_rounded),
                title: const Text('عرض وطباعة'),
                subtitle: const Text('معاينة ثم طباعة أو حفظ PDF'),
                onTap: () {
                  Navigator.pop(ctx);
                  onPrint();
                },
              ),
            ListTile(
              leading: const Icon(Icons.share_rounded),
              title: Text(shareLabel),
              subtitle: const Text('واتساب أو أي تطبيق آخر'),
              onTap: () {
                Navigator.pop(ctx);
                onShare();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// ينفّذ المهمة مع مؤشر انتظار؛ يرجع true عند النجاح.
  Future<bool> _guard(Future<void> Function() job) async {
    setState(() => _busy = true);
    var ok = true;
    try {
      await job();
    } catch (e) {
      ok = false;
      if (mounted) showSnack(context, 'تعذّر إنشاء الملف: $e');
    }
    if (mounted) setState(() => _busy = false);
    return ok;
  }

  List<GradeBand> _bandsFor(AppState app) {
    try {
      final raw = jsonDecode(app.settings['grade_scale'] ?? '');
      if (raw is List) {
        final list = raw
            .whereType<Map>()
            .map((e) => GradeBand('${e['label']}', (e['min'] as num).toDouble()))
            .toList();
        if (list.length == 5) return list;
      }
    } catch (_) {}
    return defaultGradeBands;
  }

  Future<void> _resultsSheet() async {
    final e = _exam;
    if (e == null) return;
    final app = AppScope.read(context);
    final bands = _bandsFor(app);
    Uint8List bytes = Uint8List(0);
    final ok = await _guard(() async {
      bytes = await buildExamResultsSheet(
        institute: app.instituteName,
        examTitle: e.title,
        courseName: _courseName,
        cohortName: app.currentCohort?.name ?? '',
        date: e.date,
        total: e.total,
        showVariant: e.shuffleB,
        rows: <ExamSheetRow>[
          for (final s in _students)
            ExamSheetRow(
              number: s.number,
              name: s.name,
              variant: _results[s.id]?.variant ?? '',
              score: _results[s.id]?.score,
              essayPending: _results[s.id]?.essayPending ?? false,
            ),
        ],
        rating: (p) {
          for (final b in bands) {
            if (p >= b.min) return b.label;
          }
          return bands.isEmpty ? '' : bands.last.label;
        },
      );
    });
    if (!ok || !mounted) return;
    final name = 'results_${e.code}.pdf';
    await _chooseOutput(
      title: 'كشف نتائج ${e.title}',
      onPrint: () => printPdfBytes(bytes, name),
      onShare: () => shareBytes(bytes, name, 'application/pdf',
          text: 'كشف نتائج ${e.title} — $_courseName'),
    );
  }

  Future<void> _pdf(String variant, {required bool key}) async {
    final e = _exam;
    if (e == null) return;
    final app = AppScope.read(context);
    final inst = app.instituteName;
    final logoPath = app.instituteLogoPath;
    final logoBytes = logoPath != null && logoPath.isNotEmpty &&
            await File(logoPath).exists()
        ? await File(logoPath).readAsBytes()
        : null;
    Uint8List bytes = Uint8List(0);
    final ok = await _guard(() async {
      bytes = key
          ? await buildAnswerKeyPdf(
              exam: e,
              variant: variant,
              institute: inst,
              courseName: _courseName)
          : await buildExamPdf(
              exam: e,
              variant: variant,
              institute: inst,
              courseName: _courseName,
              logoBytes: logoBytes,
              trainer: (app.currentCohort?.trainer.isNotEmpty ?? false)
                  ? app.currentCohort!.trainer
                  : (app.settings['trainer_name'] ?? ''),
              department: (app.currentCohort?.department.isNotEmpty ?? false)
                  ? app.currentCohort!.department
                  : (app.settings['exam_department'] ?? ''),
              entity: app.settings['exam_entity'] ?? '',
              city: app.settings['exam_city'] ?? 'زبيد',
              level: app.settings['exam_level'] ?? '',
              term: app.settings['exam_term'] ?? 'الفصل الدراسي الأول ١٤٤٨هـ');
    });
    if (!ok || !mounted) return;
    final name = '${key ? 'key' : 'exam'}_${e.code}_$variant.pdf';
    await _chooseOutput(
      title: key ? 'نموذج الإجابة — $variant' : 'ورقة الاختبار — $variant',
      onPrint: () => printPdfBytes(bytes, name),
      onShare: () => shareBytes(
        bytes,
        name,
        'application/pdf',
        text: '${e.title} — $_courseName',
      ),
    );
  }

  Future<void> _html(String variant) async {
    final e = _exam;
    if (e == null) return;
    final inst = AppScope.read(context).instituteName;
    await _guard(() async {
      final tpl = await rootBundle.loadString('assets/exam_template.html');
      final html = renderExamHtml(
        template: tpl,
        exam: e,
        variant: variant,
        institute: inst,
        courseName: _courseName,
      );
      await shareBytes(
        Uint8List.fromList(utf8.encode(html)),
        'exam_${e.code}_$variant.html',
        'text/html',
        text: 'اختبار: ${e.title} — افتح الملف بالمتصفح وحلّ الأسئلة ثم اعرض الرمز على المدرس.',
      );
    });
  }

  // ---------------- النتائج ----------------

  Future<void> _openResult(Student s) async {
    final e = _exam;
    if (e == null) return;
    final r = _results[s.id];
    if (r == null) {
      final v = await askScoreDialog(
        context,
        title: 'درجة ${s.name}',
        max: e.total,
      );
      if (v == null) return;
      await AppDb.instance.saveExamResult(
        ExamResult(
          examId: e.id!,
          studentId: s.id!,
          variant: '-',
          score: v,
          manual: true,
          scannedAt: DateTime.now().toIso8601String(),
        ),
      );
      if (!mounted) return;
      AppScope.read(context).bump();
      await _load();
      return;
    }
    await Navigator.push<bool>(
      context,
      AppRoute<bool>(
        builder: (_) => ExamResultPage(exam: e, student: s),
      ),
    );
    await _load();
  }

  Future<void> _scan() async {
    await Navigator.push<void>(
      context,
      AppRoute<void>(builder: (_) => const ScanScreen()),
    );
    await _load();
  }

  Future<void> _delete() async {
    final e = _exam;
    if (e == null) return;
    final ok = await confirmDialog(
      context,
      title: 'حذف الاختبار',
      message: 'سيُحذف الاختبار وكل نتائج الطلاب المرتبطة به. لا يمكن التراجع.',
      confirmText: 'حذف',
      danger: true,
    );
    if (!ok) return;
    await AppDb.instance.deleteExam(e.id!);
    if (!mounted) return;
    AppScope.read(context).bump();
    Navigator.pop(context);
  }

  // ---------------- البناء ----------------

  Widget _actionTile(IconData icon, String label, Color color, VoidCallback onTap) {
    return Expanded(
      child: AppCard(
        onTap: _busy ? null : onTap,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        child: Column(
          children: <Widget>[
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 6),
            Text(label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }

  Widget _stats(Exam e) {
    final scores = _results.values.map((r) => r.score).toList();
    final avg = scores.isEmpty
        ? '—'
        : fmtNum(scores.reduce((a, b) => a + b) / scores.length);
    final hi = scores.isEmpty ? '—' : fmtNum(scores.reduce((a, b) => a > b ? a : b));
    final lo = scores.isEmpty ? '—' : fmtNum(scores.reduce((a, b) => a < b ? a : b));
    Widget cell(String label, String v, Color c) => Expanded(
          child: AppCard(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            child: Column(
              children: <Widget>[
                Text(v,
                    style: TextStyle(
                        fontSize: 19, fontWeight: FontWeight.w800, color: c)),
                Text(label, style: const TextStyle(fontSize: 11)),
              ],
            ),
          ),
        );
    return Row(
      children: <Widget>[
        cell('صُحّح', '${_results.length}/${_students.length}', AppColors.primary),
        const SizedBox(width: 8),
        cell('المتوسط', avg, AppColors.cyan),
        const SizedBox(width: 8),
        cell('الأعلى', hi, AppColors.green),
        const SizedBox(width: 8),
        cell('الأدنى', lo, AppColors.red),
      ],
    );
  }

  Widget _studentRow(Student s, Exam e) {
    final r = _results[s.id];
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        onTap: () => _openResult(s),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: <Widget>[
            CircleAvatar(
              radius: 18,
              backgroundColor: AppColors.primary.withValues(alpha: 0.12),
              child: Text('${s.number}',
                  style: const TextStyle(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (r != null && r.essayPending)
                    const Text('مقالي بانتظار التصحيح',
                        style: TextStyle(fontSize: 11, color: AppColors.amber))
                  else if (r != null && r.manual)
                    Text('درجة يدوية',
                        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant))
                  else if (r == null)
                    Text('لم يُصحَّح بعد — اضغط لإدخال الدرجة يدوياً',
                        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
            if (r != null)
              Pill('${fmtNum(r.score)} / ${fmtNum(e.total)}',
                  color: r.score >= e.total / 2 ? AppColors.green : AppColors.red)
            else
              Icon(Icons.edit_note_rounded, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // نعيد التحميل عند تغيّر البيانات من الماسح أو الشاشات الأخرى
    final app = AppScope.of(context);
    if (_seenVersion != app.dataVersion) {
      final first = _seenVersion == -1;
      _seenVersion = app.dataVersion;
      if (!first) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _load();
        });
      }
    }
    final e = _exam;
    return Scaffold(
      appBar: AppBar(
        title: const Text('تفاصيل الاختبار'),
        actions: <Widget>[
          if (e != null)
            IconButton(
              tooltip: 'حذف الاختبار',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _delete,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : e == null
              ? const EmptyState(
                  icon: Icons.error_outline_rounded,
                  title: 'الاختبار غير موجود',
                  message: 'ربما حُذف هذا الاختبار.',
                )
              : Stack(
                  children: <Widget>[
                    ListView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            gradient: AppColors.gradient,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(e.title,
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w800)),
                              Text(_courseName,
                                  style: const TextStyle(color: Colors.white70)),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: <Widget>[
                                  Pill(fmtDate(e.date), color: Colors.white),
                                  Pill('${e.items.length} سؤال', color: Colors.white),
                                  Pill('الدرجة ${fmtNum(e.total)}', color: Colors.white),
                                  Pill(e.duration > 0 ? '${e.duration} دقيقة' : 'بلا مؤقت',
                                      color: Colors.white),
                                  Pill('رمز ${e.code}', color: Colors.white),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: <Widget>[
                            for (final t in examTypeOrder)
                              if (e.countOf(t) > 0)
                                Pill('${t.shortLabel} ${e.countOf(t)}',
                                    color: qTypeColor(t)),
                          ],
                        ),
                        if (!isDesktop)
                        FilledButton.icon(
                          onPressed: _scan,
                          icon: const Icon(Icons.qr_code_scanner_rounded),
                          label: const Text('مسح إجابات الطلاب وتصحيحها'),
                          style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52)),
                        ),
                        for (final v in e.variants) ...<Widget>[
                          SectionTitle(e.shuffleB ? 'النموذج $v' : 'ملفات الاختبار'),
                          Row(
                            children: <Widget>[
                              _actionTile(Icons.picture_as_pdf_rounded,
                                  'ورقة الاختبار PDF', AppColors.red,
                                  () => _pdf(v, key: false)),
                              const SizedBox(width: 8),
                              _actionTile(Icons.fact_check_rounded,
                                  'نموذج الإجابة PDF', AppColors.green,
                                  () => _pdf(v, key: true)),
                              const SizedBox(width: 8),
                              _actionTile(Icons.html_rounded,
                                  'اختبار إلكتروني HTML', AppColors.primary,
                                  () => _html(v)),
                            ],
                          ),
                        ],
                        const SectionTitle('إحصائيات الاختبار'),
                        _stats(e),
                        const SectionTitle('نتائج الطلاب'),
                        OutlinedButton.icon(
                          onPressed: _results.isEmpty ? null : _resultsSheet,
                          icon: const Icon(Icons.summarize_rounded),
                          label: const Text('كشف نتائج الاختبار PDF (طباعة / مشاركة)'),
                          style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(48)),
                        ),
                        const SizedBox(height: 8),
                        if (_students.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(12),
                            child: Text('لا يوجد طلاب في هذه الدفعة.'),
                          )
                        else
                          for (final s in _students) _studentRow(s, e),
                      ],
                    ),
                    if (_busy)
                      Positioned.fill(
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: 0.25),
                          child: const Center(child: CircularProgressIndicator()),
                        ),
                      ),
                  ],
                ),
    );
  }
}
