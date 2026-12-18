import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/exam_logic.dart';
import '../core/exam_models.dart';
import '../core/export_utils.dart';
import '../core/lecture_plan.dart';
import '../core/models.dart';
import '../core/quiz_omr.dart';
import '../core/quiz_pdf.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';

/// المرحلة 15: إنشاء كوز قصير وطباعته وتصحيحه بالتصوير.

Future<void> printQuizSheets(
    BuildContext context, Course course, Exam exam) async {
  final app = AppScope.read(context);
  if (app.students.isEmpty) {
    showSnack(context, 'لا يوجد طلاب في الدفعة لطباعة أوراقهم');
    return;
  }
  final bytes = await buildQuizSheetsPdf(
    institute: app.instituteName,
    courseName: course.name,
    exam: exam,
    students: app.students,
  );
  await printPdfBytes(bytes, 'كوز-${exam.title}.pdf');
}

Future<void> shareQuizSheets(
    BuildContext context, Course course, Exam exam) async {
  final app = AppScope.read(context);
  final bytes = await buildQuizSheetsPdf(
    institute: app.instituteName,
    courseName: course.name,
    exam: exam,
    students: app.students,
  );
  await shareBytes(bytes, 'quiz-${exam.code}.pdf', 'application/pdf',
      text: 'أوراق ${exam.title} — 4 كوزات في كل صفحة A4، قصّ على الخطوط');
}

// ---------------- إنشاء الكوز ----------------

class QuizCreateScreen extends StatefulWidget {
  final Course course;
  final List<CourseTopic> initialTopics;
  final int? lectureLogId;
  const QuizCreateScreen({
    super.key,
    required this.course,
    this.initialTopics = const <CourseTopic>[],
    this.lectureLogId,
  });

  @override
  State<QuizCreateScreen> createState() => _QuizCreateScreenState();
}

class _QuizCreateScreenState extends State<QuizCreateScreen> {
  final _title = TextEditingController();
  List<CourseTopic> _topics = <CourseTopic>[];
  final Set<int> _selectedTopics = <int>{};
  List<Question> _bank = <Question>[];
  bool _loading = true;
  bool _manual = false;
  int _count = quizMaxQuestions;
  final Set<int> _manualPicked = <int>{};
  Exam? _created;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _title.text = 'كوز قصير ${fmtDate(isoDate(DateTime.now()))}';
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = AppDb.instance;
    final topics = await db.courseTopics(widget.course.id);
    final bank = await db.questions(widget.course.id);
    if (!mounted) return;
    setState(() {
      _topics = topics;
      _bank = bank;
      _selectedTopics.addAll(widget.initialTopics
          .map((t) => t.id)
          .whereType<int>());
      _loading = false;
    });
  }

  List<String> get _selectedTitles => _topics
      .where((t) => _selectedTopics.contains(t.id))
      .map((t) => t.title)
      .toList();

  List<Question> get _pool => _bank
      .where(isQuizEligible)
      .where((q) => questionMatchesTopics(q, _selectedTitles))
      .toList();

  Future<void> _create() async {
    final List<Question> picked;
    if (_manual) {
      picked = _pool.where((q) => _manualPicked.contains(q.id)).toList();
      if (picked.isEmpty) {
        showSnack(context, 'اختر أسئلة أولاً');
        return;
      }
      if (picked.length > quizMaxQuestions) {
        showSnack(context, 'الكوز القصير $quizMaxQuestions أسئلة كحد أقصى حتى تبقى الورقة مقروءة دون تداخل');
        return;
      }
    } else {
      if (_pool.isEmpty) {
        showSnack(context,
            'لا أسئلة صح/خطأ أو اختيار مطابقة في البنك. أضف أسئلة بموضوع يطابق مواضيع المحاضرة، أو ألغِ تحديد المواضيع.');
        return;
      }
      picked = pickQuizQuestions(_pool, _count);
    }
    setState(() => _busy = true);
    try {
      final items = picked.map((q) => q.withPoints(1)).toList();
      final code =
          'QZ${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}';
      final exam = Exam(
        courseId: widget.course.id,
        title: _title.text.trim().isEmpty ? 'كوز قصير' : _title.text.trim(),
        date: isoDate(DateTime.now()),
        duration: 10,
        total: items.length.toDouble(),
        code: code,
        shuffleB: false,
        items: items,
        createdAt: DateTime.now().toIso8601String(),
      );
      final id = await AppDb.instance.insertQuiz(
        exam,
        QuizInfo(
          examId: 0,
          lectureLogId: widget.lectureLogId,
          topicIds: _selectedTopics.toList(),
          topicTitles: _selectedTitles.join('، '),
        ),
      );
      final saved = await AppDb.instance.examById(id);
      if (!mounted) return;
      setState(() {
        _created = saved;
        _busy = false;
      });
      AppScope.read(context).bump();
      // تنبيه طباعة: ورقة ربع A4 ضيقة، فالسؤال أو الخيار الطويل
      // جداً قد يُقصّ أو يزدحم رغم تصغير الخط التلقائي.
      final longOnes = picked
          .where((q) =>
              q.text.runes.length > 88 ||
              q.options.any((o) => o.runes.length > 20))
          .length;
      if (longOnes > 0) {
        showSnack(context,
            'تنبيه: $longOnes من الأسئلة طويل النص أو الخيارات لورقة ربع A4، '
            'راجع معاينة الطباعة قبل طباعة الكل، أو قصّر نصه في بنك الأسئلة.');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, 'تعذّر إنشاء الكوز: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (app.studentMode) {
      return Scaffold(
        appBar: AppBar(title: const Text('كوز قصير')),
        body: const EmptyState(
          icon: Icons.lock_outline,
          title: 'وضع عرض الطالب',
          message: 'الكوزات مخفية في وضع عرض الطالب.',
        ),
      );
    }
    final created = _created;
    return Scaffold(
      appBar: AppBar(title: Text('كوز قصير — ${widget.course.name}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : created != null
              ? _createdBody(created)
              : _formBody(),
    );
  }

  Widget _createdBody(Exam exam) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: <Widget>[
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('تم إنشاء «${exam.title}»',
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(
                  '${exam.items.length} أسئلة (صح/خطأ واختيار فقط)، درجة لكل سؤال، '
                  'وورقة لكل طالب باسمه وباركوده وترتيب مختلف للأسئلة والخيارات.'),
              const SizedBox(height: 6),
              const Text(
                  'اطبع، قصّ على الخطوط (4 كوزات في A4)، وبعد الحل صوّر ورقة كل طالب من «تصحيح بالتصوير».'),
            ],
          ),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: () => printQuizSheets(context, widget.course, exam),
          icon: const Icon(Icons.print_rounded),
          label: const Text('طباعة أوراق الكوز (4 في A4)'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => shareQuizSheets(context, widget.course, exam),
          icon: const Icon(Icons.share_rounded),
          label: const Text('مشاركة PDF الأوراق'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => Navigator.push<void>(
            context,
            MaterialPageRoute<void>(
                builder: (_) =>
                    QuizScanScreen(course: widget.course, exam: exam)),
          ),
          icon: const Icon(Icons.photo_camera_rounded),
          label: const Text('تصحيح بالتصوير'),
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('إغلاق'),
        ),
      ],
    );
  }

  Widget _formBody() {
    final pool = _pool;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: <Widget>[
        TextField(
          controller: _title,
          decoration: fieldDecoration('عنوان الكوز',
              icon: Icons.quiz_outlined),
        ),
        const SectionTitle('مواضيع المحاضرة السابقة'),
        if (_topics.isEmpty)
          const Text(
              'لا مواضيع في خطة السير بعد. سيُختار من كل أسئلة الدورة، '
              'أو أضف مواضيع من خطة سير المحاضرات أولاً.')
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final t in _topics)
                FilterChip(
                  label: Text(t.title),
                  selected: _selectedTopics.contains(t.id),
                  onSelected: (v) => setState(() {
                    if (v) {
                      _selectedTopics.add(t.id!);
                    } else {
                      _selectedTopics.remove(t.id);
                    }
                    _manualPicked.clear();
                  }),
                ),
            ],
          ),
        const SizedBox(height: 8),
        Text(
          _selectedTitles.isEmpty
              ? 'المتاح في البنك: ${pool.length} سؤال صح/خطأ واختيار من كل الدورة'
              : 'المطابق للمواضيع المختارة: ${pool.length} سؤال. '
                  'المطابقة بحقل «الموضوع» في بنك الأسئلة.',
          style: const TextStyle(fontSize: 12.5),
        ),
        const SectionTitle('طريقة الاختيار'),
        SegmentedButton<bool>(
          segments: const <ButtonSegment<bool>>[
            ButtonSegment<bool>(
                value: false,
                label: Text('عشوائي متوازن'),
                icon: Icon(Icons.shuffle_rounded)),
            ButtonSegment<bool>(
                value: true,
                label: Text('يدوي'),
                icon: Icon(Icons.checklist_rounded)),
          ],
          selected: <bool>{_manual},
          onSelectionChanged: (s) => setState(() => _manual = s.first),
        ),
        if (!_manual) ...<Widget>[
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              const Expanded(child: Text('عدد الأسئلة')),
              IconButton(
                onPressed: _count > 3
                    ? () => setState(() => _count--)
                    : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text('$_count',
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w700)),
              IconButton(
                onPressed: _count < quizMaxQuestions
                    ? () => setState(() => _count++)
                    : null,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          const Text(
              '$quizMaxQuestions كحد أقصى حتى تبقى الفقاعات والخيارات واضحة في ربع الصفحة. '
              'إن كان المتاح أقل أُخذ كله.'),
        ] else ...<Widget>[
          const SizedBox(height: 8),
          Text('اختر حتى $quizMaxQuestions أسئلة (${_manualPicked.length} مختارة)'),
          for (final q in pool)
            CheckboxListTile(
              dense: true,
              value: _manualPicked.contains(q.id),
              onChanged: (v) => setState(() {
                if (v == true) {
                  _manualPicked.add(q.id!);
                } else {
                  _manualPicked.remove(q.id);
                }
              }),
              title: Text(q.text, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                  '${q.type.shortLabel}${q.topic.isEmpty ? '' : ' · ${q.topic}'}'),
            ),
          if (pool.isEmpty)
            const Text('لا أسئلة مطابقة. ألغِ تحديد المواضيع أو أضف أسئلة للبنك.'),
        ],
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _busy ? null : _create,
          icon: const Icon(Icons.check_rounded),
          label: const Text('إنشاء الكوز'),
        ),
      ],
    );
  }
}

// ---------------- التصحيح بالتصوير ----------------

class QuizScanScreen extends StatefulWidget {
  final Course? course;
  final Exam? exam;
  const QuizScanScreen({super.key, this.course, this.exam});

  @override
  State<QuizScanScreen> createState() => _QuizScanScreenState();
}

class _QuizScanScreenState extends State<QuizScanScreen> {
  bool _busy = false;
  String? _message;
  Exam? _exam;
  Student? _student;
  List<PaperQuestion> _paper = <PaperQuestion>[];
  List<int?> _chosen = <int?>[];
  List<bool> _ambiguous = <bool>[];
  bool _fromPhoto = false;
  bool _saved = false;

  // اختيار يدوي عند فشل قراءة QR
  List<Exam> _manualQuizzes = <Exam>[];
  Exam? _manualExam;
  Student? _manualStudent;

  @override
  void initState() {
    super.initState();
    _exam = widget.exam;
    _loadManual();
  }

  Future<void> _loadManual() async {
    final app = AppScope.read(context);
    final cohortId = app.cohortId;
    if (cohortId == null) return;
    final db = AppDb.instance;
    final List<Exam> quizzes;
    if (widget.course != null) {
      quizzes = await db.quizzesOfCourse(widget.course!.id);
    } else {
      final all = await db.exams(cohortId);
      quizzes = <Exam>[];
      for (final e in all) {
        if (e.id != null && await db.quizInfo(e.id!) != null) quizzes.add(e);
      }
    }
    if (!mounted) return;
    setState(() {
      _manualQuizzes = quizzes;
      _manualExam = widget.exam ??
          (quizzes.isNotEmpty ? quizzes.first : null);
    });
  }

  Future<void> _capture(ImageSource source) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        imageQuality: 92,
        maxWidth: 2200,
      );
      if (picked == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      await _processPhoto(picked.path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = 'تعذّر فتح الكاميرا/الصورة: $e';
      });
    }
  }

  Future<void> _processPhoto(String path) async {
    final db = AppDb.instance;
    // 1) باركود الورقة يحدد الكوز والطالب
    QuizRef? ref;
    final ctrl = MobileScannerController(
      formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
    );
    try {
      final cap = await ctrl.analyzeImage(path);
      if (cap != null) {
        for (final b in cap.barcodes) {
          final raw = b.rawValue;
          if (raw == null) continue;
          ref = parseQuizPayload(raw);
          if (ref != null) break;
        }
      }
    } catch (_) {
      // نكمل للاختيار اليدوي
    } finally {
      await ctrl.dispose();
    }
    if (!mounted) return;
    if (ref == null) {
      setState(() {
        _busy = false;
        _message =
            'لم يُقرأ باركود الورقة في الصورة. قرّب الكاميرا وأضئ المكان، '
            'أو اختر الكوز والطالب يدوياً بالأسفل ثم راجع الفقاعات بلمساتك.';
      });
      return;
    }
    final exam = await db.examById(ref.examId);
    if (!mounted) return;
    if (exam == null || exam.id == null) {
      setState(() {
        _busy = false;
        _message = 'هذا الكوز غير موجود في التطبيق (ربما حُذف).';
      });
      return;
    }
    final cohortId = await db.cohortIdOfCourse(exam.courseId);
    final students =
        cohortId == null ? <Student>[] : await db.students(cohortId);
    Student? student;
    for (final s in students) {
      if (s.id == ref.studentId) student = s;
    }
    if (!mounted) return;
    if (student == null) {
      setState(() {
        _busy = false;
        _message = 'طالب هذه الورقة غير موجود في الدفعة.';
      });
      return;
    }
    // 2) قراءة التظليل
    final bytes = await File(path).readAsBytes();
    final decoded = decodeToGray(bytes);
    final paper = buildPaper(exam, student.id!);
    if (!mounted) return;
    if (decoded == null) {
      _openReview(exam, student, paper,
          chosen: List<int?>.filled(paper.length, null),
          ambiguous: List<bool>.filled(paper.length, true),
          fromPhoto: false,
          message:
              'عُرف الطالب من الباركود لكن تعذّر فك الصورة لقراءة التظليل. '
              'حدّد إجاباته بلمساتك في المراجعة.');
      return;
    }
    final omr = readQuizBubbles(
      decoded.gray,
      decoded.w,
      decoded.h,
      paper.map((p) => p.bubbleCount).toList(),
    );
    if (!mounted) return;
    if (!omr.markersFound) {
      _openReview(exam, student, paper,
          chosen: List<int?>.filled(paper.length, null),
          ambiguous: List<bool>.filled(paper.length, true),
          fromPhoto: false,
          message: '${omr.error} عُرف الطالب من الباركود، '
              'فحدّد إجاباته بلمساتك أو أعد التصوير.');
      return;
    }
    _openReview(
      exam,
      student,
      paper,
      chosen: omr.rows.map((r) => r.chosen).toList(),
      ambiguous: omr.rows.map((r) => r.ambiguous).toList(),
      fromPhoto: true,
      message: null,
    );
  }

  void _openReview(
    Exam exam,
    Student student,
    List<PaperQuestion> paper, {
    required List<int?> chosen,
    required List<bool> ambiguous,
    required bool fromPhoto,
    required String? message,
  }) {
    setState(() {
      _busy = false;
      _exam = exam;
      _student = student;
      _paper = paper;
      _chosen = chosen;
      _ambiguous = ambiguous;
      _fromPhoto = fromPhoto;
      _saved = false;
      _message = message;
    });
  }

  void _openManual() {
    final exam = _manualExam;
    final student = _manualStudent;
    if (exam == null || student == null) {
      showSnack(context, 'اختر الكوز والطالب أولاً');
      return;
    }
    final paper = buildPaper(exam, student.id!);
    _openReview(exam, student, paper,
        chosen: List<int?>.filled(paper.length, null),
        ambiguous: List<bool>.filled(paper.length, false),
        fromPhoto: false,
        message: 'إدخال يدوي: المس فقاعة إجابة الطالب في كل سؤال كما في ورقته '
            '(الترتيب هنا هو ترتيب ورقته نفسه).');
  }

  double get _score {
    var s = 0.0;
    for (var i = 0; i < _paper.length; i++) {
      if (_chosen[i] != null && _chosen[i] == _paper[i].correctBubble) {
        s += _paper[i].question.points;
      }
    }
    return s;
  }

  Future<void> _save() async {
    final exam = _exam;
    final student = _student;
    if (exam == null || student == null || _busy) return;
    setState(() => _busy = true);
    try {
      final answers = <String, String>{};
      for (var i = 0; i < _paper.length; i++) {
        final q = _paper[i].question;
        answers['${q.id ?? 0}'] =
            _chosen[i] == null ? '' : _paper[i].answerForBubble(_chosen[i]!);
      }
      final g = gradeSubmission(exam, answers);
      await AppDb.instance.saveExamResult(ExamResult(
        examId: exam.id!,
        studentId: student.id!,
        variant: 'Q',
        answers: answers,
        earned: g.earned,
        score: g.score,
        essayPending: false,
        // إجابات الكوز محفوظة دائماً (تصويراً أو لمساً) فتظهر في
        // مراجعة الطالب؛ manual تعني درجة بلا إجابات فلا تُستخدم هنا.
        manual: false,
        scannedAt: DateTime.now().toIso8601String(),
      ));
      if (!mounted) return;
      AppScope.read(context).bump();
      setState(() {
        _busy = false;
        _saved = true;
        _message =
            'حُفظت درجة ${student.name}: ${fmtNum(g.score)} من ${fmtNum(exam.total)}. '
            'إجاباته محفوظة ويمكنه مراجعتها من بطاقته.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = 'تعذّر الحفظ: $e';
      });
    }
  }

  void _reset() {
    setState(() {
      _student = null;
      _paper = <PaperQuestion>[];
      _chosen = <int?>[];
      _ambiguous = <bool>[];
      _saved = false;
      _message = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (app.studentMode) {
      return Scaffold(
        appBar: AppBar(title: const Text('تصحيح الكوز بالتصوير')),
        body: const EmptyState(
          icon: Icons.lock_outline,
          title: 'وضع عرض الطالب',
          message: 'تصحيح الكوزات مخفي في وضع عرض الطالب.',
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('تصحيح الكوز بالتصوير')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: <Widget>[
          if (_message != null) ...<Widget>[
            AppCard(
              child: Text(_message!),
            ),
            const SizedBox(height: 12),
          ],
          if (_student == null) _captureBody(app) else _reviewBody(),
        ],
      ),
    );
  }

  Widget _captureBody(AppState app) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const AppCard(
          child: Text(
              'صوّر ورقة الكوز الواحدة بعد قصّها بحيث تملأ الإطار، '
              'والمربعات السوداء في زواياها الأربع ظاهرة، بإضاءة جيدة ودون ظل. '
              'الباركود يعرّف الطالب، والتظليل يُقرأ آلياً ثم تراجعه قبل الحفظ — '
              'القراءة تقديرية، فلا يُحفظ شيء دون مراجعتك.'),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: _busy ? null : () => _capture(ImageSource.camera),
          icon: const Icon(Icons.photo_camera_rounded),
          label: Text(_busy ? 'جارٍ القراءة…' : 'تصوير ورقة كوز'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _capture(ImageSource.gallery),
          icon: const Icon(Icons.photo_library_rounded),
          label: const Text('اختيار صورة من المعرض'),
        ),
        const SectionTitle('أو إدخال يدوي (عند تعذّر التصوير)'),
        if (_manualQuizzes.isEmpty)
          const Text('لا كوزات منشأة بعد في هذه الدفعة.')
        else ...<Widget>[
          DropdownButtonFormField<Exam>(
            value: _manualExam,
            decoration: fieldDecoration('الكوز', icon: Icons.quiz_outlined),
            items: _manualQuizzes
                .map((e) => DropdownMenuItem<Exam>(
                    value: e, child: Text(e.title)))
                .toList(),
            onChanged: (v) => setState(() => _manualExam = v),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<Student>(
            value: _manualStudent,
            decoration:
                fieldDecoration('الطالب', icon: Icons.person_outline),
            items: app.students
                .map((s) => DropdownMenuItem<Student>(
                    value: s, child: Text('${s.number}. ${s.name}')))
                .toList(),
            onChanged: (v) => setState(() => _manualStudent = v),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _openManual,
            icon: const Icon(Icons.touch_app_rounded),
            label: const Text('فتح المراجعة اليدوية'),
          ),
        ],
      ],
    );
  }

  Widget _reviewBody() {
    final exam = _exam!;
    final student = _student!;
    final ambiguousCount = _ambiguous.where((a) => a).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('${student.name} — ${exam.title}',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(_fromPhoto
                  ? 'هذه قراءة آلية من الصورة. راجع كل سؤال وصحّح أي قراءة بلمسة قبل الحفظ.'
                  : 'حدّد إجابة الطالب بلمسة على الفقاعة، ولمسة ثانية على نفسها للإلغاء.'),
              if (ambiguousCount > 0)
                Text(
                  'تنبيه: $ambiguousCount سؤالاً ملتبس القراءة (معلّم بعلامة) — تأكد منه من الورقة.',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                      fontWeight: FontWeight.w700),
                ),
              const SizedBox(height: 6),
              Text(
                  'الدرجة الحالية: ${fmtNum(_score)} من ${fmtNum(exam.total)}',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < _paper.length; i++) _rowCard(i),
        const SizedBox(height: 14),
        if (!_saved)
          FilledButton.icon(
            onPressed: _busy ? null : _save,
            icon: const Icon(Icons.save_rounded),
            label: const Text('حفظ الدرجة والإجابات'),
          )
        else
          FilledButton.icon(
            onPressed: _reset,
            icon: const Icon(Icons.photo_camera_rounded),
            label: const Text('تصوير ورقة الطالب التالي'),
          ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _reset,
          child: const Text('إلغاء والعودة'),
        ),
      ],
    );
  }

  Widget _rowCard(int i) {
    final pq = _paper[i];
    final chosen = _chosen[i];
    final correct = chosen != null && chosen == pq.correctBubble;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text('${i + 1}. ${pq.question.text}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                if (_ambiguous[i])
                  Icon(Icons.warning_amber_rounded, color: cs.error),
                Icon(
                  chosen == null
                      ? Icons.remove_circle_outline
                      : correct
                          ? Icons.check_circle_rounded
                          : Icons.cancel_rounded,
                  color: chosen == null
                      ? cs.outline
                      : correct
                          ? AppColors.green
                          : cs.error,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (var opt = 0; opt < pq.bubbleCount; opt++)
                  ChoiceChip(
                    label: Text(
                        '${'أبجد'[opt]}) ${pq.displayOptions[opt]}'),
                    selected: chosen == opt,
                    onSelected: (_) => setState(() {
                      _chosen[i] = chosen == opt ? null : opt;
                      _ambiguous[i] = false;
                      _saved = false;
                    }),
                  ),
              ],
            ),
            if (chosen != null && !correct)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                    'الإجابة الصحيحة: ${pq.displayOptions[pq.correctBubble]}',
                    style: TextStyle(color: cs.error)),
              ),
            if (chosen == null)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('بلا إجابة مقروءة'),
              ),
          ],
        ),
      ),
    );
  }
}
