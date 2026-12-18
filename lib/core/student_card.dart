import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'models.dart';

/// المرحلة 13: بطاقة طالب QR للحضور.
/// الرمز يحمل معرّفات فقط (دفعة/طالب/رقم) مع رقم تحقق،
/// ولا يحمل اسماً ولا هاتفاً ولا أي بيانات حساسة،
/// فيُمسح بماسح الكاميرا الموجود أصلاً (mobile_scanner).

const String studentCardPrefix = 'DIPSTU1';

int _check(int cohortId, int studentId, int number) =>
    (cohortId * 31 + studentId * 17 + number * 7) % 97;

String studentCardPayload(Student s) {
  final id = s.id ?? 0;
  final cc = _check(s.cohortId, id, s.number).toString().padLeft(2, '0');
  return '$studentCardPrefix:${s.cohortId}:$id:${s.number}:$cc';
}

class StudentCardRef {
  final int cohortId;
  final int studentId;
  final int number;
  const StudentCardRef(this.cohortId, this.studentId, this.number);
}

/// يفك رمز بطاقة طالب، ويرجع null لأي رمز آخر (اختبار مثلاً)
/// أو رمز عبث به (رقم التحقق لا يطابق).
StudentCardRef? parseStudentCardPayload(String raw) {
  final parts = raw.trim().split(':');
  if (parts.length != 5 || parts[0] != studentCardPrefix) return null;
  final cohortId = int.tryParse(parts[1]);
  final studentId = int.tryParse(parts[2]);
  final number = int.tryParse(parts[3]);
  final cc = int.tryParse(parts[4]);
  if (cohortId == null || studentId == null || number == null || cc == null) {
    return null;
  }
  if (_check(cohortId, studentId, number) != cc) return null;
  return StudentCardRef(cohortId, studentId, number);
}

/// بطاقات كل طلاب الدفعة PDF للطباعة والقص: بطاقتان في الصف،
/// وخطوط قص متقطعة حول كل بطاقة.
Future<Uint8List> buildStudentCardsPdf({
  required String institute,
  required String cohortName,
  required List<Student> students,
}) async {
  final base = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Cairo-Regular.ttf'));
  final bold =
      pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  final theme = pw.ThemeData.withFont(base: base, bold: bold);
  final doc = pw.Document(title: 'بطاقات طلاب $cohortName', author: institute);

  pw.Widget txt(String s,
          {double size = 11, bool b = true, PdfColor color = PdfColors.black}) =>
      pw.Text(
        s,
        textAlign: pw.TextAlign.center,
        textDirection: pw.TextDirection.rtl,
        maxLines: 2,
        overflow: pw.TextOverflow.clip,
        style: pw.TextStyle(
          fontSize: size,
          fontWeight: b ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color,
        ),
      );

  pw.Widget card(Student s) => pw.Container(
        width: 248,
        height: 168,
        padding: const pw.EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(
            color: const PdfColor.fromInt(0xFF2F5496),
            width: 1.2,
            style: pw.BorderStyle.dashed,
          ),
          borderRadius: pw.BorderRadius.circular(12),
        ),
        child: pw.Row(
          children: <pw.Widget>[
            pw.BarcodeWidget(
              barcode: pw.Barcode.qrCode(),
              data: studentCardPayload(s),
              width: 104,
              height: 104,
              drawText: false,
            ),
            pw.SizedBox(width: 10),
            pw.Expanded(
              child: pw.Column(
                mainAxisAlignment: pw.MainAxisAlignment.center,
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: <pw.Widget>[
                  txt(institute,
                      size: 9,
                      b: false,
                      color: const PdfColor.fromInt(0xFF2F5496)),
                  pw.SizedBox(height: 4),
                  txt(s.name, size: 14),
                  pw.SizedBox(height: 4),
                  txt('رقم الطالب: ${s.number}', size: 11),
                  txt(cohortName, size: 10, b: false),
                  pw.SizedBox(height: 4),
                  txt('بطاقة حضور — امسح الرمز عند الدخول',
                      size: 8, b: false, color: PdfColors.grey700),
                ],
              ),
            ),
          ],
        ),
      );

  doc.addPage(pw.MultiPage(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 28),
      theme: theme,
      textDirection: pw.TextDirection.rtl,
    ),
    build: (ctx) => <pw.Widget>[
      pw.Center(child: txt('بطاقات طلاب $cohortName', size: 16)),
      pw.SizedBox(height: 4),
      pw.Center(
        child: txt('اطبع ثم قصّ على الخطوط المتقطعة، وبطاقة لكل طالب',
            size: 10, b: false, color: PdfColors.grey700),
      ),
      pw.SizedBox(height: 14),
      pw.Wrap(
        spacing: 14,
        runSpacing: 14,
        children: <pw.Widget>[for (final s in students) card(s)],
      ),
    ],
  ));
  return doc.save();
}
