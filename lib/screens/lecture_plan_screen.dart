import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/exam_models.dart';
import '../core/export_utils.dart';
import '../core/lecture_plan.dart';
import '../core/models.dart';
import '../core/quiz_pdf.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';
import 'quiz_screens.dart';

/// المرحلة 15: خطة سير المحاضرات لكل دورة وكوزاتها القصيرة.

class LecturePlanScreen extends StatelessWidget {
  const LecturePlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('خطة سير المحاضرات والكوزات')),
      body: app.studentMode
          ? const EmptyState(
              icon: Icons.lock_outline,
              title: 'وضع عرض الطالب',
              message: 'خطة السير والكوزات مخفية في وضع عرض الطالب.',
            )
          : app.courses.isEmpty
              ? const EmptyState(
                  icon: Icons.menu_book_rounded,
                  title: 'لا دورات',
                  message: 'اختر دفعة فيها دورات أولاً.',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: <Widget>[
                    const Text(
                        'اختر دورة لعرض مواضيعها وسجل محاضراتها (أين بدأت وأين انتهت) '
                        'وكوزاتها القصيرة قبل كل محاضرة.'),
                    const SizedBox(height: 12),
                    for (final c in app.courses)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AppCard(
                          onTap: () => Navigator.push<void>(
                            context,
                            MaterialPageRoute<void>(
                                builder: (_) =>
                                    CoursePlanScreen(course: c)),
                          ),
                          child: Row(
                            children: <Widget>[
                              CircleAvatar(child: Text('${c.idx}')),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(c.name,
                                    style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700)),
                              ),
                              const Icon(Icons.chevron_left_rounded),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
    );
  }
}

class CoursePlanScreen extends StatefulWidget {
  final Course course;
  const CoursePlanScreen({super.key, required this.course});

  @override
  State<CoursePlanScreen> createState() => _CoursePlanScreenState();
}

class _CoursePlanScreenState extends State<CoursePlanScreen> {
  List<CourseTopic> _topics = <CourseTopic>[];
  List<LectureLog> _logs = <LectureLog>[];
  List<Exam> _quizzes = <Exam>[];
  Map<int, QuizInfo?> _quizInfos = <int, QuizInfo?>{};
  Map<int, int> _resultCounts = <int, int>{};
  List<TopicWeakness> _weakness = <TopicWeakness>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = AppDb.instance;
    final topics = await db.courseTopics(widget.course.id);
    final logs = await db.lectureLogs(widget.course.id);
    final quizzes = await db.quizzesOfCourse(widget.course.id);
    final infos = <int, QuizInfo?>{};
    final counts = <int, int>{};
    final results = <ExamResult>[];
    for (final q in quizzes) {
      infos[q.id!] = await db.quizInfo(q.id!);
      final r = await db.examResults(q.id!);
      counts[q.id!] = r.length;
      results.addAll(r);
    }
    if (!mounted) return;
    setState(() {
      _topics = topics;
      _logs = logs;
      _quizzes = quizzes;
      _quizInfos = infos;
      _resultCounts = counts;
      _weakness = weaknessByTopic(quizzes, results);
      _loading = false;
    });
  }

  LectureLog? get _lastLog => _logs.isEmpty ? null : _logs.first;

  bool get _suggestQuiz {
    final last = _lastLog;
    if (last == null || last.id == null) return false;
    return !_quizInfos.values.any((i) => i?.lectureLogId == last.id);
  }

  Future<void> _createQuiz({LectureLog? fromLog}) async {
    final log = fromLog ?? _lastLog;
    final initial = log?.topicsIn(_topics) ?? const <CourseTopic>[];
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => QuizCreateScreen(
          course: widget.course,
          initialTopics: initial,
          lectureLogId: log?.id,
        ),
      ),
    );
    if (done == true || mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (app.studentMode) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.course.name)),
        body: const EmptyState(
          icon: Icons.lock_outline,
          title: 'وضع عرض الطالب',
          message: 'خطة السير والكوزات مخفية في وضع عرض الطالب.',
        ),
      );
    }
    final progress = planProgress(_topics);
    return Scaffold(
      appBar: AppBar(title: Text('خطة سير — ${widget.course.name}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: <Widget>[
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            const Expanded(
                              child: Text('تقدم الدورة',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700)),
                            ),
                            Text('${(progress * 100).round()}%',
                                style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                            value: progress, minHeight: 10),
                        const SizedBox(height: 8),
                        Text(_topics.isEmpty
                            ? 'أضف مواضيع الدورة بنفسك بالترتيب الذي ستدرّسه.'
                            : '${_topics.where((t) => t.status == TopicStatus.done).length} مكتمل، '
                                '${_topics.where((t) => t.status == TopicStatus.inProgress).length} جارٍ، '
                                'من ${_topics.length} موضوعاً.'),
                      ],
                    ),
                  ),
                  if (_suggestQuiz) ...<Widget>[
                    const SizedBox(height: 12),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Text('اقتراح قبل المحاضرة القادمة',
                              style: TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text(
                              'سجّلت محاضرة ${fmtDate(_lastLog!.date)} ولم تنشئ كوزاً عنها بعد. '
                              'جهّز كوزاً قصيراً عن مواضيعها يبدأ به الطلاب المحاضرة القادمة.'),
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            onPressed: () => _createQuiz(fromLog: _lastLog),
                            icon: const Icon(Icons.quiz_rounded),
                            label: const Text('إنشاء كوز عن المحاضرة السابقة'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SectionTitle('مواضيع الدورة'),
                  if (_topics.isEmpty)
                    const Text(
                        'لا مواضيع بعد. المواضيع اختيارية وتضعها بنفسك، '
                        'ويُفضّل أن تطابق حقل «الموضوع» في بنك الأسئلة حتى يُختار الكوز منها تلقائياً.'),
                  for (var i = 0; i < _topics.length; i++) _topicTile(i),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _addTopic,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('إضافة موضوع'),
                  ),
                  const SectionTitle('سجل المحاضرات'),
                  if (_logs.isEmpty)
                    const Text(
                        'لا محاضرات مسجلة. بعد كل محاضرة سجّل من أي موضوع بدأت وعند أي موضوع انتهت.'),
                  for (final log in _logs) _logTile(log),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => _editLog(null),
                    icon: const Icon(Icons.event_note_rounded),
                    label: const Text('تسجيل محاضرة'),
                  ),
                  const SectionTitle('الكوزات القصيرة'),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => _createQuiz(),
                          icon: const Icon(Icons.quiz_rounded),
                          label: const Text('كوز جديد'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            await Navigator.push<void>(
                              context,
                              MaterialPageRoute<void>(
                                  builder: (_) => QuizScanScreen(
                                      course: widget.course)),
                            );
                            if (mounted) await _load();
                          },
                          icon: const Icon(Icons.photo_camera_rounded),
                          label: const Text('تصحيح بالتصوير'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_quizzes.isEmpty)
                    const Text(
                        'لا كوزات بعد. الكوز أسئلة صح/خطأ واختيار من بنك الدورة، '
                        'ورقة لكل طالب (4 في A4) بباركود وفقاعات تظليل.'),
                  for (final q in _quizzes) _quizTile(q),
                  if (_weakness.isNotEmpty) ...<Widget>[
                    const SectionTitle('نقاط الضعف حسب الموضوع'),
                    const Text(
                        'من نتائج الكوزات المصححة، الأضعف أولاً. راجع الموضوع الأضعف في بداية المحاضرة القادمة.'),
                    const SizedBox(height: 8),
                    for (final w in _weakness)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: AppCard(
                          child: Row(
                            children: <Widget>[
                              Expanded(child: Text(w.topic)),
                              Text('${w.correct}/${w.total}'),
                              const SizedBox(width: 12),
                              SizedBox(
                                width: 90,
                                child: LinearProgressIndicator(
                                  value: w.total == 0
                                      ? 0
                                      : w.correct / w.total,
                                  minHeight: 8,
                                  color: w.pct < 50
                                      ? Theme.of(context).colorScheme.error
                                      : w.pct < 75
                                          ? AppColors.amber
                                          : AppColors.green,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text('${w.pct.round()}%'),
                            ],
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _topicTile(int i) {
    final t = _topics[i];
    final (icon, color) = switch (t.status) {
      TopicStatus.done => (Icons.check_circle_rounded, AppColors.green),
      TopicStatus.inProgress => (Icons.play_circle_rounded, AppColors.amber),
      TopicStatus.notStarted => (Icons.circle_outlined, Colors.blueGrey),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: <Widget>[
            IconButton(
              tooltip: 'تغيير الحالة: ${t.status.label}',
              onPressed: () async {
                await AppDb.instance
                    .updateCourseTopic(t.copyWith(status: t.status.next));
                await _load();
              },
              icon: Icon(icon, color: color),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('${i + 1}. ${t.title}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(t.status.label,
                      style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
            IconButton(
              tooltip: 'لأعلى',
              onPressed: i == 0 ? null : () => _moveTopic(i, -1),
              icon: const Icon(Icons.arrow_upward_rounded, size: 19),
            ),
            IconButton(
              tooltip: 'لأسفل',
              onPressed:
                  i == _topics.length - 1 ? null : () => _moveTopic(i, 1),
              icon: const Icon(Icons.arrow_downward_rounded, size: 19),
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'edit') {
                  final name = await askText(context,
                      title: 'تعديل الموضوع',
                      label: 'الموضوع',
                      initial: t.title,
                      confirmText: 'حفظ');
                  if (name != null && name.trim().isNotEmpty) {
                    await AppDb.instance
                        .updateCourseTopic(t.copyWith(title: name.trim()));
                    await _load();
                  }
                } else if (v == 'delete') {
                  final ok = await confirmDialog(context,
                      title: 'حذف الموضوع؟',
                      message:
                          'سيُحذف «${t.title}» من الخطة. سجلات المحاضرات والكوزات السابقة تبقى، وقد يفقد بعضها ربطه بهذا الموضوع.');
                  if (ok) {
                    await AppDb.instance.deleteCourseTopic(t.id!);
                    await _load();
                  }
                }
              },
              itemBuilder: (_) => const <PopupMenuEntry<String>>[
                PopupMenuItem<String>(value: 'edit', child: Text('تعديل')),
                PopupMenuItem<String>(value: 'delete', child: Text('حذف')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _moveTopic(int i, int delta) async {
    final list = List<CourseTopic>.of(_topics);
    final t = list.removeAt(i);
    list.insert(i + delta, t);
    await AppDb.instance.reorderCourseTopics(list);
    await _load();
  }

  Future<void> _addTopic() async {
    final name = await askText(context,
        title: 'موضوع جديد',
        label: 'عنوان الموضوع (كما في بنك الأسئلة إن أمكن)',
        confirmText: 'إضافة');
    if (name == null || name.trim().isEmpty) return;
    await AppDb.instance.addCourseTopic(widget.course.id, name.trim());
    await _load();
  }

  String _topicTitle(int? id) {
    for (final t in _topics) {
      if (t.id == id) return t.title;
    }
    return '—';
  }

  Widget _logTile(LectureLog log) {
    final range = log.fromTopicId == null && log.toTopicId == null
        ? 'بدون مواضيع محددة'
        : 'من «${_topicTitle(log.fromTopicId)}» إلى «${_topicTitle(log.toTopicId)}»';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('محاضرة ${fmtDate(log.date)}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(range),
                  if (log.note.isNotEmpty) Text(log.note),
                ],
              ),
            ),
            IconButton(
              tooltip: 'كوز عن هذه المحاضرة',
              onPressed: () => _createQuiz(fromLog: log),
              icon: const Icon(Icons.quiz_rounded),
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'edit') {
                  await _editLog(log);
                } else if (v == 'delete') {
                  final ok = await confirmDialog(context,
                      title: 'حذف سجل المحاضرة؟',
                      message: 'سيُحذف سجل محاضرة ${fmtDate(log.date)} فقط.');
                  if (ok) {
                    await AppDb.instance.deleteLectureLog(log.id!);
                    await _load();
                  }
                }
              },
              itemBuilder: (_) => const <PopupMenuEntry<String>>[
                PopupMenuItem<String>(value: 'edit', child: Text('تعديل')),
                PopupMenuItem<String>(value: 'delete', child: Text('حذف')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editLog(LectureLog? existing) async {
    var date = existing == null
        ? DateTime.now()
        : DateTime.tryParse(existing.date) ?? DateTime.now();
    int? fromId = existing?.fromTopicId ??
        (_topics.isNotEmpty ? _topics.first.id : null);
    int? toId = existing?.toTopicId ?? fromId;
    final note = TextEditingController(text: existing?.note ?? '');
    var updateStatuses = existing == null;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'تسجيل محاضرة' : 'تعديل محاضرة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: date,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) setLocal(() => date = picked);
                  },
                  icon: const Icon(Icons.calendar_month_rounded),
                  label: Text('التاريخ: ${fmtDate(isoDate(date))}'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int?>(
                  value: fromId,
                  decoration: fieldDecoration('بدأت من موضوع'),
                  items: <DropdownMenuItem<int?>>[
                    const DropdownMenuItem<int?>(
                        value: null, child: Text('بدون تحديد')),
                    for (final t in _topics)
                      DropdownMenuItem<int?>(
                          value: t.id, child: Text(t.title)),
                  ],
                  onChanged: (v) => setLocal(() => fromId = v),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int?>(
                  value: toId,
                  decoration: fieldDecoration('انتهت عند موضوع'),
                  items: <DropdownMenuItem<int?>>[
                    const DropdownMenuItem<int?>(
                        value: null, child: Text('بدون تحديد')),
                    for (final t in _topics)
                      DropdownMenuItem<int?>(
                          value: t.id, child: Text(t.title)),
                  ],
                  onChanged: (v) => setLocal(() => toId = v),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: note,
                  maxLines: 2,
                  decoration: fieldDecoration('ملاحظة (اختيارية)'),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: updateStatuses,
                  onChanged: (v) =>
                      setLocal(() => updateStatuses = v ?? false),
                  title: const Text(
                      'تحديث حالات المواضيع: ما قبل الأخير مكتمل والأخير جارٍ'),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final log = LectureLog(
      id: existing?.id,
      courseId: widget.course.id,
      date: isoDate(date),
      fromTopicId: fromId,
      toTopicId: toId,
      note: note.text.trim(),
      createdAt: existing?.createdAt ?? DateTime.now().toIso8601String(),
    );
    if (existing == null) {
      await AppDb.instance.addLectureLog(log);
    } else {
      await AppDb.instance.updateLectureLog(log);
    }
    if (updateStatuses) {
      final inRange = log.topicsIn(_topics);
      for (var i = 0; i < inRange.length; i++) {
        final status = i == inRange.length - 1
            ? TopicStatus.inProgress
            : TopicStatus.done;
        if (inRange[i].status != status) {
          await AppDb.instance
              .updateCourseTopic(inRange[i].copyWith(status: status));
        }
      }
    }
    if (mounted) AppScope.read(context).bump();
    await _load();
  }

  Widget _quizTile(Exam q) {
    final info = _quizInfos[q.id];
    final count = _resultCounts[q.id] ?? 0;
    final total = AppScope.read(context).students.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        onTap: () => _quizSheet(q),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(q.title,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                      '${fmtDate(q.date)} · ${q.items.length} أسئلة · '
                      'صُحّح $count من $total'
                      '${info != null && info.topicTitles.isNotEmpty ? '\nالمواضيع: ${info.topicTitles}' : ''}'),
                ],
              ),
            ),
            const Icon(Icons.chevron_left_rounded),
          ],
        ),
      ),
    );
  }

  Future<void> _quizSheet(Exam quiz) async {
    final app = AppScope.read(context);
    final results = await AppDb.instance.examResults(quiz.id!);
    if (!mounted) return;
    final byStudent = <int, ExamResult>{
      for (final r in results) r.studentId: r
    };
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(quiz.title,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w700)),
                Text(
                    '${quiz.items.length} أسئلة · الدرجة من ${fmtNum(quiz.total)} · '
                    'صُحّح ${results.length} من ${app.students.length}'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    FilledButton.icon(
                      onPressed: () =>
                          printQuizSheets(context, widget.course, quiz),
                      icon: const Icon(Icons.print_rounded),
                      label: const Text('طباعة الأوراق'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () =>
                          shareQuizSheets(context, widget.course, quiz),
                      icon: const Icon(Icons.share_rounded),
                      label: const Text('مشاركة PDF'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await Navigator.push<void>(
                          context,
                          MaterialPageRoute<void>(
                              builder: (_) => QuizScanScreen(
                                  course: widget.course, exam: quiz)),
                        );
                        if (mounted) await _load();
                      },
                      icon: const Icon(Icons.photo_camera_rounded),
                      label: const Text('تصحيح بالتصوير'),
                    ),
                  ],
                ),
                const SectionTitle('الطلاب والدرجات'),
                for (final s in app.students)
                  ListTile(
                    dense: true,
                    title: Text('${s.number}. ${s.name}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(byStudent[s.id] == null
                            ? 'لم يُصحَّح'
                            : '${fmtNum(byStudent[s.id]!.score)} / ${fmtNum(quiz.total)}'),
                        IconButton(
                          tooltip: 'إعادة طباعة ورقته (غائب)',
                          icon: const Icon(Icons.print_outlined),
                          onPressed: () async {
                            final bytes = await buildQuizSheetSinglePdf(
                              institute: app.instituteName,
                              courseName: widget.course.name,
                              exam: quiz,
                              student: s,
                            );
                            await printPdfBytes(
                                bytes, 'كوز-${s.name}.pdf');
                          },
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () async {
                    final ok = await confirmDialog(context,
                        title: 'حذف الكوز؟',
                        message:
                            'سيُحذف «${quiz.title}» ونتائجه المصححة كلها.');
                    if (!ok) return;
                    await AppDb.instance.deleteExam(quiz.id!);
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _load();
                  },
                  icon: Icon(Icons.delete_outline,
                      color: Theme.of(context).colorScheme.error),
                  label: const Text('حذف الكوز ونتائجه'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
