import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'models.dart';
import 'student_card.dart';

/// المرحلة 14: بطاقة هوية الطالب بستة قوالب.
/// كل قالب يحمل QR الحضور نفسه من المرحلة 13 (studentCardPayload)
/// حتى تعمل البطاقة المطبوعة لمسح الحضور مباشرة.
/// أبعاد البطاقة قياسية CR80: 85.6 × 53.98 مم.

const double idCardW = 85.6 * PdfPageFormat.mm;
const double idCardH = 53.98 * PdfPageFormat.mm;

bool idTemplateIsPortrait(int template) => template >= 4;

class IdCardData {
  final String institute;
  final Uint8List? logoBytes;
  final String cohortName;
  final String department;
  final Student student;
  final Uint8List? photoBytes;
  const IdCardData({
    required this.institute,
    this.logoBytes,
    required this.cohortName,
    this.department = '',
    required this.student,
    this.photoBytes,
  });
}

const PdfColor _navy = PdfColor.fromInt(0xFF1E3A5F);
const PdfColor _blue = PdfColor.fromInt(0xFF2F5496);
const PdfColor _red = PdfColor.fromInt(0xFFC00000);
const PdfColor _orange = PdfColor.fromInt(0xFFF59E0B);
const PdfColor _cream = PdfColor.fromInt(0xFFFFF8E7);
const PdfColor _ink = PdfColor.fromInt(0xFF1F2937);
const PdfColor _grey = PdfColor.fromInt(0xFF6B7280);
const PdfColor _gold = PdfColor.fromInt(0xFFC99A2C);

pw.Widget _t(String s,
        {double size = 8,
        bool bold = false,
        PdfColor color = _ink,
        pw.TextAlign align = pw.TextAlign.right,
        int maxLines = 1}) =>
    pw.Text(s,
        textAlign: align,
        textDirection: pw.TextDirection.rtl,
        maxLines: maxLines,
        overflow: pw.TextOverflow.clip,
        style: pw.TextStyle(
            fontSize: size,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: color));

pw.Widget _qr(Student s, double size) => pw.Container(
      padding: const pw.EdgeInsets.all(2),
      decoration: pw.BoxDecoration(
          color: PdfColors.white,
          borderRadius: pw.BorderRadius.circular(4)),
      child: pw.BarcodeWidget(
          barcode: pw.Barcode.qrCode(),
          data: studentCardPayload(s),
          width: size,
          height: size,
          drawText: false),
    );

pw.Widget _photo(IdCardData d, double w, double h, {bool circle = false}) {
  final radius = circle ? w / 2 : 6.0;
  if (d.photoBytes != null) {
    return pw.ClipRRect(
      horizontalRadius: radius,
      verticalRadius: radius,
      child: pw.Image(pw.MemoryImage(d.photoBytes!),
          width: w, height: h, fit: pw.BoxFit.cover),
    );
  }
  final initial = d.student.name.trim().isEmpty
      ? '؟'
      : String.fromCharCode(d.student.name.trim().runes.first);
  return pw.Container(
    width: w,
    height: h,
    alignment: pw.Alignment.center,
    decoration: pw.BoxDecoration(
        color: const PdfColor.fromInt(0xFFE0E7FF),
        borderRadius: pw.BorderRadius.circular(radius)),
    child: _t(initial, size: w * 0.42, bold: true, color: _blue,
        align: pw.TextAlign.center),
  );
}

pw.Widget _logo(IdCardData d, double size) => d.logoBytes == null
    ? pw.SizedBox(width: size, height: size)
    : pw.Image(pw.MemoryImage(d.logoBytes!),
        width: size, height: size, fit: pw.BoxFit.contain);

List<pw.Widget> _fields(IdCardData d,
    {double size = 7.5, PdfColor color = _ink, bool phone = true}) {
  final s = d.student;
  final rows = <String>[
    'الرقم: ${s.number}',
    'الدفعة: ${d.cohortName}',
    if (d.department.trim().isNotEmpty) 'القسم: ${d.department}',
    if (phone && s.phone.trim().isNotEmpty) 'الهاتف: ${s.phone}',
  ];
  return <pw.Widget>[
    for (final r in rows)
      pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 2),
          child: _t(r, size: size, color: color)),
  ];
}

/// يبني بطاقة واحدة بالقالب المطلوب (1..6) بأبعاد CR80.
pw.Widget buildIdCardWidget(int template, IdCardData d) {
  final s = d.student;
  switch (template) {
    case 2: // أفقي فاتح
      return pw.Container(
        width: idCardW,
        height: idCardH,
        decoration: pw.BoxDecoration(
            color: PdfColors.white,
            border: pw.Border.all(color: _gold, width: 1.4),
            borderRadius: pw.BorderRadius.circular(10)),
        child: pw.Row(children: <pw.Widget>[
          pw.Container(width: 7, color: _gold),
          pw.Padding(
              padding: const pw.EdgeInsets.all(8),
              child: _photo(d, 62, 78)),
          pw.Expanded(
              child: pw.Padding(
            padding: const pw.EdgeInsets.fromLTRB(4, 8, 2, 8),
            child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: <pw.Widget>[
                  _t(d.institute, size: 8, bold: true, color: _blue),
                  pw.SizedBox(height: 3),
                  _t(s.name, size: 12.5, bold: true, maxLines: 2),
                  pw.SizedBox(height: 3),
                  ..._fields(d),
                ]),
          )),
          pw.Padding(
              padding: const pw.EdgeInsets.all(8), child: _qr(s, 58)),
        ]),
      );
    case 3: // أبيض وأحمر STUDENT CARD
      return pw.Container(
        width: idCardW,
        height: idCardH,
        decoration: pw.BoxDecoration(
            color: PdfColors.white,
            border: pw.Border.all(color: _red, width: 1.2),
            borderRadius: pw.BorderRadius.circular(10)),
        child: pw.Stack(children: <pw.Widget>[
          pw.Positioned(
              left: 0,
              bottom: 0,
              child: pw.Container(
                  width: 74,
                  height: 40,
                  decoration: const pw.BoxDecoration(
                      color: _red,
                      borderRadius: pw.BorderRadius.only(
                          topRight: pw.Radius.circular(38),
                          bottomLeft: pw.Radius.circular(10))))),
          pw.Padding(
            padding: const pw.EdgeInsets.all(8),
            child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: <pw.Widget>[
                  pw.Row(children: <pw.Widget>[
                    _logo(d, 22),
                    pw.SizedBox(width: 6),
                    pw.Expanded(
                        child: _t('STUDENT CARD',
                            size: 13,
                            bold: true,
                            color: _red,
                            align: pw.TextAlign.left)),
                    _t(d.institute, size: 7.5, color: _grey),
                  ]),
                  pw.SizedBox(height: 4),
                  pw.Container(
                      color: _red,
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      child: _t(s.name,
                          size: 11, bold: true, color: PdfColors.white)),
                  pw.SizedBox(height: 6),
                  pw.Row(children: <pw.Widget>[
                    _photo(d, 52, 62),
                    pw.SizedBox(width: 8),
                    pw.Expanded(
                        child: pw.Column(
                            crossAxisAlignment:
                                pw.CrossAxisAlignment.stretch,
                            children: _fields(d, size: 8))),
                    _qr(s, 52),
                  ]),
                ]),
          ),
        ]),
      );
    case 4: // عمودي صورة دائرية وشريط أزرق
      return pw.Container(
        width: idCardH,
        height: idCardW,
        decoration: pw.BoxDecoration(
            color: PdfColors.white,
            border: pw.Border.all(color: _blue, width: 1.2),
            borderRadius: pw.BorderRadius.circular(12)),
        child: pw.Column(children: <pw.Widget>[
          pw.Container(
              height: 24,
              color: _navy,
              alignment: pw.Alignment.center,
              padding: const pw.EdgeInsets.symmetric(horizontal: 8),
              child: _t(d.institute,
                  size: 8.5,
                  bold: true,
                  color: PdfColors.white,
                  align: pw.TextAlign.center)),
          pw.SizedBox(height: 6),
          _photo(d, 54, 54, circle: true),
          pw.SizedBox(height: 5),
          pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10),
              child: _t(s.name,
                  size: 12,
                  bold: true,
                  align: pw.TextAlign.center,
                  maxLines: 2)),
          pw.SizedBox(height: 4),
          pw.Container(
              color: _blue,
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              child: _t(d.cohortName,
                  size: 8.5, bold: true, color: PdfColors.white)),
          pw.SizedBox(height: 6),
          pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 16),
              child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: _fields(d, size: 8))),
          pw.Spacer(),
          _qr(s, 46),
          pw.SizedBox(height: 6),
        ]),
      );
    case 5: // عمودي أبيض وأزرق صورة دائرية واسم كبير
      return pw.Container(
        width: idCardH,
        height: idCardW,
        decoration: pw.BoxDecoration(
            color: PdfColors.white,
            border: pw.Border.all(color: _navy, width: 1.2),
            borderRadius: pw.BorderRadius.circular(12)),
        child: pw.Stack(children: <pw.Widget>[
          pw.Positioned(
              right: 0,
              top: 0,
              child: pw.Container(
                  width: 86,
                  height: 52,
                  decoration: const pw.BoxDecoration(
                      color: _navy,
                      borderRadius: pw.BorderRadius.only(
                          bottomLeft: pw.Radius.circular(52),
                          topRight: pw.Radius.circular(12))))),
          pw.Positioned(
              left: 0,
              bottom: 0,
              child: pw.Container(
                  width: 86,
                  height: 52,
                  decoration: const pw.BoxDecoration(
                      color: _blue,
                      borderRadius: pw.BorderRadius.only(
                          topRight: pw.Radius.circular(52),
                          bottomLeft: pw.Radius.circular(12))))),
          pw.Padding(
            padding: const pw.EdgeInsets.all(8),
            child: pw.Column(children: <pw.Widget>[
              pw.SizedBox(height: 8),
              pw.Container(
                  padding: const pw.EdgeInsets.all(3),
                  decoration: pw.BoxDecoration(
                      shape: pw.BoxShape.circle,
                      border: pw.Border.all(color: _navy, width: 2)),
                  child: _photo(d, 62, 62, circle: true)),
              pw.SizedBox(height: 5),
              _t(s.name,
                  size: 12.5,
                  bold: true,
                  color: _navy,
                  align: pw.TextAlign.center,
                  maxLines: 2),
              pw.SizedBox(height: 5),
              pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: _fields(d, size: 8.5)),
              pw.Spacer(),
              pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: <pw.Widget>[_logo(d, 26), _qr(s, 44)]),
              pw.SizedBox(height: 4),
              _t(d.institute, size: 7.5, color: _grey,
                  align: pw.TextAlign.center),
            ]),
          ),
        ]),
      );
    case 6: // عمودي كريمي وبرتقالي STUDENT ID CARD
      return pw.Container(
        width: idCardH,
        height: idCardW,
        decoration: pw.BoxDecoration(
            color: _cream,
            border: pw.Border.all(color: _ink, width: 1.2),
            borderRadius: pw.BorderRadius.circular(12)),
        child: pw.Column(children: <pw.Widget>[
          pw.Container(height: 10, color: _ink),
          pw.SizedBox(height: 6),
          pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: <pw.Widget>[
                _logo(d, 24),
                pw.SizedBox(width: 6),
                _t(d.institute, size: 8.5, bold: true, color: _ink),
              ]),
          pw.SizedBox(height: 6),
          pw.Container(
              decoration: pw.BoxDecoration(
                  color: _orange,
                  borderRadius: pw.BorderRadius.circular(12)),
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 3),
              child: _t('STUDENT ID CARD',
                  size: 9.5, bold: true, color: PdfColors.white)),
          pw.SizedBox(height: 6),
          pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: <pw.Widget>[
                _photo(d, 60, 70),
                pw.SizedBox(width: 10),
                _qr(s, 52),
              ]),
          pw.SizedBox(height: 6),
          pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 14),
              child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: <pw.Widget>[
                    _t('الاسم: ${s.name}', size: 10, bold: true,
                        maxLines: 2),
                    pw.SizedBox(height: 3),
                    ..._fields(d, size: 8),
                  ])),
          pw.Spacer(),
          pw.Container(
              height: 26,
              color: _ink,
              alignment: pw.Alignment.center,
              child: pw.Container(height: 7, color: _orange)),
        ]),
      );
    default: // 1 أفقي كحلي
      return pw.Container(
        width: idCardW,
        height: idCardH,
        decoration: pw.BoxDecoration(
            color: PdfColors.white,
            border: pw.Border.all(color: _navy, width: 1.2),
            borderRadius: pw.BorderRadius.circular(10)),
        child: pw.Column(children: <pw.Widget>[
          pw.Container(
              height: 34,
              color: _navy,
              padding: const pw.EdgeInsets.symmetric(horizontal: 10),
              child: pw.Row(children: <pw.Widget>[
                _logo(d, 24),
                pw.SizedBox(width: 8),
                pw.Expanded(
                    child: _t(d.institute,
                        size: 10, bold: true, color: PdfColors.white)),
                _t('بطاقة هوية طالب',
                    size: 8, color: const PdfColor.fromInt(0xFFF6D47C)),
              ])),
          pw.Container(height: 3, color: _gold),
          pw.Expanded(
              child: pw.Row(children: <pw.Widget>[
            pw.Padding(
                padding: const pw.EdgeInsets.all(8),
                child: _photo(d, 60, 76)),
            pw.Expanded(
                child: pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(2, 8, 2, 6),
              child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: <pw.Widget>[
                    _t(s.name, size: 12.5, bold: true, color: _navy,
                        maxLines: 2),
                    pw.SizedBox(height: 4),
                    ..._fields(d),
                  ]),
            )),
            pw.Padding(
                padding: const pw.EdgeInsets.all(8), child: _qr(s, 56)),
          ])),
          pw.Container(height: 6, color: _navy),
        ]),
      );
  }
}

Future<pw.ThemeData> _theme() async {
  final base =
      pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Regular.ttf'));
  final bold =
      pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  return pw.ThemeData.withFont(base: base, bold: bold);
}

/// بطاقة طالب واحد PDF بمقاس البطاقة نفسه للطباعة/المشاركة.
Future<Uint8List> buildSingleIdCardPdf(int template, IdCardData d) async {
  final portrait = idTemplateIsPortrait(template);
  final doc = pw.Document(
      title: 'بطاقة هوية ${d.student.name}', author: d.institute);
  doc.addPage(pw.Page(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat(
          portrait ? idCardH : idCardW, portrait ? idCardW : idCardH,
          marginAll: 0),
      theme: await _theme(),
      textDirection: pw.TextDirection.rtl,
    ),
    build: (_) => buildIdCardWidget(template, d),
  ));
  return doc.save();
}

/// بطاقات الدفعة كلها بالقالب المختار على A4 للقص بخطوط متقطعة.
Future<Uint8List> buildCohortIdCardsPdf(
    int template, List<IdCardData> cards, String cohortName) async {
  final doc =
      pw.Document(title: 'بطاقات هوية $cohortName', author: 'مساعد الدبلوم');
  doc.addPage(pw.MultiPage(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 28),
      theme: await _theme(),
      textDirection: pw.TextDirection.rtl,
    ),
    build: (_) => <pw.Widget>[
      pw.Center(
          child: _t('بطاقات هوية $cohortName',
              size: 16, bold: true, align: pw.TextAlign.center)),
      pw.SizedBox(height: 4),
      pw.Center(
          child: _t('اطبع ثم قصّ على الخطوط المتقطعة، وبطاقة لكل طالب',
              size: 10, color: _grey, align: pw.TextAlign.center)),
      pw.SizedBox(height: 14),
      pw.Wrap(spacing: 14, runSpacing: 14, children: <pw.Widget>[
        for (final d in cards)
          pw.Container(
            padding: const pw.EdgeInsets.all(4),
            decoration: pw.BoxDecoration(
                border: pw.Border.all(
                    color: _grey, width: 0.8, style: pw.BorderStyle.dashed)),
            child: buildIdCardWidget(template, d),
          ),
      ]),
    ],
  ));
  return doc.save();
}
