import 'dart:math';

import 'exam_logic.dart' show normalizeAnswer;
import 'exam_models.dart';
import 'models.dart';

// ======================= كشف التكرار والتشابه عند الاستيراد =======================

/// تشابه نصي سؤالين بعد التوحيد العربي: 1 = متطابقان، 0 = لا تشابه.
/// يعتمد على كلمات النص (معامل Dice) فيلتقط إعادة الصياغة الخفيفة
/// واختلاف علامات الترقيم والهمزات والتاء المربوطة.
double questionSimilarity(String a, String b) {
  final na = normalizeAnswer(a);
  final nb = normalizeAnswer(b);
  if (na.isEmpty || nb.isEmpty) return 0;
  if (na == nb) return 1;
  final ta = na.split(' ').where((t) => t.isNotEmpty).toSet();
  final tb = nb.split(' ').where((t) => t.isNotEmpty).toSet();
  if (ta.isEmpty || tb.isEmpty) return 0;
  final common = ta.intersection(tb).length;
  return 2 * common / (ta.length + tb.length);
}

/// حدّ اعتبار السؤالين متشابهين يستحقان تنبيه المستخدم.
const double similarThreshold = 0.78;

/// سؤال مستورد يطابق أو يشابه سؤالاً موجوداً (في البنك أو أسبق منه في النص نفسه).
class ImportDuplicate {
  /// موضع السؤال المستورد في قائمة الاستيراد.
  final int index;
  final Question question;

  /// السؤال المشابه له (من البنك أو من النص المستورد نفسه).
  final Question match;

  /// true إن كان المطابق من بنك الأسئلة الحالي، وfalse إن كان من النص نفسه.
  final bool matchInBank;

  /// نسبة التشابه 0..1 (1 = مكرر تماماً بعد التوحيد).
  final double similarity;

  const ImportDuplicate({
    required this.index,
    required this.question,
    required this.match,
    required this.matchInBank,
    required this.similarity,
  });

  bool get exact => similarity >= 0.999;
}

/// يفحص الأسئلة المستوردة ضد بنك الدورة وضد بعضها، ويرجع قائمة
/// بالمكرر/المتشابه فقط، ليقرر المستخدم قبل الحفظ: تخطي أو حفظ.
List<ImportDuplicate> findImportDuplicates(
  List<Question> imported,
  List<Question> bank,
) {
  final out = <ImportDuplicate>[];
  for (var i = 0; i < imported.length; i++) {
    final q = imported[i];
    Question? best;
    var bestSim = 0.0;
    var bestInBank = true;
    for (final b in bank) {
      final s = questionSimilarity(q.text, b.text);
      if (s > bestSim) {
        best = b;
        bestSim = s;
        bestInBank = true;
      }
    }
    for (var j = 0; j < i; j++) {
      final s = questionSimilarity(q.text, imported[j].text);
      if (s > bestSim) {
        best = imported[j];
        bestSim = s;
        bestInBank = false;
      }
    }
    if (best != null && bestSim >= similarThreshold) {
      out.add(ImportDuplicate(
        index: i,
        question: q,
        match: best,
        matchInBank: bestInBank,
        similarity: bestSim,
      ));
    }
  }
  return out;
}

// ======================= إحصاء الصعوبة الفعلية =======================

/// أداء الطلاب الفعلي في سؤال واحد، محسوب من نتائج الاختبارات المحفوظة.
class QuestionStats {
  /// عدد مرات ظهور السؤال في نتائج مصححة (المقالي غير المصحح لا يُحسب).
  final int attempts;

  /// عدد الإجابات الكاملة الدرجة.
  final int fullCorrect;

  /// مجموع نسب الدرجة المحققة (earned ÷ points) عبر المحاولات.
  final double ratioSum;

  const QuestionStats({
    this.attempts = 0,
    this.fullCorrect = 0,
    this.ratioSum = 0,
  });

  /// نسبة الإجابات الصحيحة كاملة الدرجة.
  double get correctPercent =>
      attempts == 0 ? 0 : fullCorrect * 100 / attempts;

  /// متوسط نسبة الدرجة المحققة (يأخذ الإجابة الجزئية في المقالي بالحسبان).
  double get averagePercent => attempts == 0 ? 0 : ratioSum * 100 / attempts;

  /// الصعوبة الفعلية بحسب نسبة الصحيحة: 1 سهل، 2 متوسط، 3 صعب.
  int get actualDifficulty {
    final p = correctPercent;
    if (p >= 80) return 1;
    if (p >= 50) return 2;
    return 3;
  }
}

/// يحسب إحصاء كل سؤال من اختبارات الدورة ونتائجها المحفوظة.
/// مفتاح الخريطة = رقم السؤال في البنك (وهو نفسه المحفوظ في نسخة الاختبار).
/// النتائج اليدوية بلا درجات لكل سؤال تُتجاهل تلقائياً لأن earned فارغة.
Map<int, QuestionStats> computeQuestionStats(
  List<Exam> exams,
  List<ExamResult> results,
) {
  final byExam = <int, List<ExamResult>>{};
  for (final r in results) {
    byExam.putIfAbsent(r.examId, () => <ExamResult>[]).add(r);
  }
  final acc = <int, List<double>>{}; // id -> [attempts, full, ratioSum]
  for (final e in exams) {
    final rs = byExam[e.id];
    if (rs == null || rs.isEmpty) continue;
    for (final q in e.items) {
      final id = q.id;
      if (id == null || q.points <= 0) continue;
      for (final r in rs) {
        if (!r.earned.containsKey('$id')) continue;
        final earned = r.earned['$id'];
        if (earned == null) continue; // مقالي ينتظر التصحيح
        final a = acc.putIfAbsent(id, () => <double>[0, 0, 0]);
        a[0] += 1;
        if (earned >= q.points) a[1] += 1;
        a[2] += (earned / q.points).clamp(0, 1).toDouble();
      }
    }
  }
  return <int, QuestionStats>{
    for (final e in acc.entries)
      e.key: QuestionStats(
        attempts: e.value[0].round(),
        fullCorrect: e.value[1].round(),
        ratioSum: e.value[2],
      ),
  };
}

// ======================= التوليد المتوازن =======================

String _topicKey(Question q) =>
    q.topic.trim().isEmpty ? 'بدون موضوع' : q.topic.trim();

/// يسحب [n] سؤالاً من [pool] موزعة بالتناوب على الموضوعات،
/// وداخل الموضوع يفضّل مستوى الصعوبة الأقل تمثيلاً في المختار حتى الآن،
/// فلا يهيمن موضوع واحد أو مستوى واحد على الاختبار.
List<Question> pickBalanced(List<Question> pool, int n, Random rnd) {
  if (n <= 0 || pool.isEmpty) return <Question>[];
  final byTopic = <String, List<Question>>{};
  for (final q in pool) {
    byTopic.putIfAbsent(_topicKey(q), () => <Question>[]).add(q);
  }
  final topics = byTopic.keys.toList()..shuffle(rnd);
  for (final t in topics) {
    byTopic[t]!.shuffle(rnd);
  }
  final picked = <Question>[];
  final diffCount = <int, int>{1: 0, 2: 0, 3: 0};
  var progressed = true;
  while (picked.length < n && progressed) {
    progressed = false;
    for (final t in topics) {
      if (picked.length >= n) break;
      final group = byTopic[t]!;
      if (group.isEmpty) continue;
      // داخل الموضوع: السؤال ذو الصعوبة الأقل تمثيلاً حتى الآن.
      var bestIdx = 0;
      for (var i = 1; i < group.length; i++) {
        if ((diffCount[group[i].difficulty] ?? 0) <
            (diffCount[group[bestIdx].difficulty] ?? 0)) {
          bestIdx = i;
        }
      }
      final q = group.removeAt(bestIdx);
      picked.add(q);
      diffCount[q.difficulty] = (diffCount[q.difficulty] ?? 0) + 1;
      progressed = true;
    }
  }
  return picked;
}

/// توزيع أسئلة مختارة على الموضوعات (للمعاينة قبل الاعتماد).
Map<String, int> topicDistribution(List<Question> qs) {
  final out = <String, int>{};
  for (final q in qs) {
    out[_topicKey(q)] = (out[_topicKey(q)] ?? 0) + 1;
  }
  return out;
}

/// توزيع أسئلة مختارة على مستويات الصعوبة 1..3 (للمعاينة قبل الاعتماد).
Map<int, int> difficultyDistribution(List<Question> qs) {
  final out = <int, int>{1: 0, 2: 0, 3: 0};
  for (final q in qs) {
    out[q.difficulty] = (out[q.difficulty] ?? 0) + 1;
  }
  return out;
}
