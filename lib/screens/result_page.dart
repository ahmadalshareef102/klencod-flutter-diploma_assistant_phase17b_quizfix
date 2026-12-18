import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/exam_logic.dart';
import '../core/exam_review.dart';
import '../core/export_utils.dart';
import '../core/exam_models.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';
import 'questions_screen.dart' show qTypeColor;

/// نافذة إدخال درجة؛ ترجع القيمة أو null عند الإلغاء.
Future<double?> askScoreDialog(
  BuildContext context, {
  required String title,
  required double max,
  double? initial,
}) {
  return showDialog<double>(
    context: context,
    builder: (ctx) => _ScoreDialog(title: title, max: max, initial: initial),
  );
}

class _ScoreDialog extends StatefulWidget {
  final String title;
  final double max;
  final double? initial;
  const _ScoreDialog({required this.title, required this.max, this.initial});

  @override
  State<_ScoreDialog> createState() => _ScoreDialogState();
}

class _ScoreDialogState extends State<_ScoreDialog> {
  late final TextEditingController _c = TextEditingController(
      text: widget.initial == null ? '' : fmtNum(widget.initial!));
  String? _err;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final v = parseNumber(_c.text);
    if (v == null || v < 0 || v > widget.max) {
      setState(() => _err = 'أدخل رقماً من 0 إلى ${fmtNum(widget.max)}');
      return;
    }
    Navigator.pop(context, (v * 100).round() / 100);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _c,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: fieldDecoration('الدرجة (من ${fmtNum(widget.max)})')
            .copyWith(errorText: _err),
        onSubmitted: (_) => _submit(),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(onPressed: _submit, child: const Text('حفظ')),
      ],
    );
  }
}

/// يحوّل نصاً (قد يحوي أرقاماً عربية أو فاصلة عربية) إلى رقم.
double? parseNumber(String s) {
  final t = toWesternDigits(s.trim()).replaceAll('٫', '.').replaceAll(',', '.');
  return double.tryParse(t);
}

/// تفاصيل نتيجة طالب: الأسئلة الصحيحة والخاطئة، وتصحيح المقالي، وتعديل الدرجة.
class ExamResultPage extends StatefulWidget {
  final Exam exam;
  final Student student;
  const ExamResultPage({super.key, required this.exam, required this.student});

  @override
  State<ExamResultPage> createState() => _ExamResultPageState();
}

class _ExamResultPageState extends State<ExamResultPage> {
  ExamResult? _res;
  bool _loading = true;
  bool _changed = false;
  final Map<String, TextEditingController> _ctl =
      <String, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final r = await AppDb.instance
        .examResult(widget.exam.id!, widget.student.id!);
    for (final c in _ctl.values) {
      c.dispose();
    }
    _ctl.clear();
    if (r != null) {
      for (final q in widget.exam.items) {
        if (q.type != QType.essay) continue;
        final k = '${q.id ?? 0}';
        final v = r.earned[k];
        _ctl[k] = TextEditingController(text: v == null ? '' : fmtNum(v));
      }
    }
    if (mounted) {
      setState(() {
        _res = r;
        _loading = false;
      });
    }
  }

  Future<void> _saveEssays() async {
    final r = _res;
    if (r == null) return;
    final earned = Map<String, double?>.of(r.earned);
    for (final q in widget.exam.items) {
      if (q.type != QType.essay) continue;
      final k = '${q.id ?? 0}';
      final txt = _ctl[k]?.text.trim() ?? '';
      if (txt.isEmpty) {
        final answered = (r.answers[k] ?? '').trim().isNotEmpty;
        earned[k] = answered ? null : 0;
        continue;
      }
      final v = parseNumber(txt);
      if (v == null || v < 0 || v > q.points) {
        showSnack(context,
            'درجة السؤال المقالي يجب أن تكون بين 0 و${fmtNum(q.points)}');
        return;
      }
      earned[k] = (v * 100).round() / 100;
    }
    final pending = earned.values.any((v) => v == null);
    final updated = ExamResult(
      id: r.id,
      examId: r.examId,
      studentId: r.studentId,
      variant: r.variant,
      answers: r.answers,
      earned: earned,
      score: sumEarned(earned),
      essayPending: pending,
      manual: false,
      seconds: r.seconds,
      scannedAt: r.scannedAt,
    );
    await AppDb.instance.saveExamResult(updated);
    _changed = true;
    if (!mounted) return;
    AppScope.read(context).bump();
    showSnack(context, 'تم حفظ درجات الأسئلة المقالية');
    await _load();
  }

  Future<void> _overrideScore() async {
    final r = _res;
    if (r == null) return;
    final v = await askScoreDialog(
      context,
      title: 'تعديل الدرجة يدوياً',
      max: widget.exam.total,
      initial: r.score,
    );
    if (v == null) return;
    final updated = ExamResult(
      id: r.id,
      examId: r.examId,
      studentId: r.studentId,
      variant: r.variant,
      answers: r.answers,
      earned: r.earned,
      score: v,
      essayPending: false,
      manual: true,
      seconds: r.seconds,
      scannedAt: r.scannedAt,
    );
    await AppDb.instance.saveExamResult(updated);
    _changed = true;
    if (!mounted) return;
    AppScope.read(context).bump();
    await _load();
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'حذف النتيجة',
      message: 'سيُحذف تصحيح ${widget.student.name} لهذا الاختبار.',
      confirmText: 'حذف',
      danger: true,
    );
    if (!ok) return;
    await AppDb.instance
        .deleteExamResult(widget.exam.id!, widget.student.id!);
    if (!mounted) return;
    AppScope.read(context).bump();
    Navigator.pop(context, true);
  }

  Color _statusColor(QStatus s) {
    switch (s) {
      case QStatus.correct:
        return AppColors.green;
      case QStatus.partial:
        return AppColors.amber;
      case QStatus.wrong:
        return AppColors.red;
      case QStatus.blank:
        return Colors.grey;
      case QStatus.pending:
        return AppColors.amber;
    }
  }

  IconData _statusIcon(QStatus s) {
    switch (s) {
      case QStatus.correct:
        return Icons.check_circle_rounded;
      case QStatus.partial:
        return Icons.timelapse_rounded;
      case QStatus.wrong:
        return Icons.cancel_rounded;
      case QStatus.blank:
        return Icons.remove_circle_outline_rounded;
      case QStatus.pending:
        return Icons.edit_note_rounded;
    }
  }

  Widget _questionCard(int n, Question q, ExamResult r) {
    final cs = Theme.of(context).colorScheme;
    final k = '${q.id ?? 0}';
    final ans = r.answers[k];
    final earned = r.earned[k];
    final st = statusOf(q, ans, earned);
    final color = _statusColor(st);
    final showCorrect = q.type != QType.essay &&
        (st == QStatus.wrong || st == QStatus.blank);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(_statusIcon(st), color: color),
                const SizedBox(width: 8),
                Text('سؤال $n',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                Pill(q.type.shortLabel, color: qTypeColor(q.type)),
                const Spacer(),
                Text(
                  q.type == QType.essay && earned == null
                      ? '— / ${fmtNum(q.points)}'
                      : '${fmtNum(earned ?? 0)} / ${fmtNum(q.points)}',
                  style: TextStyle(fontWeight: FontWeight.w700, color: color),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(q.text, style: const TextStyle(height: 1.5)),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    TextSpan(
                        text: 'إجابة الطالب: ',
                        style: TextStyle(
                            fontSize: 12, color: cs.onSurfaceVariant)),
                    TextSpan(
                        text: studentAnswerText(q, ans),
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
            if (showCorrect) ...<Widget>[
              const SizedBox(height: 6),
              Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    TextSpan(
                        text: 'الصحيحة: ',
                        style: TextStyle(
                            fontSize: 12, color: cs.onSurfaceVariant)),
                    TextSpan(
                        text: q.answerDisplay,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.green)),
                  ],
                ),
              ),
            ],
            if (q.type == QType.essay) ...<Widget>[
              const SizedBox(height: 10),
              TextField(
                controller: _ctl[k],
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: fieldDecoration(
                  'درجة هذا السؤال (من ${fmtNum(q.points)})',
                  icon: Icons.edit_rounded,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final exam = widget.exam;
    final r = _res;
    final hasEssay = exam.items.any((q) => q.type == QType.essay);
    final detailed = r != null && !r.manual && r.answers.isNotEmpty ||
        (r != null && !r.manual && r.earned.isNotEmpty);
    final pct = r == null || exam.total == 0 ? 0.0 : r.score / exam.total * 100;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.student.name),
          actions: <Widget>[
            if (r != null)
              IconButton(
                tooltip: 'حذف النتيجة',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: _delete,
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : r == null
                ? const EmptyState(
                    icon: Icons.assignment_late_outlined,
                    title: 'لا توجد نتيجة',
                    message: 'لم تُسجَّل نتيجة لهذا الطالب.',
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          gradient: AppColors.gradient,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Column(
                          children: <Widget>[
                            Text(exam.title,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Colors.white70, fontSize: 13)),
                            const SizedBox(height: 4),
                            Text(
                              '${fmtNum(r.score)} / ${fmtNum(exam.total)}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 36,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${pct.toStringAsFixed(1)}%',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 15),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              alignment: WrapAlignment.center,
                              children: <Widget>[
                                if (r.manual)
                                  const Pill('درجة يدوية', color: Colors.white),
                                if (!r.manual && exam.shuffleB)
                                  Pill('النموذج ${r.variant}',
                                      color: Colors.white),
                                if (r.essayPending)
                                  const Pill('مقالي بانتظار التصحيح',
                                      color: AppColors.amber),
                                if (r.seconds > 0)
                                  Pill('زمن الحل ${(r.seconds / 60).ceil()} د',
                                      color: Colors.white),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(children: <Widget>[
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final bytes = await buildReviewPdf(
                                institute:
                                    AppScope.read(context).instituteName,
                                exam: exam,
                                studentName: widget.student.name,
                                result: r,
                              );
                              await shareBytes(bytes,
                                  'review_${widget.student.number}.pdf',
                                  'application/pdf',
                                  text: 'مراجعة ${exam.title}');
                            },
                            icon: const Icon(Icons.picture_as_pdf_rounded),
                            label: const Text('مشاركة المراجعة PDF'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => shareBytes(
                              Uint8List.fromList(utf8.encode(buildReviewText(
                                      exam: exam,
                                      studentName: widget.student.name,
                                      result: r))),
                              'review_${widget.student.number}.txt',
                              'text/plain',
                              text: 'مراجعة ${exam.title}',
                            ),
                            icon: const Icon(Icons.text_snippet_rounded),
                            label: const Text('مشاركة نصاً'),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _overrideScore,
                        icon: const Icon(Icons.edit_rounded),
                        label: const Text('تعديل الدرجة يدوياً'),
                      ),
                      if (detailed) ...<Widget>[
                        const SectionTitle('تفاصيل الأسئلة'),
                        for (var i = 0; i < exam.items.length; i++)
                          _questionCard(i + 1, exam.items[i], r),
                        if (hasEssay)
                          FilledButton.icon(
                            onPressed: _saveEssays,
                            icon: const Icon(Icons.save_rounded),
                            label: const Text('حفظ درجات المقالي'),
                          ),
                      ] else
                        const Padding(
                          padding: EdgeInsets.only(top: 18),
                          child: Text(
                            'هذه درجة أُدخلت يدوياً بدون تفاصيل أسئلة.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                    ],
                  ),
      ),
    );
  }
}
