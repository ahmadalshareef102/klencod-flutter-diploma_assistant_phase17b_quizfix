import 'package:flutter/material.dart';

import '../core/adaptive.dart';
import '../core/app_state.dart';
import '../core/db.dart';
import '../core/models.dart';
import '../core/question_intelligence.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';
import 'cohort_sheet.dart';
import 'course_picker.dart';
import 'question_form.dart';
import 'question_import_sheet.dart';

Color qTypeColor(QType t) {
  switch (t) {
    case QType.mcq:
      return AppColors.primary;
    case QType.tf:
      return AppColors.cyan;
    case QType.fill:
      return AppColors.violet;
    case QType.essay:
      return AppColors.pink;
  }
}

class QuestionsScreen extends StatefulWidget {
  const QuestionsScreen({super.key});

  @override
  State<QuestionsScreen> createState() => _QuestionsScreenState();
}

class _QuestionsScreenState extends State<QuestionsScreen> {
  int? _courseId;
  List<Question> _all = <Question>[];
  Map<int, QuestionStats> _stats = <int, QuestionStats>{};
  bool _hardestFirst = false;
  String _key = '';
  String _query = '';
  QType? _typeFilter;
  int? _diffFilter;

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
      final list = await AppDb.instance.questions(c.id);
      // الصعوبة الفعلية من نتائج اختبارات الدورة المحفوظة (المرحلة 11).
      var stats = <int, QuestionStats>{};
      try {
        final exams = await AppDb.instance.examsOfCourse(c.id);
        final results = await AppDb.instance.examResultsOfCourse(c.id);
        stats = computeQuestionStats(exams, results);
      } catch (_) {
        stats = <int, QuestionStats>{};
      }
      if (mounted) {
        setState(() {
          _all = list;
          _stats = stats;
        });
      }
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر تحميل الأسئلة: $e');
    }
  }

  Future<void> _edit(Course c, {Question? q}) async {
    final saved = await Navigator.push<bool>(
      context,
      AppRoute<bool>(
        builder: (_) => QuestionFormPage(courseId: c.id, question: q),
      ),
    );
    if (saved == true) await _reload();
  }

  Future<void> _delete(Question q) async {
    final app = AppScope.read(context);
    final ok = await confirmDialog(
      context,
      title: 'حذف السؤال',
      message: 'هل تريد حذف هذا السؤال نهائياً؟',
      confirmText: 'حذف',
      danger: true,
    );
    if (!ok) return;
    await AppDb.instance.deleteQuestion(q.id!);
    app.bump();
    await _reload();
  }

  Future<void> _import(Course c) async {
    final n = await showQuestionImport(context, c.id);
    if (n != null && n > 0) {
      await _reload();
      if (mounted) showSnack(context, 'تم استيراد $n سؤال');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final course = _resolveCourse(app);
    if (course != null) {
      final key = '${app.cohortId}|${course.id}|${app.dataVersion}';
      if (key != _key) {
        _key = key;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _reload();
        });
      }
    }

    final q = toWesternDigits(_query.trim());
    final list = _all.where((x) {
      if (_typeFilter != null && x.type != _typeFilter) return false;
      if (_diffFilter != null && x.difficulty != _diffFilter) return false;
      if (q.isEmpty) return true;
      return x.text.contains(q) || x.topic.contains(q);
    }).toList();
    if (_hardestFirst) {
      // الأصعب فعلياً أولاً (أقل نسبة إجابة صحيحة)، وغير المُختبَر أخيراً.
      list.sort((a, b) {
        final sa = _stats[a.id];
        final sb = _stats[b.id];
        if (sa == null && sb == null) return 0;
        if (sa == null) return 1;
        if (sb == null) return -1;
        return sa.correctPercent.compareTo(sb.correctPercent);
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('بنك الأسئلة'),
        actions: <Widget>[
          if (course != null)
            IconButton(
              tooltip: 'استيراد أسئلة بالجملة',
              icon: const Icon(Icons.playlist_add_rounded),
              onPressed: () => _import(course),
            ),
          const CohortChip(),
          const SizedBox(width: 12),
        ],
      ),
      floatingActionButton: course == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _edit(course),
              icon: const Icon(Icons.add),
              label: const Text('سؤال جديد'),
            ),
      body: course == null
          ? const EmptyState(
              icon: Icons.quiz_rounded,
              title: 'لا توجد دورات',
              message: 'اختر دفعة لعرض بنك أسئلتها.',
            )
          : Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: CoursePicker(
                    courses: app.courses,
                    selectedId: course.id,
                    onChanged: (c) => setState(() {
                      _courseId = c.id;
                      _typeFilter = null;
                      _diffFilter = null;
                    }),
                  ),
                ),
                if (_all.isNotEmpty) ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      onChanged: (v) => setState(() => _query = v),
                      decoration: fieldDecoration('بحث في الأسئلة أو الموضوع',
                          icon: Icons.search),
                    ),
                  ),
                  SizedBox(
                    height: 52,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      children: <Widget>[
                        _chip('الكل (${_all.length})', _typeFilter == null && _diffFilter == null,
                            () => setState(() {
                                  _typeFilter = null;
                                  _diffFilter = null;
                                })),
                        for (final t in QType.values)
                          _chip(
                            '${t.shortLabel} (${_all.where((e) => e.type == t).length})',
                            _typeFilter == t,
                            () => setState(() =>
                                _typeFilter = _typeFilter == t ? null : t),
                          ),
                        for (final d in <int>[1, 2, 3])
                          _chip(
                            difficultyLabel(d),
                            _diffFilter == d,
                            () => setState(
                                () => _diffFilter = _diffFilter == d ? null : d),
                          ),
                        _chip(
                          'الأصعب فعلياً أولاً',
                          _hardestFirst,
                          () => setState(
                              () => _hardestFirst = !_hardestFirst),
                        ),
                      ],
                    ),
                  ),
                ],
                Expanded(
                  child: _all.isEmpty
                      ? EmptyState(
                          icon: Icons.quiz_rounded,
                          title: 'لا توجد أسئلة في هذه الدورة',
                          message:
                              'أضف سؤالاً واحداً، أو الصق مجموعة أسئلة دفعة واحدة.',
                          actionLabel: 'سؤال جديد',
                          onAction: () => _edit(course),
                        )
                      : list.isEmpty
                          ? const Center(child: Text('لا توجد نتائج مطابقة'))
                          : AdaptiveListView(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 4, 16, 96),
                              itemCount: list.length,
                              spacing: 8,
                              itemBuilder: (_, i) => _QuestionTile(
                                q: list[i],
                                stats: _stats[list[i].id],
                                onEdit: () => _edit(course, q: list[i]),
                                onDelete: () => _delete(list[i]),
                              ),
                            ),
                ),
              ],
            ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: FilterChip(
          label: Text(label, style: const TextStyle(fontSize: 12)),
          selected: selected,
          onSelected: (_) => onTap(),
        ),
      );
}

class _QuestionTile extends StatelessWidget {
  final Question q;
  final QuestionStats? stats;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _QuestionTile({
    required this.q,
    this.stats,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pts = q.points == q.points.roundToDouble()
        ? '${q.points.round()}'
        : '${q.points}';
    return AppCard(
      onTap: onEdit,
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Pill(q.type.shortLabel, color: qTypeColor(q.type)),
              const SizedBox(width: 6),
              Pill(difficultyLabel(q.difficulty), color: Colors.blueGrey),
              const SizedBox(width: 6),
              Pill('$pts درجة', color: AppColors.amber),
              const Spacer(),
              PopupMenuButton<int>(
                tooltip: 'خيارات',
                onSelected: (v) => v == 0 ? onEdit() : onDelete(),
                itemBuilder: (_) => const <PopupMenuEntry<int>>[
                  PopupMenuItem<int>(value: 0, child: Text('تعديل')),
                  PopupMenuItem<int>(value: 1, child: Text('حذف')),
                ],
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: Text(
              q.text,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, height: 1.5),
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: Row(
              children: <Widget>[
                const Icon(Icons.check_circle_rounded,
                    size: 15, color: AppColors.green),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    q.answerDisplay,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ),
                if (q.topic.isNotEmpty)
                  Flexible(
                    child: Text(
                      q.topic,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: cs.outline),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: Row(
              children: <Widget>[
                Icon(
                  stats == null
                      ? Icons.hourglass_empty_rounded
                      : Icons.insights_rounded,
                  size: 15,
                  color: cs.outline,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    stats == null
                        ? 'لم يُختبر بعد'
                        : 'أُجيب عنه ${stats!.attempts} مرة • '
                            'صحيحة ${stats!.correctPercent.round()}% • '
                            'متوسط الدرجة ${stats!.averagePercent.round()}% • '
                            'صعوبة فعلية: ${difficultyLabel(stats!.actualDifficulty)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: cs.outline),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
