import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:math';

import 'exam_models.dart';
import 'models.dart';
import 'utils.dart';

// ======================= توليد الاختبار =======================

const String _codeChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/// رمز قصير للاختبار (6 خانات) يربط ملف HTML بالاختبار داخل التطبيق.
String generateExamCode([Random? rnd]) {
  final r = rnd ?? Random.secure();
  return List<String>.generate(
    6,
    (_) => _codeChars[r.nextInt(_codeChars.length)],
  ).join();
}

/// يرتّب الأسئلة حسب نوعها (اختيار، صح/خطأ، فراغ، مقالي) مع حفظ الترتيب داخل كل نوع.
List<Question> orderByType(List<Question> qs) {
  final out = <Question>[];
  for (final t in examTypeOrder) {
    out.addAll(qs.where((q) => q.type == t));
  }
  return out;
}

/// يسحب [n] سؤالاً عشوائياً من [pool] (أو الكل إن كان العدد أقل).
List<Question> pickRandom(List<Question> pool, int n, Random rnd) {
  final copy = List<Question>.of(pool)..shuffle(rnd);
  return copy.take(max(0, n)).toList();
}

/// يوزّع الدرجة الكلية على الأسئلة بنسبة درجة كل سؤال في البنك،
/// ويصحّح فرق التقريب في السؤال الأخير ليكون المجموع مطابقاً تماماً.
List<Question> scalePoints(List<Question> qs, double total) {
  if (qs.isEmpty) return <Question>[];
  double w(Question q) => q.points > 0 ? q.points : 1;
  final sum = qs.fold<double>(0, (a, q) => a + w(q));
  final out = <Question>[];
  var acc = 0.0;
  for (var i = 0; i < qs.length; i++) {
    double p;
    if (i == qs.length - 1) {
      p = ((total - acc) * 100).round() / 100;
    } else {
      p = (w(qs[i]) * total / sum * 100).round() / 100;
      acc += p;
    }
    if (p < 0) p = 0;
    out.add(qs[i].withPoints(p));
  }
  return out;
}

// ======================= النماذج A / B =======================

/// سؤال كما يظهر في نموذج معيّن (ترتيب الخيارات قد يختلف).
class VQuestion {
  final Question q;

  /// ترتيب العرض: العنصر i = رقم الخيار الأصلي الذي يظهر في الموضع i.
  final List<int> optionOrder;
  const VQuestion(this.q, this.optionOrder);

  /// موضع الخيار الصحيح بعد الخلط (لسؤال الاختيار من متعدد).
  int get correctPosition {
    final orig = int.tryParse(q.answer);
    if (orig == null) return -1;
    return optionOrder.indexOf(orig);
  }
}

int _seedOf(String s) {
  var h = 17;
  for (final c in s.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h;
}

/// النموذج A بالترتيب الأصلي، والنموذج B بترتيب مخلوط (ثابت لنفس الاختبار).
List<VQuestion> buildVariant(Exam e, String variant) {
  final shuffle = variant == 'B';
  final rnd = Random(_seedOf('${e.code}$variant'));
  final out = <VQuestion>[];
  for (final t in examTypeOrder) {
    var group = e.items.where((q) => q.type == t).toList();
    if (shuffle) group = (List<Question>.of(group)..shuffle(rnd));
    for (final q in group) {
      final order = List<int>.generate(q.options.length, (i) => i);
      if (shuffle && t == QType.mcq) order.shuffle(rnd);
      out.add(VQuestion(q, order));
    }
  }
  return out;
}


// ======================= أقسام الطباعة =======================

/// هل السؤال المقالي سؤال تعريف؟ (يُطبع في قسم «عرّف ما يلي» أول الورقة)
bool isDefinitionQuestion(String text) {
  var t = text.trim().replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '');
  t = t.replaceAll('أ', 'ا').replaceAll('إ', 'ا').replaceAll('آ', 'ا');
  return t.startsWith('عرف') ||
      t.startsWith('ما المقصود') ||
      t.startsWith('ما تعريف') ||
      t.startsWith('ما هو تعريف') ||
      t.startsWith('ما هي تعريف');
}

/// قسم في ورقة الاختبار المطبوعة وورقة الإجابة.
class ExamPrintSection {
  final QType type;
  final String instruction;
  final List<VQuestion> items;
  const ExamPrintSection(this.type, this.instruction, this.items);
  double get points => items.fold<double>(0, (a, v) => a + v.q.points);
}

/// تجميع أسئلة الطباعة بأسلوب نموذج الامتحان الورقي:
/// تعريف، صح/خطأ، اختيار من متعدد، إكمال فراغ، أسئلة مباشرة.
/// هذا التجميع للعرض المطبوع وورقة الإجابة فقط؛ ترتيب النموذج نفسه
/// (buildVariant) وملف HTML والتصحيح بالمسح (بمعرّف السؤال) لا تتغير.
List<ExamPrintSection> buildPrintSections(List<VQuestion> vq) {
  List<VQuestion> of(QType t) => vq.where((v) => v.q.type == t).toList();
  final essay = of(QType.essay);
  final defs = essay.where((v) => isDefinitionQuestion(v.q.text)).toList();
  final direct = essay.where((v) => !isDefinitionQuestion(v.q.text)).toList();
  final sections = <ExamPrintSection>[
    ExamPrintSection(QType.essay, 'عرّف ما يلي', defs),
    ExamPrintSection(QType.tf,
        'ضع علامة (√) أمام العبارة الصحيحة وعلامة (×) أمام العبارة الخاطئة',
        of(QType.tf)),
    ExamPrintSection(QType.mcq, 'اختر الإجابة الصحيحة', of(QType.mcq)),
    ExamPrintSection(QType.fill, 'أكمل الفراغات التالية', of(QType.fill)),
    ExamPrintSection(
        QType.essay, 'أجب عن الأسئلة المباشرة التالية', direct),
  ];
  return sections.where((s) => s.items.isNotEmpty).toList();
}

// ======================= التصحيح =======================

/// توحيد النص العربي للمقارنة: إزالة التشكيل والتطويل وتوحيد الألف والياء والتاء المربوطة والأرقام.
String normalizeAnswer(String s) {
  var t = toWesternDigits(s).toLowerCase();
  t = t.replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '');
  t = t
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ٱ', 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي');
  t = t.replaceAll(RegExp(r'[\.\،,;؛:!؟\?"“”«»\(\)\[\]]'), ' ');
  t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t;
}

enum QStatus { correct, partial, wrong, blank, pending }

class GradeOutcome {
  /// الدرجة لكل سؤال، وnull = مقالي ينتظر التصحيح اليدوي.
  final Map<String, double?> earned;
  final double score;
  final bool essayPending;
  final int correct;
  final int wrong;
  final int blank;
  final int pending;

  const GradeOutcome({
    required this.earned,
    required this.score,
    required this.essayPending,
    required this.correct,
    required this.wrong,
    required this.blank,
    required this.pending,
  });
}

/// هل الإجابة صحيحة (للأسئلة القابلة للتصحيح الآلي)؟
bool isAnswerCorrect(Question q, String? raw) {
  final a = (raw ?? '').trim();
  if (a.isEmpty) return false;
  switch (q.type) {
    case QType.mcq:
      return a == q.answer.trim();
    case QType.tf:
      final v = a.toLowerCase();
      String stud = '';
      if (v == 't' || v == 'true') stud = 'true';
      if (v == 'f' || v == 'false') stud = 'false';
      return stud.isNotEmpty && stud == q.answer.trim().toLowerCase();
    case QType.fill:
      final n = normalizeAnswer(a);
      if (n.isEmpty) return false;
      for (final acc in q.answer.split('|')) {
        if (normalizeAnswer(acc) == n) return true;
      }
      return false;
    case QType.essay:
      return false;
  }
}

String _key(Question q) => '${q.id ?? 0}';

/// حالة السؤال لعرض التفاصيل.
/// نص إجابة الطالب كما تُعرض للمصحّح.
String studentAnswerText(Question q, String? a) {
  final v = (a ?? '').trim();
  if (v.isEmpty) return 'بلا إجابة';
  switch (q.type) {
    case QType.mcq:
      final i = int.tryParse(v);
      if (i == null || i < 0 || i >= q.options.length) return v;
      return q.options[i];
    case QType.tf:
      return (v == 't' || v == 'true') ? 'صح' : 'خطأ';
    case QType.fill:
    case QType.essay:
      return v;
  }
}


QStatus statusOf(Question q, String? answer, double? earned) {
  final a = (answer ?? '').trim();
  if (q.type == QType.essay) {
    if (earned == null) return a.isEmpty ? QStatus.blank : QStatus.pending;
    if (earned >= q.points) return QStatus.correct;
    if (earned <= 0) return a.isEmpty ? QStatus.blank : QStatus.wrong;
    return QStatus.partial;
  }
  if (a.isEmpty) return QStatus.blank;
  return isAnswerCorrect(q, a) ? QStatus.correct : QStatus.wrong;
}

GradeOutcome gradeSubmission(Exam e, Map<String, String> answers) {
  final earned = <String, double?>{};
  var score = 0.0;
  var correct = 0, wrong = 0, blank = 0, pending = 0;
  for (final q in e.items) {
    final k = _key(q);
    final a = (answers[k] ?? '').trim();
    if (q.type == QType.essay) {
      if (a.isEmpty) {
        earned[k] = 0;
        blank++;
      } else {
        earned[k] = null; // ينتظر التصحيح اليدوي
        pending++;
      }
      continue;
    }
    if (a.isEmpty) {
      earned[k] = 0;
      blank++;
    } else if (isAnswerCorrect(q, a)) {
      earned[k] = q.points;
      score += q.points;
      correct++;
    } else {
      earned[k] = 0;
      wrong++;
    }
  }
  return GradeOutcome(
    earned: earned,
    score: (score * 100).round() / 100,
    essayPending: pending > 0,
    correct: correct,
    wrong: wrong,
    blank: blank,
    pending: pending,
  );
}

/// مجموع الدرجات من خريطة الدرجات (يتجاهل المقالي غير المصحَّح).
double sumEarned(Map<String, double?> earned) {
  var s = 0.0;
  for (final v in earned.values) {
    if (v != null) s += v;
  }
  return (s * 100).round() / 100;
}

// ======================= ملف HTML للطالب =======================

/// يبني ملف HTML مستقلاً للنموذج [variant]. لا يحوي أي إجابة صحيحة.
String renderExamHtml({
  required String template,
  required Exam exam,
  required String variant,
  required String institute,
  required String courseName,
}) {
  final vq = buildVariant(exam, variant);
  final data = <String, Object?>{
    'code': exam.code,
    'variant': variant,
    'variantLabel': exam.shuffleB ? 'النموذج $variant' : '',
    'institute': institute,
    'course': courseName,
    'title': exam.title,
    'date': fmtDate(exam.date),
    'duration': exam.duration,
    'total': exam.total,
    'questions': <Object?>[
      for (final v in vq)
        <String, Object?>{
          'id': v.q.id ?? 0,
          't': v.q.type.name,
          'q': v.q.text,
          'p': v.q.points,
          'o': <Object?>[
            for (final i in v.optionOrder)
              <String, Object?>{'i': i, 't': v.q.options[i]},
          ],
        },
    ],
  };
  // نمنع إغلاق وسم السكربت من داخل البيانات ونحمي فواصل الأسطر الخاصة في JavaScript.
  final json = jsonEncode(data)
      .replaceAll('<', r'\u003c')
      .replaceAll('\u2028', r'\u2028')
      .replaceAll('\u2029', r'\u2029');
  final title = const HtmlEscape().convert(exam.title);
  return template
      .replaceFirstMapped('__TITLE__', (_) => title)
      .replaceFirstMapped('/*EXAM_JSON*/{}', (_) => json);
}

// ======================= قراءة رموز QR =======================

class ScanSubmission {
  final String code;
  final String variant;
  final String name;
  final Map<String, String> answers;
  final int seconds;
  const ScanSubmission({
    required this.code,
    required this.variant,
    required this.name,
    required this.answers,
    required this.seconds,
  });
}

enum ScanStatus { invalid, partial, complete }

class ScanFeed {
  final ScanStatus status;
  final int have;
  final int total;
  final String? error;
  final ScanSubmission? submission;
  const ScanFeed(this.status,
      {this.have = 0, this.total = 0, this.error, this.submission});
}

/// يجمع أجزاء رموز QR (قد يتوزّع الجواب على عدة رموز) ويفكّ ضغطها.
/// صيغة الرمز: DX1.<رمز الاختبار>.<معرّف التسليم>.<ج>/<ن>.<z|p>.<بيانات base64url>
class ScanAssembler {
  final Map<String, Map<int, String>> _parts = <String, Map<int, String>>{};
  final Map<String, int> _totals = <String, int>{};

  void reset() {
    _parts.clear();
    _totals.clear();
  }

  ScanFeed feed(String raw) {
    final text = raw.trim();
    if (!text.startsWith('DX1.')) {
      return const ScanFeed(ScanStatus.invalid,
          error: 'هذا الرمز ليس من اختبارات التطبيق');
    }
    final h = text.split('.');
    if (h.length != 6) {
      return const ScanFeed(ScanStatus.invalid, error: 'الرمز تالف أو مقطوع');
    }
    final code = h[1];
    final sid = h[2];
    final seq = h[3].split('/');
    final mode = h[4];
    if (seq.length != 2 || (mode != 'z' && mode != 'p')) {
      return const ScanFeed(ScanStatus.invalid, error: 'الرمز تالف');
    }
    final i = int.tryParse(seq[0]);
    final n = int.tryParse(seq[1]);
    if (i == null || n == null || i < 1 || n < 1 || i > n || n > 60) {
      return const ScanFeed(ScanStatus.invalid, error: 'الرمز تالف');
    }
    final key = '$code.$sid.$mode';
    final parts = _parts.putIfAbsent(key, () => <int, String>{});
    if ((_totals[key] ?? n) != n) {
      _parts.remove(key);
      _totals.remove(key);
      return const ScanFeed(ScanStatus.invalid, error: 'أجزاء الرمز غير متطابقة');
    }
    _totals[key] = n;
    parts[i] = h[5];
    if (parts.length < n) {
      return ScanFeed(ScanStatus.partial, have: parts.length, total: n);
    }
    _parts.remove(key);
    _totals.remove(key);
    try {
      final sb = StringBuffer();
      for (var k = 1; k <= n; k++) {
        sb.write(parts[k]);
      }
      List<int> bytes = base64Url.decode(base64Url.normalize(sb.toString()));
      if (mode == 'z') {
        bytes = ZLibCodec(raw: true).decode(bytes);
      }
      final d = jsonDecode(utf8.decode(bytes));
      if (d is! Map) throw const FormatException('bad');
      final a = <String, String>{};
      final am = d['a'];
      if (am is Map) {
        am.forEach((k, v) => a['$k'] = '$v');
      }
      final sub = ScanSubmission(
        code: '${d['c'] ?? code}',
        variant: '${d['v'] ?? 'A'}',
        name: '${d['n'] ?? ''}',
        answers: a,
        seconds: (d['s'] as num?)?.toInt() ?? 0,
      );
      return ScanFeed(ScanStatus.complete,
          have: n, total: n, submission: sub);
    } catch (_) {
      return const ScanFeed(ScanStatus.invalid,
          error: 'تعذّر قراءة البيانات (الرمز تالف)');
    }
  }

  /// للنص الملصوق: عدة أسطر، كل سطر جزء. يرجع آخر نتيجة مهمة.
  ScanFeed feedText(String text) {
    ScanFeed last = const ScanFeed(ScanStatus.invalid,
        error: 'لم يُعثر على بيانات اختبار في النص');
    for (final line in text.split(RegExp(r'[\r\n\s]+'))) {
      if (!line.startsWith('DX1.')) continue;
      last = feed(line);
      if (last.status == ScanStatus.complete) return last;
    }
    return last;
  }
}

// ======================= مطابقة الطالب =======================

/// يبحث عن الطالب باسمه. يرجع أقرب مرشحين (واحد = مطابقة مؤكدة).
List<Student> matchStudents(String name, List<Student> students) {
  final n = normalizeAnswer(name);
  if (n.isEmpty) return <Student>[];
  final exact = students.where((s) => normalizeAnswer(s.name) == n).toList();
  if (exact.isNotEmpty) return exact;
  final tokens = n.split(' ').where((t) => t.length > 1).toSet();
  if (tokens.isEmpty) return <Student>[];
  final scored = <(Student, int)>[];
  for (final s in students) {
    final st = normalizeAnswer(s.name).split(' ').where((t) => t.length > 1).toSet();
    final common = tokens.intersection(st).length;
    // مطابقة قوية: كل كلمات الأقصر موجودة في الأطول (وبحد أدنى كلمتان)
    final shorter = min(tokens.length, st.length);
    if (common >= 2 && common == shorter) scored.add((s, common));
  }
  if (scored.isEmpty) return <Student>[];
  scored.sort((a, b) => b.$2.compareTo(a.$2));
  final top = scored.first.$2;
  return scored.where((e) => e.$2 == top).map((e) => e.$1).toList();
}
