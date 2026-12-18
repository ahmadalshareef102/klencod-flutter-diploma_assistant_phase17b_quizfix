import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'exam_models.dart';
import 'lecture_plan.dart';
import 'models.dart';

/// طباعة أوراق الكوز القصير — كل ورقة A4 فيها 4 كوزات بخطوط قص،
/// وكل كوز لطالب محدد باسمه ورقمه وباركود يربطه بالكوز، وفقاعات
/// تظليل للإجابات وعلامات زوايا سوداء لقراءة الصورة.
/// مواضع الفقاعات والعلامات من هندسة lecture_plan المشتركة مع
/// قارئ التظليل، فلا تنفصل الطباعة عن القراءة.
/// المرحلة 17 (من صورة ورقة فعلية): هوامش آمنة حقيقية — العلامات
/// أبعد عن خطوط القص، ومنطقة الأسئلة والخلايا لا تلامسها، وخلية
/// الخيار بارتفاع يكفي سطرين/ثلاثة كاملة دون قص، ومسافة واضحة بين
/// نص السؤال وخلاياه، وترويسة لا يتداخل فيها اسم الطالب. داخل
/// الفقاعة أبيض والتظليلات فاتحة جداً حتى لا تتأثر قراءة الامتلاء.
/// أوراق النسخ السابقة تُعاد طباعتها من هذه النسخة قبل تصويرها.
/// 17ب: السؤال يجلس فوق خلاياه مباشرة حتى في الكوزات القليلة،
/// وحجم خط الخيار يُختار بمحاكاة التفاف كلماته حتى لا يتجاوز خليته،
/// والسؤال الطويل يصغر خطه بدل أن يُقصّ آخره.

const _navy = PdfColor.fromInt(0xFF2F5496);
const _band = PdfColor.fromInt(0xFFEEF3FA);
const _cell = PdfColor.fromInt(0xFFF4F7FC);
const _rowAlt = PdfColor.fromInt(0xFFF8FAFD);
const _letters = <String>['أ', 'ب', 'ج', 'د'];

Future<pw.ThemeData> _theme() async => pw.ThemeData.withFont(
      base: pw.Font.ttf(
          await rootBundle.load('assets/fonts/Cairo-Regular.ttf')),
      bold:
          pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Bold.ttf')),
    );

pw.Widget _txt(String s,
        {double size = 10,
        bool bold = false,
        PdfColor color = PdfColors.black,
        pw.TextAlign align = pw.TextAlign.right,
        int maxLines = 1}) =>
    pw.Text(
      s,
      textAlign: align,
      textDirection: pw.TextDirection.rtl,
      maxLines: maxLines,
      overflow: pw.TextOverflow.clip,
      style: pw.TextStyle(
        fontSize: size,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        color: color,
      ),
    );

/// حجم خط يناسب عرضاً متاحاً تقديرياً حتى لا يُقصّ النص الطويل
/// (اسم طالب أو خيار إجابة) من ورقة ربع A4 الضيقة. متوسط عرض
/// الحرف العربي في Cairo نحو 0.54 من حجم الخط.
double _fitSize(String text, double base, double min, double avail) {
  final len = text.runes.length;
  if (len == 0) return base;
  final fitted = avail / (len * 0.54);
  if (fitted >= base) return base;
  return fitted < min ? min : fitted;
}


/// يختار حجم خط خيار وعدد أسطره بمحاكاة التفاف كلماته بعرض خليته،
/// حتى لا يتجاوز النص ارتفاع الخلية ولا يلامس سؤال الصف التالي (17ب).
(double, int) _labelLayout(String label, double avail, double cellH) {
  int wrappedLines(double size) {
    final charW = 0.54 * size;
    var lines = 1;
    var lineW = 0.0;
    for (final word in label.split(' ')) {
      final wordW = word.runes.length * charW;
      if (lineW > 0 && lineW + charW + wordW > avail) {
        lines++;
        lineW = wordW;
      } else {
        lineW += (lineW > 0 ? charW : 0) + wordW;
      }
    }
    return lines;
  }

  for (var size = 7.5; size >= 5.0; size -= 0.1) {
    final lines = wrappedLines(size);
    if (lines <= 3 && lines * size * 1.3 <= cellH + 1.5) {
      return (size, lines);
    }
  }
  final lines = wrappedLines(5.0);
  return (5.0, lines > 3 ? 3 : lines);
}

/// ورقة كوز طالب واحد بحجم ربع A4 تماماً، بمواضع مطلقة.
pw.Widget _slip({
  required String institute,
  required String courseName,
  required Exam exam,
  required Student student,
}) {
  final paper = buildPaper(exam, student.id ?? 0);
  final n = paper.length;
  final rowH = (quizQuestionsBottom - quizQuestionsTop) / n;
  final children = <pw.Widget>[];

  // الترويسة في شريط فاتح بين علامتي الزاوية العلويتين: QR يساراً
  // في مربع أبيض، والبيانات يميناً بخط أصغر متوازن.
  children.add(pw.Positioned(
    left: 44,
    top: 14,
    child: pw.Container(
      width: quizSlipW - 88,
      height: 62,
      decoration: pw.BoxDecoration(
        color: _band,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: PdfColors.blueGrey100, width: 0.6),
      ),
    ),
  ));
  children.add(pw.Positioned(
    left: 50,
    top: 20,
    child: pw.Container(
      width: 50,
      height: 50,
      padding: const pw.EdgeInsets.all(3),
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.BarcodeWidget(
        barcode: pw.Barcode.qrCode(),
        data: quizPayload(exam.id ?? 0, student.id ?? 0),
        width: 44,
        height: 44,
        drawText: false,
      ),
    ),
  ));
  const headerW = quizSlipW - 110 - 50;
  final courseLine = 'كوز قصير — $courseName';
  final studentLine = 'الطالب: ${student.name}   رقم: ${student.number}';
  children.add(pw.Positioned(
    left: 110,
    top: 19,
    child: pw.SizedBox(
      width: headerW,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: <pw.Widget>[
          _txt(institute,
              size: _fitSize(institute, 7.5, 6, headerW),
              color: PdfColors.grey700),
          _txt(courseLine,
              size: _fitSize(courseLine, 10.5, 7.5, headerW),
              bold: true,
              color: _navy),
          _txt(exam.title,
              size: _fitSize(exam.title, 8, 6.5, headerW),
              color: PdfColors.grey800),
          _txt(studentLine,
              size: _fitSize(studentLine, 9, 7, headerW), bold: true),
        ],
      ),
    ),
  ));
  const instruction = 'ظلّل دائرة واحدة لكل سؤال بقلم غامق، ولا تظلّل مربعات الزوايا';
  children.add(pw.Positioned(
    left: 44,
    top: 80,
    child: pw.SizedBox(
      width: quizSlipW - 88,
      child: _txt(instruction,
          size: _fitSize(instruction, 7, 6, quizSlipW - 88),
          color: PdfColors.grey700,
          align: pw.TextAlign.center),
    ),
  ));

  // الأسئلة وفقاعاتها: صف متناوب التظليل وخلية لكل خيار
  for (var row = 0; row < n; row++) {
    final pq = paper[row];
    final rowTop = quizQuestionsTop + row * rowH;
    if (row.isOdd) {
      children.add(pw.Positioned(
        left: 36,
        top: rowTop + 0.5,
        child: pw.Container(
          width: quizSlipW - 72,
          height: rowH - 1,
          decoration: pw.BoxDecoration(
            color: _rowAlt,
            borderRadius: pw.BorderRadius.circular(6),
          ),
        ),
      ));
    }
    // السؤال يجلس فوق خلايا خياراته مباشرة (17ب) حتى لا يبتعد عنها
    // في الكوزات القليلة الأسئلة ذات الصفوف الطويلة، ورقمه نص عادي
    // يميناً (لا شارة مصمتة قد تشبه علامة زاوية).
    final cellH = rowH >= 34 ? 22.0 : rowH - 12;
    final qTopRaw = rowH - 11 - cellH / 2 - 12.5;
    final qTop = rowTop + (qTopRaw < 1 ? 1.0 : qTopRaw);
    children.add(pw.Positioned(
      left: quizSlipW - 54,
      top: qTop,
      child: pw.SizedBox(
        width: 16,
        child: _txt('${row + 1}.',
            size: 8.5, bold: true, color: _navy,
            align: pw.TextAlign.center),
      ),
    ));
    children.add(pw.Positioned(
      left: 40,
      top: qTop,
      child: pw.SizedBox(
        width: quizSlipW - 104,
        // سطر واحد بخط متكيف حتى لا ينزل سطر ثانٍ فوق الخلايا.
        child: _txt(pq.question.text,
            size: _fitSize(pq.question.text, n > 8 ? 7.5 : 8.5, 4.6, quizSlipW - 104),
            bold: true),
      ),
    ));
    final opts = pq.displayOptions;
    final segW = (quizOptionsRight - quizOptionsLeft) / opts.length;
    for (var opt = 0; opt < opts.length; opt++) {
      final (nx, ny) =
          quizBubbleCenter(n, row, opt, bubbleCount: opts.length);
      final cx = nx * quizSlipW;
      final cy = ny * quizSlipH;
      // خلية الخيار داخل مقطعها تماماً بارتفاع 22 يكفي سطرين
      // كاملين (وثلاثة للطويل بخط أصغر) دون قص أسفل الخلية.
      final segLeft = cx - segW + 11;
      children.add(pw.Positioned(
        left: segLeft + 2,
        top: cy - cellH / 2,
        child: pw.Container(
          width: segW - 4,
          height: cellH,
          decoration: pw.BoxDecoration(
            color: _cell,
            borderRadius: pw.BorderRadius.circular(6),
            border: pw.Border.all(color: PdfColors.blueGrey100, width: 0.5),
          ),
        ),
      ));
      children.add(pw.Positioned(
        left: cx - quizBubbleRadius,
        top: cy - quizBubbleRadius,
        child: pw.Container(
          width: quizBubbleRadius * 2,
          height: quizBubbleRadius * 2,
          decoration: pw.BoxDecoration(
            color: PdfColors.white,
            shape: pw.BoxShape.circle,
            border: pw.Border.all(color: _navy, width: 1),
          ),
        ),
      ));
      final label = '${_letters[opt]}) ${opts[opt]}';
      final avail = segW - 26;
      // خط متكيف بمحاكاة التفاف الكلمات (17ب): أكبر حجم تبقى أسطره
      // داخل ارتفاع الخلية، حتى لا يُقصّ خيار طويل ولا يلامس ما حوله.
      final (labelSize, labelLines) = _labelLayout(label, avail, cellH);
      children.add(pw.Positioned(
        left: segLeft + 4,
        top: cy - labelLines * labelSize * 0.65,
        child: pw.SizedBox(
          width: avail,
          child: _txt(label, size: labelSize, maxLines: 3),
        ),
      ));
    }
  }

  // علامات الزوايا الأربع تُرسم أخيراً فوق كل شيء (16ب): تظليل الصف
  // الأخير وخلايا خياراته كانا يغطيان جزءاً من العلامتين السفليتين
  // في كوزات 8 و10 أسئلة فينقص امتلاؤهما عن حد قبول قارئ التظليل.
  for (final (nx, ny) in quizMarkCenters()) {
    children.add(pw.Positioned(
      left: nx * quizSlipW - quizMarkSize / 2,
      top: ny * quizSlipH - quizMarkSize / 2,
      child: pw.Container(
          width: quizMarkSize, height: quizMarkSize, color: PdfColors.black),
    ));
  }

  return pw.SizedBox(
    width: quizSlipW,
    height: quizSlipH,
    child: pw.Stack(children: children),
  );
}

/// خطوط قص متقطعة في منتصف الصفحة (بين الكوزات الأربعة).
List<pw.Widget> _cutLines() {
  final out = <pw.Widget>[];
  const pageW = 595.28;
  const pageH = 841.89;
  for (var y = 6.0; y < pageH - 6; y += 12) {
    out.add(pw.Positioned(
      left: pageW / 2 - 0.4,
      top: y,
      child: pw.Container(width: 0.8, height: 6, color: PdfColors.grey500),
    ));
  }
  for (var x = 6.0; x < pageW - 6; x += 12) {
    out.add(pw.Positioned(
      left: x,
      top: pageH / 2 - 0.4,
      child: pw.Container(width: 6, height: 0.8, color: PdfColors.grey500),
    ));
  }
  return out;
}

pw.Page _page(pw.ThemeData theme, List<pw.Widget> slips) {
  // المواضع فيزيائية: ربعان في كل صف، بلا هوامش حتى يكون
  // كل كوز ربع A4 تماماً بعد القص.
  final positions = <(double, double)>[
    (0, 0),
    (quizSlipW, 0),
    (0, quizSlipH),
    (quizSlipW, quizSlipH),
  ];
  return pw.Page(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.zero,
      theme: theme,
    ),
    build: (_) => pw.Stack(children: <pw.Widget>[
      ..._cutLines(),
      for (var i = 0; i < slips.length && i < 4; i++)
        pw.Positioned(
            left: positions[i].$1, top: positions[i].$2, child: slips[i]),
    ]),
  );
}

/// أوراق كوز كل الطلاب: 4 في كل صفحة A4.
Future<Uint8List> buildQuizSheetsPdf({
  required String institute,
  required String courseName,
  required Exam exam,
  required List<Student> students,
}) async {
  final theme = await _theme();
  final doc = pw.Document(title: exam.title, author: institute);
  for (var i = 0; i < students.length; i += 4) {
    final chunk = students.skip(i).take(4).toList();
    doc.addPage(_page(theme, <pw.Widget>[
      for (final s in chunk)
        _slip(
            institute: institute,
            courseName: courseName,
            exam: exam,
            student: s),
    ]));
  }
  return doc.save();
}

/// إعادة طباعة ورقة طالب واحد (غائب مثلاً) بنفس ترتيبه الحتمي.
Future<Uint8List> buildQuizSheetSinglePdf({
  required String institute,
  required String courseName,
  required Exam exam,
  required Student student,
}) async {
  final theme = await _theme();
  final doc = pw.Document(title: exam.title, author: institute);
  doc.addPage(_page(theme, <pw.Widget>[
    _slip(
        institute: institute,
        courseName: courseName,
        exam: exam,
        student: student),
  ]));
  return doc.save();
}
