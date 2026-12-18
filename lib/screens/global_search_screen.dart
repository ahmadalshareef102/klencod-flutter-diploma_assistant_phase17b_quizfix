import 'package:flutter/material.dart';

import '../core/adaptive.dart';
import '../core/app_state.dart';
import '../core/db.dart';
import '../core/exam_models.dart';
import '../core/global_search.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'courses_screen.dart';
import 'exam_detail_screen.dart';
import 'question_form.dart';
import 'student_form.dart';

/// المرحلة 13: بحث شامل واحد في الدفعة الحالية.
/// الضغط على نتيجة ينقل لمكانها الصحيح: بطاقة الطالب،
/// ورقة الدورة، تفاصيل الاختبار، أو نموذج تعديل السؤال.
/// في وضع عرض الطالب: لا اختبارات ولا أرقام هواتف.
class GlobalSearchScreen extends StatefulWidget {
  const GlobalSearchScreen({super.key});

  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  final TextEditingController _ctrl = TextEditingController();
  GlobalSearchIndex? _index;
  List<Exam> _exams = const <Exam>[];
  List<Question> _questions = const <Question>[];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final app = AppScope.read(context);
    final cid = app.cohortId;
    var exams = const <Exam>[];
    var questions = const <Question>[];
    if (cid != null) {
      try {
        // في وضع الطالب لا تُحمَّل الاختبارات أصلاً.
        if (!app.studentMode) exams = await AppDb.instance.exams(cid);
        questions = await AppDb.instance.questionsOfCohort(cid);
      } catch (e) {
        if (mounted) showSnack(context, 'تعذّر تحميل بيانات البحث: $e');
      }
    }
    if (!mounted) return;
    setState(() {
      _exams = exams;
      _questions = questions;
      _index = GlobalSearchIndex.build(
        students: app.students,
        courses: app.courses,
        exams: exams,
        questions: questions,
        studentMode: app.studentMode,
      );
      _loading = false;
    });
  }

  (IconData, Color) _icon(SearchKind k) {
    switch (k) {
      case SearchKind.student:
        return (Icons.person_rounded, AppColors.primary);
      case SearchKind.course:
        return (Icons.menu_book_rounded, AppColors.cyan);
      case SearchKind.exam:
        return (Icons.description_rounded, AppColors.violet);
      case SearchKind.question:
        return (Icons.quiz_rounded, AppColors.pink);
    }
  }

  Future<void> _open(SearchHit hit) async {
    final app = AppScope.read(context);
    switch (hit.kind) {
      case SearchKind.student:
        Student? student;
        for (final s in app.students) {
          if (s.id == hit.id) student = s;
        }
        if (student == null) return;
        if (app.studentMode) {
          showSnack(context, '${student.name} · رقم ${student.number}');
          return;
        }
        await showStudentForm(context, student: student);
        if (mounted) await _load();
      case SearchKind.course:
        Course? course;
        for (final c in app.courses) {
          if (c.id == hit.id) course = c;
        }
        if (course == null) return;
        await showCourseSheet(context, course);
        if (mounted) await _load();
      case SearchKind.exam:
        if (app.studentMode) return;
        await Navigator.push<void>(
          context,
          AppRoute<void>(builder: (_) => ExamDetailScreen(examId: hit.id)),
        );
        if (mounted) await _load();
      case SearchKind.question:
        Question? question;
        for (final q in _questions) {
          if (q.id == hit.id) question = q;
        }
        if (question == null || hit.courseId == null) return;
        final saved = await Navigator.push<bool>(
          context,
          AppRoute<bool>(
            builder: (_) =>
                QuestionFormPage(courseId: hit.courseId!, question: question),
          ),
        );
        if (saved == true) {
          app.bump();
          if (mounted) await _load();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final hits = _index?.search(_query) ?? const <SearchHit>[];
    final grouped = <SearchKind, List<SearchHit>>{};
    for (final h in hits) {
      grouped.putIfAbsent(h.kind, () => <SearchHit>[]).add(h);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('بحث شامل')),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _ctrl,
              autofocus: true,
              onChanged: (v) => setState(() => _query = v),
              decoration: fieldDecoration(
                app.studentMode
                    ? 'ابحث عن طالب أو دورة أو سؤال'
                    : 'ابحث عن طالب أو دورة أو اختبار أو سؤال',
                icon: Icons.search,
              ).copyWith(
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'مسح',
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () {
                          _ctrl.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _query.trim().isEmpty
                    ? EmptyState(
                        icon: Icons.search_rounded,
                        title: 'بحث في ${app.currentCohort?.name ?? 'الدفعة'}',
                        message: app.studentMode
                            ? 'اكتب اسم طالب أو رقماً أو كلمة من سؤال، وستظهر النتائج مجمعة.'
                            : 'اكتب اسم طالب أو رقم هاتف أو عنوان اختبار أو كلمة من سؤال، وستظهر النتائج مجمعة. الهمزات والأرقام العربية لا تهم.',
                      )
                    : hits.isEmpty
                        ? const EmptyState(
                            icon: Icons.search_off_rounded,
                            title: 'لا توجد نتائج',
                            message: 'جرّب كلمة أقصر أو كلمة أخرى من الاسم أو السؤال.',
                          )
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                            children: <Widget>[
                              for (final kind in SearchKind.values)
                                if (grouped[kind] != null) ...<Widget>[
                                  SectionTitle(
                                      '${kind.label} (${grouped[kind]!.length})'),
                                  for (final hit in grouped[kind]!) ...<Widget>[
                                    _HitTile(
                                      hit: hit,
                                      icon: _icon(kind).$1,
                                      color: _icon(kind).$2,
                                      onTap: () => _open(hit),
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                ],
                            ],
                          ),
          ),
        ],
      ),
    );
  }
}

class _HitTile extends StatelessWidget {
  final SearchHit hit;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _HitTile({
    required this.hit,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  hit.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
                Text(
                  hit.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_left_rounded),
        ],
      ),
    );
  }
}
