import '../core/platform.dart';
import 'package:flutter/material.dart';

import '../core/adaptive.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/exam_models.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';
import 'cohort_sheet.dart';
import 'exam_builder_screen.dart';
import 'exam_detail_screen.dart';
import 'scan_screen.dart';

/// قائمة اختبارات الدفعة الحالية.
class ExamsScreen extends StatefulWidget {
  const ExamsScreen({super.key});

  @override
  State<ExamsScreen> createState() => _ExamsScreenState();
}

class _ExamsScreenState extends State<ExamsScreen> {
  List<Exam> _exams = <Exam>[];
  Map<int, int> _counts = <int, int>{};
  String _key = '';
  bool _loaded = false;

  Future<void> _reload() async {
    final app = AppScope.read(context);
    final cid = app.cohortId;
    if (cid == null) return;
    try {
      final list = await AppDb.instance.exams(cid);
      final counts = await AppDb.instance.resultCounts(cid);
      if (mounted) {
        setState(() {
          _exams = list;
          _counts = counts;
          _loaded = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loaded = true);
        showSnack(context, 'تعذّر تحميل الاختبارات: $e');
      }
    }
  }

  Future<void> _push(Widget page) async {
    await Navigator.push<void>(
      context,
      AppRoute<void>(builder: (_) => page),
    );
    if (mounted) await _reload();
  }

  String _courseName(AppState app, int id) {
    for (final c in app.courses) {
      if (c.id == id) return c.name;
    }
    return 'دورة';
  }

  int _courseIdx(AppState app, int id) {
    for (final Course c in app.courses) {
      if (c.id == id) return c.idx;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final key = '${app.cohortId}|${app.dataVersion}';
    if (key != _key) {
      _key = key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reload();
      });
    }
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('الاختبارات'),
        actions: <Widget>[
          if (!isDesktop)
          IconButton(
            tooltip: 'مسح وتصحيح',
            icon: const Icon(Icons.qr_code_scanner_rounded),
            onPressed: () => _push(const ScanScreen()),
          ),
          const CohortChip(),
          const SizedBox(width: 12),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _push(const ExamBuilderScreen()),
        icon: const Icon(Icons.add),
        label: const Text('اختبار جديد'),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : _exams.isEmpty
              ? EmptyState(
                  icon: Icons.description_rounded,
                  title: 'لا توجد اختبارات بعد',
                  message:
                      'ولّد اختباراً من بنك أسئلة أي دورة، ثم اطبعه أو أرسله للطلاب إلكترونياً.',
                  actionLabel: 'اختبار جديد',
                  onAction: () => _push(const ExamBuilderScreen()),
                )
              : AdaptiveListView(
                  spacing: 0,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                  itemCount: _exams.length,
                  itemBuilder: (_, i) {
                    final e = _exams[i];
                    final done = _counts[e.id] ?? 0;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        onTap: () => _push(ExamDetailScreen(examId: e.id!)),
                        child: Row(
                          children: <Widget>[
                            Container(
                              width: 48,
                              height: 48,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                gradient: AppColors.gradient,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                '${_courseIdx(app, e.courseId)}',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 18),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(e.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 15)),
                                  Text(
                                    '${_courseName(app, e.courseId)} • ${fmtDate(e.date)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: cs.onSurfaceVariant),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: <Widget>[
                                      Pill('${e.items.length} سؤال',
                                          color: AppColors.primary),
                                      Pill('الدرجة ${fmtNum(e.total)}',
                                          color: AppColors.violet),
                                      Pill(
                                        'صُحّح $done/${app.students.length}',
                                        color: done == 0
                                            ? Colors.grey
                                            : AppColors.green,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_left_rounded),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
