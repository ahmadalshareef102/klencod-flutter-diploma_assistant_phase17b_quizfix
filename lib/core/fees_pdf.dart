import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'fees.dart';
import 'pdf_rtl.dart';

const PdfColor _navy = PdfColor.fromInt(0xFF2D3A8C);
const PdfColor _softNavy = PdfColor.fromInt(0xFF5A67B8);
const PdfColor _grey = PdfColor.fromInt(0xFF8A8A8A);

Future<pw.ThemeData> _theme() async => pw.ThemeData.withFont(
      base: pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Regular.ttf')),
      bold: pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Bold.ttf')),
    );

pw.Widget _t(
  String s, {
  double size = 11,
  bool bold = false,
  PdfColor color = PdfColors.black,
  pw.TextAlign align = pw.TextAlign.right,
  bool rtl = true,
}) =>
    pw.Text(
      s,
      textAlign: align,
      textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      style: pw.TextStyle(
        fontSize: size,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        color: color,
      ),
    );

String _dmy(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${d.day} / ${d.month} / ${d.year} م';
}

// ═════════════════════════════ سند القبض ═════════════════════════════
// الخلفية (assets/receipt/receipt_bg.jpg) هي صورة السند نفسها بعد محو خانات القيم،
// وتُكتب فوقها القيم نصاً حياً بإحداثيات الصورة (886×621 بكسل).

const double _w = 595.28; // A5 أفقي
const double _h = 419.53;
double _sx(num v) => v * _w / 886;
double _sy(num v) => v * _h / 621;

const PdfColor _ink = PdfColor.fromInt(0xFF1F2A6B);

pw.Widget _at(num l, num t, num w, num h, pw.Widget child) => pw.Positioned(
      left: _sx(l),
      top: _sy(t),
      child: pw.SizedBox(width: _sx(w), height: _sy(h), child: child),
    );

/// نص قيمة داخل صندوق، يصغَّر تلقائياً إن طال.
pw.Widget _val(
  String s, {
  double size = 13,
  pw.Alignment align = pw.Alignment.center,
  bool rtl = true,
}) =>
    pw.FittedBox(
      fit: pw.BoxFit.scaleDown,
      alignment: align,
      child: _t(s, size: size, bold: true, color: _ink, rtl: rtl),
    );

Future<Uint8List> buildReceiptPdf({
  required Payment payment,
  required String studentName,
  required double? remainingAfter,
}) async {
  final doc = pw.Document();
  final theme = await _theme();
  final bg = (await rootBundle.load('assets/receipt/receipt_bg.jpg'))
      .buffer
      .asUint8List();
  final amount = fmtMoney(payment.amount);
  final cash = payment.method.contains('نقد');
  final check = payment.method.contains('شيك');
  final from = payment.receivedFrom.isNotEmpty ? payment.receivedFrom : studentName;
  final date = _dmyShort(payment.date);

  // حلقة ذهبية حول وسيلة الدفع المختارة
  pw.Widget ring(num l, num t, num w, num h) => _at(
        l,
        t,
        w,
        h,
        pw.Container(
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: const PdfColor.fromInt(0xFFF5C242), width: 2),
            borderRadius: pw.BorderRadius.circular(20),
          ),
        ),
      );

  doc.addPage(pw.Page(
    pageTheme: pw.PageTheme(
      pageFormat: const PdfPageFormat(_w, _h),
      margin: pw.EdgeInsets.zero,
      theme: theme,
      textDirection: pw.TextDirection.rtl,
    ),
    build: (ctx) => pw.SizedBox(
      width: _w,
      height: _h,
      child: pw.Stack(
        children: <pw.Widget>[
          pw.Positioned(
            left: 0,
            top: 0,
            child: pw.SizedBox(
              width: _w,
              height: _h,
              child: pw.Image(pw.MemoryImage(bg), fit: pw.BoxFit.fill),
            ),
          ),
          if (cash) ring(509, 178, 56, 40),
          if (check) ring(297, 176, 58, 40),
          _at(699, 164, 68, 28, _val(amount, size: 12)),
          _at(699, 205, 66, 28, _val(payment.currency, size: 11)),
          _at(40, 154, 78, 28, _val('${payment.receiptNo}', size: 13)),
          _at(48, 205, 80, 26, _val(date, size: 10)),
          _at(210, 254, 468, 22,
              _val(from, size: 13, align: pw.Alignment.centerRight)),
          _at(200, 306, 470, 24,
              _val(amountWordsBody(payment.amount, payment.currency),
                  size: 12.5, align: pw.Alignment.centerRight)),
          _at(58, 346, 630, 22,
              _val(payment.purpose.isEmpty ? 'رسوم دراسية' : payment.purpose,
                  size: 12.5, align: pw.Alignment.centerRight)),
          _at(50, 388, 70, 26, _val(date, size: 9)),
          _at(
            58,
            440,
            68,
            24,
            _val(remainingAfter == null ? '' : fmtMoney(remainingAfter), size: 11),
          ),
        ],
      ),
    ),
  ));
  return doc.save();
}

String _dmyShort(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${d.day}/${d.month}/${d.year} م';
}

// ═════════════════════════════ كشف حساب طالب ═════════════════════════════

Future<Uint8List> buildStudentStatementPdf({
  required String institute,
  required String studentName,
  required String cohortName,
  required String currency,
  required FeeSummary fee,
  required List<Payment> payments,
}) async {
  final doc = pw.Document();
  final theme = await _theme();

  pw.Widget c(String s, {bool head = false, bool bold = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        child: pw.Center(
          child: _t(s,
              size: 10,
              bold: head || bold,
              color: head ? PdfColors.white : PdfColors.black,
              align: pw.TextAlign.center),
        ),
      );

  final rows = payments.reversed.toList();
  doc.addPage(pw.MultiPage(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(36, 32, 36, 32),
      theme: theme,
      textDirection: pw.TextDirection.rtl,
    ),
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    build: (ctx) => <pw.Widget>[
      pw.Center(child: _t(institute, size: 13, bold: true, color: _navy)),
      pw.SizedBox(height: 4),
      pw.Center(child: _t('كشف حساب رسوم الطالب', size: 18, bold: true, color: _navy)),
      pw.SizedBox(height: 8),
      _t('الطالب: $studentName', size: 12, bold: true),
      _t('الدفعة: $cohortName', size: 11),
      pw.SizedBox(height: 8),
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.black, width: 0.8),
        children: <pw.TableRow>[
          // من اليمين: إجمالي الرسوم، الخصم، المستحق، المدفوع، المتبقي.
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: _navy),
            children: rtlPhysical(<pw.Widget>[
              c('إجمالي الرسوم', head: true),
              c('الخصم', head: true),
              c('المستحق', head: true),
              c('المدفوع', head: true),
              c('المتبقي', head: true),
            ]),
          ),
          pw.TableRow(
              children: rtlPhysical(<pw.Widget>[
            c(fmtMoney(fee.gross)),
            c(fmtMoney(fee.discount)),
            c(fmtMoney(fee.due), bold: true),
            c(fmtMoney(fee.paid), bold: true),
            c(fmtMoney(fee.remaining), bold: true),
          ])),
        ],
      ),
      pw.SizedBox(height: 4),
      _t('العملة: $currency', size: 9),
      pw.SizedBox(height: 12),
      _t('الدفعات المستلمة', size: 12, bold: true, color: _navy),
      pw.SizedBox(height: 4),
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.black, width: 0.8),
        // عروض منطقية من اليمين: م، السند، التاريخ، المبلغ، الطريقة، البيان.
        columnWidths: rtlFlexWidths(const <double>[0.7, 1.2, 1.5, 1.5, 1.2, 3])
            .map((k, v) => MapEntry(k, pw.FlexColumnWidth(v))),
        children: <pw.TableRow>[
          pw.TableRow(
            repeat: true,
            decoration: const pw.BoxDecoration(color: _navy),
            children: rtlPhysical(<pw.Widget>[
              c('م', head: true),
              c('رقم السند', head: true),
              c('التاريخ', head: true),
              c('المبلغ', head: true),
              c('الطريقة', head: true),
              c('البيان', head: true),
            ]),
          ),
          for (var i = 0; i < rows.length; i++)
            pw.TableRow(
                children: rtlPhysical(<pw.Widget>[
              c('${i + 1}'),
              c('${rows[i].receiptNo}'),
              c(_dmy(rows[i].date)),
              c(fmtMoney(rows[i].amount)),
              c(rows[i].method),
              c(rows[i].purpose),
            ])),
        ],
      ),
      pw.SizedBox(height: 14),
      _t(
        fee.settled
            ? 'الحالة: مسدَّد بالكامل'
            : 'الحالة: المتبقي ${fmtMoney(fee.remaining)} $currency',
        size: 11,
        bold: true,
        color: fee.settled ? PdfColors.green800 : PdfColors.red800,
      ),
    ],
  ));
  return doc.save();
}

// ═════════════════════════════ كشف رسوم الدفعة ═════════════════════════════

class FeeSheetRow {
  final int number;
  final String name;
  final FeeSummary fee;
  const FeeSheetRow(this.number, this.name, this.fee);
}

Future<Uint8List> buildCohortFeesPdf({
  required String institute,
  required String cohortName,
  required String currency,
  required List<FeeSheetRow> rows,
  bool debtorsOnly = false,
}) async {
  final doc = pw.Document();
  final theme = await _theme();

  pw.Widget c(String s, {bool head = false, bool bold = false, pw.Alignment? al}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        child: pw.Align(
          alignment: al ?? pw.Alignment.center,
          child: _t(s,
              size: 10,
              bold: head || bold,
              color: head ? PdfColors.white : PdfColors.black,
              align: pw.TextAlign.center),
        ),
      );

  final list = debtorsOnly
      ? rows.where((r) => r.fee.hasFee && r.fee.remaining > 0).toList()
      : rows;
  double sum(double Function(FeeSummary) f) =>
      list.fold<double>(0, (a, r) => a + f(r.fee));

  String status(FeeSummary f) {
    if (!f.hasFee) return 'لم تُحدَّد الرسوم';
    if (f.remaining <= 0) return 'مسدَّد';
    if (f.paid > 0) return 'جزئي';
    return 'لم يسدّد';
  }

  doc.addPage(pw.MultiPage(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(32, 30, 32, 30),
      theme: theme,
      textDirection: pw.TextDirection.rtl,
    ),
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    build: (ctx) => <pw.Widget>[
      pw.Center(child: _t(institute, size: 13, bold: true, color: _navy)),
      pw.SizedBox(height: 4),
      pw.Center(
        child: _t(
          debtorsOnly ? 'كشف المتأخرين عن السداد — $cohortName' : 'كشف رسوم الدراسة — $cohortName',
          size: 17,
          bold: true,
          color: _navy,
        ),
      ),
      pw.SizedBox(height: 3),
      pw.Center(child: _t('العملة: $currency', size: 9)),
      pw.SizedBox(height: 10),
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.black, width: 0.8),
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
        // عروض منطقية من اليمين: م، الاسم، المستحق، المدفوع، المتبقي، الحالة.
        columnWidths:
            rtlFlexWidths(const <double>[0.7, 3.6, 1.6, 1.6, 1.6, 1.5])
                .map((k, v) => MapEntry(k, pw.FlexColumnWidth(v))),
        children: <pw.TableRow>[
          pw.TableRow(
            repeat: true,
            decoration: const pw.BoxDecoration(color: _navy),
            children: rtlPhysical(<pw.Widget>[
              c('م', head: true),
              c('اسم الطالب', head: true),
              c('المستحق', head: true),
              c('المدفوع', head: true),
              c('المتبقي', head: true),
              c('الحالة', head: true),
            ]),
          ),
          for (final r in list)
            pw.TableRow(
                children: rtlPhysical(<pw.Widget>[
              c('${r.number}'),
              c(r.name, al: pw.Alignment.centerRight),
              c(fmtMoney(r.fee.due)),
              c(fmtMoney(r.fee.paid)),
              c(r.fee.hasFee ? fmtMoney(r.fee.remaining) : '—', bold: true),
              c(status(r.fee)),
            ])),
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFDBE5F1)),
            children: rtlPhysical(<pw.Widget>[
              c(''),
              c('الإجمالي', bold: true),
              c(fmtMoney(sum((f) => f.due)), bold: true),
              c(fmtMoney(sum((f) => f.paid)), bold: true),
              c(fmtMoney(sum((f) => f.hasFee ? f.remaining : 0)), bold: true),
              c(''),
            ]),
          ),
        ],
      ),
    ],
  ));
  return doc.save();
}
