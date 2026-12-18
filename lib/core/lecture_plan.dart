import 'dart:convert';
import 'dart:math';

import 'exam_models.dart';
import 'models.dart';

/// المرحلة 15: خطة سير المحاضرات والكوزات القصيرة.
///
/// الكوز يُحفظ كاختبار عادي في جدول exams (أسئلته لقطة ثابتة،
/// ونتائجه في exam_results) فيرتبط تلقائياً بمراجعة أسئلة الطالب
/// من المرحلة 12 وكشوفات النتائج، ويُميَّز بجدول quiz_info.
/// ترتيب أسئلة/خيارات ورقة كل طالب حتمي من بذرة (رمز الكوز + الطالب)
/// فإعادة طباعة ورقة غائب تطابق الأصل ومفتاح التصحيح دون تخزين إضافي.

// ---------------- مواضيع خطة السير ----------------

enum TopicStatus { notStarted, inProgress, done }

extension TopicStatusX on TopicStatus {
  String get key => name;
  String get label => switch (this) {
        TopicStatus.notStarted => 'لم يبدأ',
        TopicStatus.inProgress => 'جارٍ',
        TopicStatus.done => 'اكتمل',
      };
  TopicStatus get next => switch (this) {
        TopicStatus.notStarted => TopicStatus.inProgress,
        TopicStatus.inProgress => TopicStatus.done,
        TopicStatus.done => TopicStatus.notStarted,
      };
}

TopicStatus topicStatusFromKey(String? k) {
  for (final v in TopicStatus.values) {
    if (v.name == k) return v;
  }
  return TopicStatus.notStarted;
}

class CourseTopic {
  final int? id;
  final int courseId;
  final String title;
  final int sort;
  final TopicStatus status;

  const CourseTopic({
    this.id,
    required this.courseId,
    required this.title,
    this.sort = 0,
    this.status = TopicStatus.notStarted,
  });

  factory CourseTopic.fromMap(Map<String, Object?> m) => CourseTopic(
        id: m['id'] as int?,
        courseId: m['course_id'] as int,
        title: m['title'] as String,
        sort: (m['sort'] as num?)?.toInt() ?? 0,
        status: topicStatusFromKey(m['status'] as String?),
      );

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'course_id': courseId,
        'title': title,
        'sort': sort,
        'status': status.key,
      };

  CourseTopic copyWith({String? title, int? sort, TopicStatus? status}) =>
      CourseTopic(
        id: id,
        courseId: courseId,
        title: title ?? this.title,
        sort: sort ?? this.sort,
        status: status ?? this.status,
      );
}

/// سجل محاضرة: التاريخ، بدأت من موضوع وانتهت عند موضوع، وملاحظة.
class LectureLog {
  final int? id;
  final int courseId;
  final String date; // ISO yyyy-MM-dd
  final int? fromTopicId;
  final int? toTopicId;
  final String note;
  final String createdAt;

  const LectureLog({
    this.id,
    required this.courseId,
    required this.date,
    this.fromTopicId,
    this.toTopicId,
    this.note = '',
    this.createdAt = '',
  });

  factory LectureLog.fromMap(Map<String, Object?> m) => LectureLog(
        id: m['id'] as int?,
        courseId: m['course_id'] as int,
        date: (m['date'] as String?) ?? '',
        fromTopicId: (m['from_topic_id'] as num?)?.toInt(),
        toTopicId: (m['to_topic_id'] as num?)?.toInt(),
        note: (m['note'] as String?) ?? '',
        createdAt: (m['created_at'] as String?) ?? '',
      );

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'course_id': courseId,
        'date': date,
        'from_topic_id': fromTopicId,
        'to_topic_id': toTopicId,
        'note': note,
        'created_at': createdAt,
      };

  /// مواضيع هذه المحاضرة من قائمة مواضيع الدورة المرتبة (شاملة الطرفين).
  List<CourseTopic> topicsIn(List<CourseTopic> all) {
    if (all.isEmpty) return const <CourseTopic>[];
    var a = all.indexWhere((t) => t.id == fromTopicId);
    var b = all.indexWhere((t) => t.id == toTopicId);
    if (a < 0 && b < 0) return const <CourseTopic>[];
    if (a < 0) a = b;
    if (b < 0) b = a;
    if (a > b) {
      final t = a;
      a = b;
      b = t;
    }
    return all.sublist(a, b + 1);
  }
}

/// نسبة تقدم الدورة: المكتمل كاملاً والجاري نصفاً.
double planProgress(List<CourseTopic> topics) {
  if (topics.isEmpty) return 0;
  var done = 0.0;
  for (final t in topics) {
    if (t.status == TopicStatus.done) done += 1;
    if (t.status == TopicStatus.inProgress) done += 0.5;
  }
  return done / topics.length;
}

// ---------------- معلومات الكوز ----------------

class QuizInfo {
  final int examId;
  final int? lectureLogId;
  final List<int> topicIds;
  final String topicTitles; // نص للعرض حتى لو حُذفت المواضيع لاحقاً

  const QuizInfo({
    required this.examId,
    this.lectureLogId,
    this.topicIds = const <int>[],
    this.topicTitles = '',
  });

  factory QuizInfo.fromMap(Map<String, Object?> m) {
    var ids = <int>[];
    try {
      final d = jsonDecode((m['topic_ids'] as String?) ?? '[]');
      if (d is List) ids = d.map((e) => (e as num).toInt()).toList();
    } catch (_) {}
    return QuizInfo(
      examId: m['exam_id'] as int,
      lectureLogId: (m['lecture_log_id'] as num?)?.toInt(),
      topicIds: ids,
      topicTitles: (m['topic_titles'] as String?) ?? '',
    );
  }

  Map<String, Object?> toMap() => <String, Object?>{
        'exam_id': examId,
        'lecture_log_id': lectureLogId,
        'topic_ids': jsonEncode(topicIds),
        'topic_titles': topicTitles,
      };
}

// ---------------- اختيار أسئلة الكوز ----------------

/// سؤال صالح للكوز القصير: صح/خطأ أو اختيار (2–4 خيارات) بإجابة محددة.
bool isQuizEligible(Question q) {
  switch (q.type) {
    case QType.tf:
      return q.answer == 'true' || q.answer == 'false';
    case QType.mcq:
      final i = int.tryParse(q.answer);
      return q.options.length >= 2 &&
          q.options.length <= 4 &&
          i != null &&
          i >= 0 &&
          i < q.options.length;
    case QType.fill:
    case QType.essay:
      return false;
  }
}

String _norm(String s) => s
    .trim()
    .toLowerCase()
    .replaceAll(RegExp('[إأآ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll(RegExp(r'\s+'), ' ');

/// هل ينتمي السؤال لأحد المواضيع المختارة؟ المطابقة بحقل «الموضوع»
/// في بنك الأسئلة مقابل عنوان الموضوع (مساواة أو احتواء بعد التوحيد).
bool questionMatchesTopics(Question q, List<String> topicTitles) {
  if (topicTitles.isEmpty) return true;
  final qt = _norm(q.topic);
  if (qt.isEmpty) return false;
  for (final t in topicTitles) {
    final nt = _norm(t);
    if (nt.isEmpty) continue;
    if (qt == nt || qt.contains(nt) || nt.contains(qt)) return true;
  }
  return false;
}

/// اختيار عشوائي متوازن: يوزّع على المواضيع بالتناوب إن أمكن،
/// ويمزج صح/خطأ مع الاختيار، دون تكرار.
List<Question> pickQuizQuestions(
  List<Question> pool,
  int count, {
  Random? random,
}) {
  final rnd = random ?? Random();
  final eligible = pool.where(isQuizEligible).toList()..shuffle(rnd);
  if (eligible.length <= count) return eligible;
  // تناوب حسب الموضوع حتى لا يهيمن موضوع واحد.
  final byTopic = <String, List<Question>>{};
  for (final q in eligible) {
    byTopic.putIfAbsent(_norm(q.topic), () => <Question>[]).add(q);
  }
  final groups = byTopic.values.toList()..shuffle(rnd);
  final out = <Question>[];
  var round = 0;
  while (out.length < count) {
    var progressed = false;
    for (final g in groups) {
      if (out.length >= count) break;
      if (round < g.length) {
        out.add(g[round]);
        progressed = true;
      }
    }
    if (!progressed) break;
    round++;
  }
  return out;
}

// ---------------- ورقة الطالب الحتمية ----------------

const String quizPayloadPrefix = 'DIPQUIZ1';

int _quizCheck(int examId, int studentId) =>
    (examId * 37 + studentId * 19 + 11) % 97;

/// باركود ورقة الكوز: يربط الورقة بالكوز والطالب فقط، بلا بيانات حساسة.
String quizPayload(int examId, int studentId) =>
    '$quizPayloadPrefix:$examId:$studentId:'
    '${_quizCheck(examId, studentId).toString().padLeft(2, '0')}';

class QuizRef {
  final int examId;
  final int studentId;
  const QuizRef(this.examId, this.studentId);
}

QuizRef? parseQuizPayload(String raw) {
  final parts = raw.trim().split(':');
  if (parts.length != 4 || parts[0] != quizPayloadPrefix) return null;
  final examId = int.tryParse(parts[1]);
  final studentId = int.tryParse(parts[2]);
  final cc = int.tryParse(parts[3]);
  if (examId == null || studentId == null || cc == null) return null;
  if (_quizCheck(examId, studentId) != cc) return null;
  return QuizRef(examId, studentId);
}

int _seedOf(String s) {
  var h = 2166136261;
  for (final c in s.codeUnits) {
    h = ((h ^ c) * 16777619) & 0x7fffffff;
  }
  return h;
}

/// سؤال كما يظهر في ورقة طالب محدد: ترتيب الخيارات المعروضة،
/// وموضع الإجابة الصحيحة بين الفقاعات.
class PaperQuestion {
  final Question question;

  /// للاختيار: فهارس الخيارات الأصلية بترتيب العرض.
  /// لصح/خطأ: [1,0] تعني صح أولاً، [0,1] خطأ أولاً (1=صح).
  final List<int> displayOrder;
  final int correctBubble;

  const PaperQuestion(this.question, this.displayOrder, this.correctBubble);

  int get bubbleCount => displayOrder.length;

  List<String> get displayOptions {
    if (question.type == QType.tf) {
      return displayOrder.map((v) => v == 1 ? 'صح' : 'خطأ').toList();
    }
    return displayOrder.map((i) => question.options[i]).toList();
  }

  /// تحويل فقاعة مظللة إلى صيغة إجابة التصحيح الحالية.
  String answerForBubble(int bubble) {
    if (question.type == QType.tf) {
      return displayOrder[bubble] == 1 ? 'true' : 'false';
    }
    return '${displayOrder[bubble]}';
  }
}

/// يبني ورقة طالب: خلط الأسئلة والخيارات ببذرة ثابتة،
/// مع توازن مواضع الإجابة الصحيحة بين الفقاعات.
List<PaperQuestion> buildPaper(Exam exam, int studentId) {
  final rnd = Random(_seedOf('${exam.code}|$studentId|quiz15'));
  final items = List<Question>.of(exam.items)..shuffle(rnd);

  // مواضع مستهدفة متوازنة للإجابة الصحيحة.
  List<int> balancedTargets(int n, int slots) {
    final pool = <int>[for (var i = 0; i < n; i++) i % slots]..shuffle(rnd);
    return pool;
  }

  final mcqCount = items.where((q) => q.type == QType.mcq).length;
  final tfCount = items.length - mcqCount;
  final mcqTargets = balancedTargets(mcqCount, 4);
  final tfTargets = balancedTargets(tfCount, 2);
  var mi = 0, ti = 0;

  final out = <PaperQuestion>[];
  for (final q in items) {
    if (q.type == QType.tf) {
      final correctIsTrue = q.answer == 'true';
      final target = tfTargets[ti++]; // موضع «صح»
      final order = target == 0 ? <int>[1, 0] : <int>[0, 1];
      out.add(PaperQuestion(
          q, order, correctIsTrue ? target : 1 - target));
    } else {
      final n = q.options.length;
      final correct = int.tryParse(q.answer) ?? 0;
      final target = mcqTargets[mi++] % n;
      final others = <int>[
        for (var i = 0; i < n; i++)
          if (i != correct) i,
      ]..shuffle(rnd);
      final order = List<int>.filled(n, -1);
      order[target] = correct;
      var oi = 0;
      for (var i = 0; i < n; i++) {
        if (order[i] < 0) order[i] = others[oi++];
      }
      out.add(PaperQuestion(q, order, target));
    }
  }
  return out;
}

// ---------------- هندسة ورقة الكوز (مشتركة: طباعة + قراءة) ----------------

/// أبعاد ربع A4 بالنقاط (ورقة A4 فيها 4 كوزات).
const double quizSlipW = 595.28 / 2;
const double quizSlipH = 841.89 / 2;

/// مراكز علامات الزوايا الأربع (مربعات سوداء) من حافة الورقة بالنقاط.
/// المرحلة 17 (من صورة ورقة فعلية): الإزاحة 30 وحجم 16 يجعلان حافة
/// المربع على بعد 22 نقطة (7.8مم) من خط القص، فلا تُقصّ العلامة عند
/// قص الربع ولا تلامسها خلايا الصف الأخير فتندمج بها في الصورة.
const double quizMarkInset = 30;
const double quizMarkSize = 16;

/// منطقة الأسئلة بالنقاط من أعلى الورقة، بهوامش آمنة من العلامات:
/// أسفل المنطقة يبعد 8 نقاط عن أعلى العلامتين السفليتين، وحدا
/// الخيارات يبعدان 6 نقاط عن العلامتين أفقياً.
const double quizQuestionsTop = 98;
const double quizQuestionsBottom = quizSlipH - 46;
const double quizBubbleRadius = 6;
const double quizOptionsLeft = 36;
const double quizOptionsRight = quizSlipW - 36;

/// الحد الأقصى لأسئلة الكوز القصير (17): 8 بدل 10 حتى يبقى لكل سؤال
/// سطر نص وخلية خيارات بسطرين كاملين دون تداخل أو قص في ربع A4.
/// الكوزات القديمة ذات 9-10 أسئلة تُطبع وتُقرأ كما هي بخط أصغر.
const int quizMaxQuestions = 8;

/// مركز فقاعة (صف، خيار) بإحداثيات معيارية 0..1 داخل ورقة الكوز.
/// الخيار 0 هو الأيمن (بداية RTL). المرحلة 16: الخيارات الأقل من
/// أربعة (صح/خطأ خصوصاً) تتوزع على عرض الورقة كله بدل التكدس يميناً،
/// والهندسة مشتركة بين الطباعة والقراءة فتتغير معاً؛ أوراق صح/خطأ
/// المطبوعة من 15ب تُعاد طباعتها من هذه النسخة قبل تصويرها.
(double, double) quizBubbleCenter(int questionCount, int row, int option,
    {int bubbleCount = 4}) {
  final rowH = (quizQuestionsBottom - quizQuestionsTop) / questionCount;
  final segW = (quizOptionsRight - quizOptionsLeft) / bubbleCount;
  final cx = quizOptionsRight - option * segW - 11;
  final cy = quizQuestionsTop + row * rowH + rowH - 11;
  return (cx / quizSlipW, cy / quizSlipH);
}

/// مراكز علامات الزوايا معيارياً: أعلى-يسار، أعلى-يمين، أسفل-يمين، أسفل-يسار
/// (بإحداثيات الصورة: x يميناً، y أسفلاً).
List<(double, double)> quizMarkCenters() {
  final mx = quizMarkInset / quizSlipW;
  final my = quizMarkInset / quizSlipH;
  return <(double, double)>[
    (mx, my),
    (1 - mx, my),
    (1 - mx, 1 - my),
    (mx, 1 - my),
  ];
}

// ---------------- تقرير نقاط الضعف ----------------

class TopicWeakness {
  final String topic;
  final int correct;
  final int total;
  const TopicWeakness(this.topic, this.correct, this.total);
  double get pct => total == 0 ? 0 : correct / total * 100;
}

/// تجميع نتائج كوزات دورة حسب موضوع السؤال، الأضعف أولاً.
List<TopicWeakness> weaknessByTopic(
  List<Exam> quizzes,
  List<ExamResult> results,
) {
  final byExam = <int, Exam>{for (final e in quizzes) if (e.id != null) e.id!: e};
  final correct = <String, int>{};
  final total = <String, int>{};
  for (final r in results) {
    final exam = byExam[r.examId];
    if (exam == null) continue;
    for (final q in exam.items) {
      final topic = q.topic.trim().isEmpty ? 'بدون موضوع' : q.topic.trim();
      total[topic] = (total[topic] ?? 0) + 1;
      final earned = r.earned['${q.id ?? 0}'];
      if (earned != null && earned >= q.points) {
        correct[topic] = (correct[topic] ?? 0) + 1;
      }
    }
  }
  final out = <TopicWeakness>[
    for (final t in total.keys)
      TopicWeakness(t, correct[t] ?? 0, total[t]!),
  ]..sort((a, b) => a.pct.compareTo(b.pct));
  return out;
}
