import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'attendance_utils.dart';
import 'models.dart';
import 'pdf_rtl.dart';
import 'utils.dart';

/// المرحلة 16: كشوفات حضور للطباعة من شاشة الحضور.
/// - كشف حضور مسجل: أسماء RTL وأعمدة أيام ومجاميع ونسبة حضور.
/// - كشف تحضير فارغ: الأسماء وأعمدة أيام فارغة للتحضير اليدوي.
/// الأعمدة من اليمين لليسار كما في كشوفات المرحلة 12.

const _navy = PdfColor.fromInt(0xFF2F5496);
const _soft = PdfColor.fromInt(0xFFDBE5F1);

Future<pw.ThemeData> _theme() async => pw.ThemeData.withFont(
      base: pw.Font.ttf(
          await rootBundle.load('assets/fonts/Cairo-Regular.ttf')),
      bold:
          pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Bold.ttf')),
    );

pw.Widget _t(String s,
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

pw.Widget _cell(pw.Widget child,
        {pw.Alignment align = pw.Alignment.center,
        double vPad = 3}) =>
    pw.Container(
      alignment: align,
      padding: pw.EdgeInsets.symmetric(horizontal: 4, vertical: vPad),
      child: child,
    );

pw.Widget _head(String s) =>
    _cell(_t(s, size: 8.5, bold: true, color: PdfColors.white,
        align: pw.TextAlign.center));

/// رمز الحالة في خلية اليوم (حرف واحد ملوّن، والدليل أسفل الكشف).
(String, PdfColor) _mark(AttStatus? st) => switch (st) {
      AttStatus.present => ('ح', PdfColors.green800),
      AttStatus.absent => ('غ', PdfColors.red800),
      AttStatus.late => ('م', PdfColors.orange800),
      AttStatus.excused => ('ع', PdfColors.blue800),
      null => ('—', PdfColors.grey400),
    };

String _shortDate(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${d.day}/${d.month}';
}

/// كشف حضور مسجل لفترة مختارة (أو كل السجل إن لم تُحدد فترة).
/// الأيام الكثيرة تُقسّم على جداول متتالية (12 يوماً في الجدول)
/// حتى تبقى الأعمدة مقروءة، والمجاميع والنسبة في آخر جدول.
Future<Uint8List> buildAttendanceSheetPdf({
  required String institute,
  required String cohortName,
  required Course course,
  required List<Student> students,
  required List<Map<String, Object?>> rows,
  String? fromIso,
  String? toIso,
}) async {
  final theme = await _theme();
  final filtered = rows.where((r) {
    final d = r['date'] as String;
    if (fromIso != null && d.compareTo(fromIso) < 0) return false;
    if (toIso != null && d.compareTo(toIso) > 0) return false;
    return true;
  }).toList();
  final dates = <String>{for (final r in filtered) r['date'] as String}
      .toList()
    ..sort();
  final byStudent = <int, Map<String, AttStatus>>{};
  for (final r in filtered) {
    final st = attStatusFromKey(r['status'] as String?);
    if (st == null) continue;
    byStudent.putIfAbsent(
        r['student_id'] as int, () => <String, AttStatus>{})[
        r['date'] as String] = st;
  }
  final counts = summarizeAttendance(filtered);
  final period = dates.isEmpty
      ? 'لا أيام مسجلة في الفترة'
      : 'من ${fmtDate(dates.first)} إلى ${fmtDate(dates.last)}'
          ' (${dates.length} يوماً مسجلاً)';

  final doc = pw.Document(title: 'كشف حضور ${course.name}', author: institute);
  doc.addPage(pw.MultiPage(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.fromLTRB(28, 24, 28, 26),
      theme: theme,
      textDirection: pw.TextDirection.rtl,
    ),
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    footer: (ctx) => pw.Center(
      child: _t('صفحة ${ctx.pageNumber} من ${ctx.pagesCount}',
          size: 8, color: PdfColors.grey600, align: pw.TextAlign.center),
    ),
    build: (ctx) => <pw.Widget>[
      pw.Center(
          child: _t(institute,
              size: 10.5, bold: true, color: _navy,
              align: pw.TextAlign.center)),
      pw.SizedBox(height: 2),
      pw.Center(
          child: _t('كشف حضور — ${course.name}',
              size: 15, bold: true, color: _navy,
              align: pw.TextAlign.center)),
      pw.SizedBox(height: 3),
      pw.Center(
          child: _t('الدفعة: $cohortName   |   $period',
              size: 9.5, bold: true, align: pw.TextAlign.center)),
      pw.SizedBox(height: 2),
      pw.Center(
          child: _t('ح = حاضر   |   غ = غائب   |   م = متأخر   |   ع = بعذر'
              '   |   نسبة الحضور = (حاضر + متأخر) ÷ (حاضر + متأخر + غائب)',
              size: 8, color: PdfColors.grey700,
              align: pw.TextAlign.center)),
      pw.SizedBox(height: 8),
      if (dates.isEmpty)
        _t('لا يوجد سجل حضور في هذه الفترة.', size: 10)
      else
        for (var start = 0; start < dates.length; start += 12) ...<pw.Widget>[
          _sheetTable(
            students: students,
            dates: dates.skip(start).take(12).toList(),
            byStudent: byStudent,
            counts: counts,
            withTotals: start + 12 >= dates.length,
          ),
          pw.SizedBox(height: 10),
        ],
    ],
  ));
  return doc.save();
}

pw.Widget _sheetTable({
  required List<Student> students,
  required List<String> dates,
  required Map<int, Map<String, AttStatus>> byStudent,
  required Map<int, AttCounts> counts,
  required bool withTotals,
}) {
  // عروض منطقية من اليمين: م، الرقم، الاسم، الأيام، المجاميع، النسبة.
  final flex = <double>[
    0.45,
    0.65,
    3.2,
    for (final _ in dates) 0.62,
    if (withTotals) ...<double>[0.7, 0.7, 0.8, 0.7, 1.0],
  ];
  return pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.6),
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    columnWidths:
        rtlFlexWidths(flex).map((k, v) => MapEntry(k, pw.FlexColumnWidth(v))),
    children: <pw.TableRow>[
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(color: _navy),
        children: rtlPhysical(<pw.Widget>[
          _head('م'),
          _head('الرقم'),
          _head('اسم الطالب'),
          for (final d in dates) _head(_shortDate(d)),
          if (withTotals) ...<pw.Widget>[
            _head('حاضر'),
            _head('غائب'),
            _head('متأخر'),
            _head('بعذر'),
            _head('النسبة'),
          ],
        ]),
      ),
      for (var i = 0; i < students.length; i++)
        pw.TableRow(
          decoration: i.isOdd ? const pw.BoxDecoration(color: _soft) : null,
          children: rtlPhysical(<pw.Widget>[
            _cell(_t('${i + 1}', bold: true, color: _navy,
                align: pw.TextAlign.center)),
            _cell(_t('${students[i].number}', align: pw.TextAlign.center)),
            _cell(_t(students[i].name, bold: true),
                align: pw.Alignment.centerRight),
            for (final d in dates)
              _cell(_t(_mark(byStudent[students[i].id]?[d]).$1,
                  bold: true,
                  color: _mark(byStudent[students[i].id]?[d]).$2,
                  align: pw.TextAlign.center)),
            if (withTotals) ...<pw.Widget>[
              _cell(_t('${counts[students[i].id]?.present ?? 0}',
                  align: pw.TextAlign.center)),
              _cell(_t('${counts[students[i].id]?.absent ?? 0}',
                  align: pw.TextAlign.center)),
              _cell(_t('${counts[students[i].id]?.late ?? 0}',
                  align: pw.TextAlign.center)),
              _cell(_t('${counts[students[i].id]?.excused ?? 0}',
                  align: pw.TextAlign.center)),
              _cell(_t(fmtRate(counts[students[i].id]?.rate),
                  bold: true, align: pw.TextAlign.center)),
            ],
          ]),
        ),
    ],
  );
}

/// كشف تحضير فارغ للطباعة والتحضير اليدوي: الأسماء وأعمدة أيام
/// فارغة يكتب المدرس تاريخ كل محاضرة فوق عمودها.
Future<Uint8List> buildBlankAttendancePdf({
  required String institute,
  required String cohortName,
  required Course course,
  required List<Student> students,
  int dayColumns = 14,
}) async {
  final theme = await _theme();
  final flex = <double>[
    0.45,
    0.65,
    3.2,
    for (var i = 0; i < dayColumns; i++) 0.62,
    1.6, // ملاحظات
  ];
  final doc = pw.Document(
      title: 'كشف تحضير فارغ ${course.name}', author: institute);
  doc.addPage(pw.MultiPage(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.fromLTRB(28, 24, 28, 26),
      theme: theme,
      textDirection: pw.TextDirection.rtl,
    ),
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    footer: (ctx) => pw.Center(
      child: _t('صفحة ${ctx.pageNumber} من ${ctx.pagesCount}',
          size: 8, color: PdfColors.grey600, align: pw.TextAlign.center),
    ),
    build: (ctx) => <pw.Widget>[
      pw.Center(
          child: _t(institute,
              size: 10.5, bold: true, color: _navy,
              align: pw.TextAlign.center)),
      pw.SizedBox(height: 2),
      pw.Center(
          child: _t('كشف تحضير — ${course.name}',
              size: 15, bold: true, color: _navy,
              align: pw.TextAlign.center)),
      pw.SizedBox(height: 3),
      pw.Center(
          child: _t('الدفعة: $cohortName   |   اكتب تاريخ كل محاضرة فوق عمودها'
              '   |   ح = حاضر، غ = غائب، م = متأخر، ع = بعذر',
              size: 9, bold: true, align: pw.TextAlign.center)),
      pw.SizedBox(height: 8),
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.6),
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
        columnWidths: rtlFlexWidths(flex)
            .map((k, v) => MapEntry(k, pw.FlexColumnWidth(v))),
        children: <pw.TableRow>[
          pw.TableRow(
            repeat: true,
            decoration: const pw.BoxDecoration(color: _navy),
            children: rtlPhysical(<pw.Widget>[
              _head('م'),
              _head('الرقم'),
              _head('اسم الطالب'),
              for (var i = 0; i < dayColumns; i++) _head('التاريخ'),
              _head('ملاحظات'),
            ]),
          ),
          for (var i = 0; i < students.length; i++)
            pw.TableRow(
              decoration:
                  i.isOdd ? const pw.BoxDecoration(color: _soft) : null,
              children: rtlPhysical(<pw.Widget>[
                _cell(_t('${i + 1}', bold: true, color: _navy,
                    align: pw.TextAlign.center),
                    vPad: 6),
                _cell(_t('${students[i].number}',
                    align: pw.TextAlign.center),
                    vPad: 6),
                _cell(_t(students[i].name, bold: true),
                    align: pw.Alignment.centerRight, vPad: 6),
                for (var d = 0; d < dayColumns; d++)
                  _cell(pw.SizedBox(height: 14), vPad: 6),
                _cell(pw.SizedBox(height: 14), vPad: 6),
              ]),
            ),
        ],
      ),
      pw.SizedBox(height: 14),
      _t('توقيع المدرس: ..............................',
          size: 10, bold: true),
    ],
  ));
  return doc.save();
}
