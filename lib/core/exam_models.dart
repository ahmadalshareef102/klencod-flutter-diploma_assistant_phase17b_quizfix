import 'dart:convert';

import 'models.dart';

/// يعرض رقماً بدون أصفار زائدة: 2 أو 1.5 أو 0.75
String fmtNum(double v) {
  final r = (v * 100).round() / 100;
  if (r == r.roundToDouble()) return r.round().toString();
  var s = r.toStringAsFixed(2);
  if (s.endsWith('0')) s = s.substring(0, s.length - 1);
  return s;
}

/// ترتيب أنواع الأسئلة داخل الاختبار.
const List<QType> examTypeOrder = <QType>[
  QType.mcq,
  QType.tf,
  QType.fill,
  QType.essay,
];

const List<String> _ordinals = <String>[
  'الأول',
  'الثاني',
  'الثالث',
  'الرابع',
  'الخامس',
];

String ordinalAr(int i) => i >= 0 && i < _ordinals.length ? _ordinals[i] : '${i + 1}';

/// تعليمات كل نوع في ورقة الاختبار.
String typeInstruction(QType t) {
  switch (t) {
    case QType.mcq:
      return 'اختر الإجابة الصحيحة';
    case QType.tf:
      return 'ضع علامة في المربع المناسب: صح أو خطأ';
    case QType.fill:
      return 'أكمل الفراغ بما يناسب';
    case QType.essay:
      return 'أجب عن الأسئلة التالية';
  }
}

Map<String, Object?> _qToJson(Question q) => <String, Object?>{
      'id': q.id,
      'course_id': q.courseId,
      'type': q.type.name,
      'text': q.text,
      'options': q.options,
      'answer': q.answer,
      'points': q.points,
      'difficulty': q.difficulty,
      'topic': q.topic,
    };

Question _qFromJson(Map<String, dynamic> m, int fallbackId) {
  final opts = <String>[];
  final raw = m['options'];
  if (raw is List) {
    for (final o in raw) {
      opts.add('$o');
    }
  }
  return Question(
    id: (m['id'] as num?)?.toInt() ?? fallbackId,
    courseId: (m['course_id'] as num?)?.toInt() ?? 0,
    type: qTypeFromKey(m['type'] as String?),
    text: (m['text'] as String?) ?? '',
    options: opts,
    answer: (m['answer'] as String?) ?? '',
    points: ((m['points'] as num?) ?? 1).toDouble(),
    difficulty: (m['difficulty'] as num?)?.toInt() ?? 2,
    topic: (m['topic'] as String?) ?? '',
  );
}

extension QuestionPoints on Question {
  Question withPoints(double p) => Question(
        id: id,
        courseId: courseId,
        type: type,
        text: text,
        options: options,
        answer: answer,
        points: p,
        difficulty: difficulty,
        topic: topic,
      );
}

/// اختبار مُولَّد. الأسئلة نسخة ثابتة (snapshot) فلا يتغير الاختبار إذا عُدّل البنك لاحقاً.
class Exam {
  final int? id;
  final int courseId;
  final String title;
  final String date;
  final int duration; // بالدقائق، 0 = بلا مؤقت
  final double total;
  final String code;
  final bool shuffleB;
  final List<Question> items;
  final String createdAt;

  const Exam({
    this.id,
    required this.courseId,
    required this.title,
    required this.date,
    required this.duration,
    required this.total,
    required this.code,
    required this.shuffleB,
    required this.items,
    required this.createdAt,
  });

  factory Exam.fromMap(Map<String, Object?> m) {
    final items = <Question>[];
    try {
      final d = jsonDecode((m['items'] as String?) ?? '[]');
      if (d is List) {
        for (var i = 0; i < d.length; i++) {
          final e = d[i];
          if (e is Map) {
            items.add(_qFromJson(Map<String, dynamic>.from(e), i + 1));
          }
        }
      }
    } catch (_) {}
    return Exam(
      id: m['id'] as int?,
      courseId: m['course_id'] as int,
      title: m['title'] as String,
      date: (m['date'] as String?) ?? '',
      duration: (m['duration'] as num?)?.toInt() ?? 0,
      total: ((m['total'] as num?) ?? 100).toDouble(),
      code: m['code'] as String,
      shuffleB: ((m['shuffle_b'] as num?) ?? 0) != 0,
      items: items,
      createdAt: (m['created_at'] as String?) ?? '',
    );
  }

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'course_id': courseId,
        'title': title,
        'date': date,
        'duration': duration,
        'total': total,
        'code': code,
        'shuffle_b': shuffleB ? 1 : 0,
        'items': jsonEncode(items.map(_qToJson).toList()),
        'created_at': createdAt,
      };

  List<String> get variants =>
      shuffleB ? const <String>['A', 'B'] : const <String>['A'];

  int countOf(QType t) => items.where((q) => q.type == t).length;

  double get pointsSum => items.fold<double>(0, (a, q) => a + q.points);
}

/// نتيجة طالب في اختبار.
class ExamResult {
  final int? id;
  final int examId;
  final int studentId;
  final String variant;
  final Map<String, String> answers;

  /// الدرجة المستحقة لكل سؤال (المفتاح = رقم السؤال)، وقيمة null = مقالي لم يُصحَّح بعد.
  final Map<String, double?> earned;
  final double score;
  final bool essayPending;
  final bool manual;
  final int seconds;
  final String scannedAt;

  const ExamResult({
    this.id,
    required this.examId,
    required this.studentId,
    this.variant = 'A',
    this.answers = const <String, String>{},
    this.earned = const <String, double?>{},
    required this.score,
    this.essayPending = false,
    this.manual = false,
    this.seconds = 0,
    required this.scannedAt,
  });

  factory ExamResult.fromMap(Map<String, Object?> m) {
    final answers = <String, String>{};
    final earned = <String, double?>{};
    try {
      final a = jsonDecode((m['answers'] as String?) ?? '{}');
      if (a is Map) {
        a.forEach((k, v) => answers['$k'] = '$v');
      }
    } catch (_) {}
    try {
      final e = jsonDecode((m['earned'] as String?) ?? '{}');
      if (e is Map) {
        e.forEach((k, v) => earned['$k'] = v is num ? v.toDouble() : null);
      }
    } catch (_) {}
    return ExamResult(
      id: m['id'] as int?,
      examId: m['exam_id'] as int,
      studentId: m['student_id'] as int,
      variant: (m['variant'] as String?) ?? 'A',
      answers: answers,
      earned: earned,
      score: ((m['score'] as num?) ?? 0).toDouble(),
      essayPending: ((m['essay_pending'] as num?) ?? 0) != 0,
      manual: ((m['manual'] as num?) ?? 0) != 0,
      seconds: (m['seconds'] as num?)?.toInt() ?? 0,
      scannedAt: (m['scanned_at'] as String?) ?? '',
    );
  }

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'exam_id': examId,
        'student_id': studentId,
        'variant': variant,
        'answers': jsonEncode(answers),
        'earned': jsonEncode(earned),
        'score': score,
        'essay_pending': essayPending ? 1 : 0,
        'manual': manual ? 1 : 0,
        'seconds': seconds,
        'scanned_at': scannedAt,
      };
}
