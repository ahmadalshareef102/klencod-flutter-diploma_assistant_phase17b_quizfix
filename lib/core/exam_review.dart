import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'exam_logic.dart';
import 'exam_models.dart';
import 'models.dart';
import 'pdf_rtl.dart';

/// مراجعة أسئلة الطالب المحفوظة: نص وPDF للطالب.
///
/// البيانات محفوظة أصلاً دون تغيير مخطط: أسئلة الاختبار لقطة في
/// exams.items، وإجابة الطالب ودرجة كل سؤال في exam_results
/// (answers/earned)، فهذه الدوال تعرضها وتشاركها فقط.

String _statusLabel(QStatus s) {
  switch (s) {
    case QStatus.correct:
      return 'صحيحة';
    case QStatus.partial:
      return 'جزئية';
    case QStatus.wrong:
      return 'خاطئة';
    case QStatus.blank:
      return 'بلا إجابة';
    case QStatus.pending:
      return 'بانتظار التصحيح';
  }
}

/// نص مراجعة جاهز للإرسال للطالب (واتساب أو غيره).
String buildReviewText({
  required Exam exam,
  required String studentName,
  required ExamResult result,
}) {
  final pct = exam.total == 0 ? 0 : result.score / exam.total * 100;
  final b = StringBuffer()
    ..writeln('مراجعة اختبار: ${exam.title}')
    ..writeln('الطالب: $studentName')
    ..writeln(
        'الدرجة: ${fmtNum(result.score)} / ${fmtNum(exam.total)} (${pct.toStringAsFixed(1)}%)')
    ..writeln();
  if (result.manual || result.answers.isEmpty) {
    b.writeln('هذه درجة أُدخلت يدوياً، فلا توجد إجابات محفوظة للمراجعة.');
    return b.toString().trim();
  }
  for (var i = 0; i < exam.items.length; i++) {
    final q = exam.items[i];
    final k = '${q.id ?? 0}';
    final ans = result.answers[k];
    final earned = result.earned[k];
    final st = statusOf(q, ans, earned);
    b
      ..writeln(
          'سؤال ${i + 1} (${_statusLabel(st)} — ${earned == null ? '—' : fmtNum(earned)}/${fmtNum(q.points)}): ${q.text}')
      ..writeln('إجابتك: ${studentAnswerText(q, ans)}');
    if (q.type != QType.essay &&
        (st == QStatus.wrong || st == QStatus.blank)) {
      b.writeln('الإجابة الصحيحة: ${q.answerDisplay}');
    }
    b.writeln();
  }
  return b.toString().trim();
}

/// PDF مراجعة للطالب: جدول مدمج أنيق (المرحلة 16) بدل بطاقات كبيرة،
/// حتى تخرج مراجعة اختبار 40-50 سؤالاً في ورقتين كحد أقصى عند الطباعة.
/// الأعمدة من اليمين: م، السؤال، إجابتك، الإجابة الصحيحة، الدرجة.
/// النصوص كاملة دون قصّ؛ الصف يتمدد بسطور السؤال والإجابة عند الحاجة.
Future<Uint8List> buildReviewPdf({
  required String institute,
  required Exam exam,
  required String studentName,
  required ExamResult result,
}) async {
  final theme = pw.ThemeData.withFont(
    base: pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Regular.ttf')),
    bold: pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Bold.ttf')),
  );
  const navy = PdfColor.fromInt(0xFF2F5496);
  const soft = PdfColor.fromInt(0xFFDBE5F1);
  pw.Widget t(String s,
          {double size = 9,
          bool bold = false,
          PdfColor? color,
          pw.TextAlign align = pw.TextAlign.right}) =>
      pw.Text(s,
          textAlign: align,
          textDirection: pw.TextDirection.rtl,
          style: pw.TextStyle(
              fontSize: size,
              height: 1.25,
              fontWeight: bold ? pw.FontWeight.bold : null,
              color: color));
  pw.Widget cell(pw.Widget child,
          {pw.Alignment align = pw.Alignment.centerRight}) =>
      pw.Container(
        alignment: align,
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 3.5),
        child: child,
      );
  final pct = exam.total == 0 ? 0 : result.score / exam.total * 100;
  final manual = result.manual || result.answers.isEmpty;
  var correct = 0, wrong = 0, blank = 0, partial = 0, pending = 0;
  if (!manual) {
    for (final q in exam.items) {
      final k = '${q.id ?? 0}';
      switch (statusOf(q, result.answers[k], result.earned[k])) {
        case QStatus.correct:
          correct++;
        case QStatus.wrong:
          wrong++;
        case QStatus.blank:
          blank++;
        case QStatus.partial:
          partial++;
        case QStatus.pending:
          pending++;
      }
    }
  }
  final doc = pw.Document(title: 'مراجعة ${exam.title}', author: institute);
  doc.addPage(pw.MultiPage(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 24, 28, 26),
      theme: theme,
      textDirection: pw.TextDirection.rtl,
    ),
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    footer: (ctx) => pw.Center(
      child: t('صفحة ${ctx.pageNumber} من ${ctx.pagesCount}',
          size: 8, color: PdfColors.grey600, align: pw.TextAlign.center),
    ),
    build: (ctx) => <pw.Widget>[
      pw.Center(
          child: t(institute, size: 10.5, bold: true, color: navy,
              align: pw.TextAlign.center)),
      pw.SizedBox(height: 2),
      pw.Center(
          child: t('مراجعة اختبار: ${exam.title}',
              size: 15, bold: true, color: navy, align: pw.TextAlign.center)),
      pw.SizedBox(height: 3),
      pw.Center(
          child: t(
              'الطالب: $studentName   |   الدرجة: ${fmtNum(result.score)} / ${fmtNum(exam.total)} (${pct.toStringAsFixed(1)}%)',
              size: 10,
              bold: true,
              align: pw.TextAlign.center)),
      if (!manual) ...<pw.Widget>[
        pw.SizedBox(height: 2),
        pw.Center(
            child: t(
                'صحيحة: $correct   |   خاطئة: $wrong   |   بلا إجابة: $blank'
                '${partial > 0 ? '   |   جزئية: $partial' : ''}'
                '${pending > 0 ? '   |   بانتظار التصحيح: $pending' : ''}   |   الأسئلة: ${exam.items.length}',
                size: 8.5,
                color: PdfColors.grey700,
                align: pw.TextAlign.center)),
      ],
      pw.SizedBox(height: 8),
      if (manual)
        t('هذه درجة أُدخلت يدوياً، فلا توجد إجابات محفوظة للمراجعة.',
            size: 10)
      else
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.6),
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
          // عروض منطقية من اليمين: م، السؤال، إجابتك، الصحيحة، الدرجة.
          columnWidths: rtlFlexWidths(const <double>[0.5, 4.4, 1.9, 1.9, 1.05])
              .map((k, v) => MapEntry(k, pw.FlexColumnWidth(v))),
          children: <pw.TableRow>[
            pw.TableRow(
              repeat: true,
              decoration: const pw.BoxDecoration(color: navy),
              children: rtlPhysical(<pw.Widget>[
                cell(t('م', bold: true, color: PdfColors.white,
                    align: pw.TextAlign.center),
                    align: pw.Alignment.center),
                cell(t('السؤال', bold: true, color: PdfColors.white)),
                cell(t('إجابتك', bold: true, color: PdfColors.white)),
                cell(t('الإجابة الصحيحة', bold: true, color: PdfColors.white)),
                cell(t('الدرجة', bold: true, color: PdfColors.white,
                    align: pw.TextAlign.center),
                    align: pw.Alignment.center),
              ]),
            ),
            for (var i = 0; i < exam.items.length; i++)
              _reviewRow(i, exam, result, t, cell, navy, soft),
          ],
        ),
    ],
  ));
  return doc.save();
}

pw.TableRow _reviewRow(
  int i,
  Exam exam,
  ExamResult result,
  pw.Widget Function(String,
          {double size, bool bold, PdfColor? color, pw.TextAlign align})
      t,
  pw.Widget Function(pw.Widget, {pw.Alignment align}) cell,
  PdfColor navy,
  PdfColor soft,
) {
  final q = exam.items[i];
  final k = '${q.id ?? 0}';
  final ans = result.answers[k];
  final earned = result.earned[k];
  final st = statusOf(q, ans, earned);
  final stColor = switch (st) {
    QStatus.correct => PdfColors.green800,
    QStatus.wrong => PdfColors.red800,
    QStatus.partial => PdfColors.orange800,
    QStatus.blank => PdfColors.grey700,
    QStatus.pending => PdfColors.grey700,
  };
  final showCorrect = q.type != QType.essay &&
      (st == QStatus.wrong || st == QStatus.blank);
  return pw.TableRow(
    decoration: i.isOdd ? pw.BoxDecoration(color: soft) : null,
    children: rtlPhysical(<pw.Widget>[
      cell(t('${i + 1}', bold: true, color: navy, align: pw.TextAlign.center),
          align: pw.Alignment.center),
      cell(t(q.text)),
      cell(t(studentAnswerText(q, ans), bold: true, color: stColor)),
      cell(showCorrect
          ? t(q.answerDisplay, bold: true, color: PdfColors.green800)
          : t('—', color: PdfColors.grey500, align: pw.TextAlign.center)),
      cell(
          pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            children: <pw.Widget>[
              t('${earned == null ? '—' : fmtNum(earned)}/${fmtNum(q.points)}',
                  bold: true, align: pw.TextAlign.center),
              t(_statusLabel(st),
                  size: 7.5, color: stColor, align: pw.TextAlign.center),
            ],
          ),
          align: pw.Alignment.center),
    ]),
  );
}
