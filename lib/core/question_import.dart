import 'models.dart';
import 'utils.dart';

/// نتيجة تحليل نص أسئلة بالجملة.
class QuestionParseResult {
  final List<Question> questions;
  final List<String> errors;
  const QuestionParseResult(this.questions, this.errors);
}

const String questionImportExample = '''س: أي مما يلي يُعد من أنظمة التشغيل؟
أ) Word
ب) Windows
ج) Excel
د) Access
الإجابة: ب
الدرجة: 2
الصعوبة: سهل
الموضوع: مقدمة الحاسوب

---
س: مفتاح Ctrl+C يُستخدم للنسخ
الإجابة: صح

---
س: الامتداد الافتراضي لملفات وورد الحديثة هو ____
الإجابة: docx

---
نوع: مقالي
س: اشرح الفرق بين المجلد والملف.
الدرجة: 5
''';

final RegExp _optionRe =
    RegExp(r'^\s*([أاإبتجحدهوA-Fa-f1-6])\s*[\)\-\.]\s*(.+)$');
final RegExp _fieldRe = RegExp(r'^\s*([^:：]{1,12})\s*[:：]\s*(.*)$');

const Map<String, int> _letterIndex = <String, int>{
  'أ': 0, 'ا': 0, 'إ': 0, 'a': 0, '1': 0,
  'ب': 1, 'b': 1, '2': 1,
  'ج': 2, 'c': 2, '3': 2,
  'د': 3, 'd': 3, '4': 3,
  'ه': 4, 'هـ': 4, 'e': 4, '5': 4,
  'و': 5, 'f': 5, '6': 5,
};

const Set<String> _trueWords = <String>{
  'صح', 'صحيح', 'نعم', 'true', 't', '✓', '√',
};
const Set<String> _falseWords = <String>{
  'خطأ', 'خطا', 'خاطئ', 'خاطئة', 'لا', 'false', 'f', '✗', '×',
};

QType? _typeFromWord(String w) {
  final s = w.trim();
  if (s.isEmpty) return null;
  if (s.contains('متعدد') || s.contains('اختيار')) return QType.mcq;
  if (s.contains('صح') || s.contains('خطأ') || s.contains('خطا')) {
    return QType.tf;
  }
  if (s.contains('فراغ') || s.contains('إكمال') || s.contains('اكمال')) {
    return QType.fill;
  }
  if (s.contains('مقال')) return QType.essay;
  return null;
}

int _difficultyFromWord(String w) {
  final s = w.trim();
  if (s.contains('سه')) return 1;
  if (s.contains('صعب')) return 3;
  final n = int.tryParse(toWesternDigits(s));
  if (n != null && n >= 1 && n <= 3) return n;
  return 2;
}

/// يحلّل نصاً بسيطاً إلى أسئلة. الأسئلة تُفصل بسطر فارغ أو بسطر `---`.
QuestionParseResult parseQuestions(String input, int courseId) {
  final text = toWesternDigits(input.replaceAll('\r', ''));
  final blocks = <List<String>>[];
  var cur = <String>[];
  void flush() {
    if (cur.any((l) => l.trim().isNotEmpty)) blocks.add(cur);
    cur = <String>[];
  }

  for (final line in text.split('\n')) {
    final t = line.trim();
    if (t.isEmpty || RegExp(r'^[-–—_=]{3,}$').hasMatch(t)) {
      flush();
    } else {
      cur.add(line);
    }
  }
  flush();

  final questions = <Question>[];
  final errors = <String>[];

  for (var bi = 0; bi < blocks.length; bi++) {
    final label = 'سؤال ${bi + 1}';
    final qLines = <String>[];
    final options = <String>[];
    String answer = '';
    QType? explicitType;
    double? points;
    int difficulty = 2;
    String topic = '';
    var inOptions = false;

    for (final raw in blocks[bi]) {
      final line = raw.trim();
      final fm = _fieldRe.firstMatch(line);
      final key = fm?.group(1)?.trim() ?? '';
      final val = fm?.group(2)?.trim() ?? '';

      if (fm != null && (key == 'س' || key == 'السؤال' || key.toLowerCase() == 'q')) {
        qLines.add(val);
        inOptions = false;
      } else if (fm != null && (key == 'الإجابة' || key == 'الاجابة' || key == 'الجواب')) {
        answer = val;
        inOptions = false;
      } else if (fm != null && (key == 'الدرجة' || key == 'درجة')) {
        points = double.tryParse(val.replaceAll('،', '.').replaceAll(',', '.'));
      } else if (fm != null && (key == 'الصعوبة' || key == 'المستوى')) {
        difficulty = _difficultyFromWord(val);
      } else if (fm != null &&
          (key == 'الموضوع' || key == 'الفصل' || key == 'الوحدة')) {
        topic = val;
      } else if (fm != null && (key == 'النوع' || key == 'نوع')) {
        explicitType = _typeFromWord(val);
      } else {
        final om = _optionRe.firstMatch(line);
        if (om != null && (qLines.isNotEmpty || options.isNotEmpty)) {
          options.add(om.group(2)!.trim());
          inOptions = true;
        } else if (inOptions && options.isNotEmpty) {
          options[options.length - 1] = '${options.last} $line';
        } else {
          qLines.add(line);
        }
      }
    }

    final qText = qLines.where((l) => l.isNotEmpty).join(' ').trim();
    if (qText.isEmpty) {
      errors.add('$label: نص السؤال مفقود (ابدأه بـ «س:»)');
      continue;
    }

    final ans = answer.trim();
    final ansLower = ans.toLowerCase();
    QType type;
    if (explicitType != null) {
      type = explicitType;
    } else if (options.length >= 2) {
      type = QType.mcq;
    } else if (_trueWords.contains(ansLower) || _falseWords.contains(ansLower)) {
      type = QType.tf;
    } else if (ans.isEmpty) {
      type = QType.essay;
    } else {
      type = QType.fill;
    }

    var stored = '';
    switch (type) {
      case QType.mcq:
        if (options.length < 2) {
          errors.add('$label: الاختيار من متعدد يحتاج خيارين على الأقل');
          continue;
        }
        int? idx = _letterIndex[ansLower] ?? _letterIndex[ans];
        if (idx == null) {
          final i = options.indexWhere((o) => o.trim() == ans);
          if (i >= 0) idx = i;
        }
        if (idx == null || idx >= options.length) {
          errors.add('$label: الإجابة الصحيحة غير واضحة (اكتب حرف الخيار مثل: ب)');
          continue;
        }
        stored = '$idx';
      case QType.tf:
        if (_trueWords.contains(ansLower)) {
          stored = 'true';
        } else if (_falseWords.contains(ansLower)) {
          stored = 'false';
        } else {
          errors.add('$label: الإجابة يجب أن تكون صح أو خطأ');
          continue;
        }
      case QType.fill:
        if (ans.isEmpty) {
          errors.add('$label: إجابة الفراغ مفقودة');
          continue;
        }
        stored = ans;
      case QType.essay:
        stored = ans;
    }

    questions.add(Question(
      courseId: courseId,
      type: type,
      text: qText,
      options: type == QType.mcq ? options : const <String>[],
      answer: stored,
      points: (points != null && points > 0)
          ? points
          : (type == QType.essay ? 5 : 1),
      difficulty: difficulty,
      topic: topic,
    ));
  }

  return QuestionParseResult(questions, errors);
}
