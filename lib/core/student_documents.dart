import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'models.dart';
import 'pdf_rtl.dart';

// ───────────────────────── ألوان ومقاسات مطابقة للنماذج المرفقة ─────────────────────────

/// تعبئة رأس الجدول وخلايا «م» والتقدير العام في كشف الدرجات (2F5496 في ملف خالد).
const PdfColor _navy = PdfColor.fromInt(0xFF2F5496);

/// لون اسم الطالب في عنوان الكشف (4472C4).
const PdfColor _titleBlue = PdfColor.fromInt(0xFF4472C4);

/// الحبر الأسود لنصوص الشهادة.
const PdfColor _ink = PdfColor.fromInt(0xFF080808);

/// لون القيم العربية المتغيرة في الشهادة (أزرق داكن).
const PdfColor _valAr = PdfColor.fromInt(0xFF21468B);

/// لون القيم الإنجليزية المتغيرة في الشهادة.
const PdfColor _valEn = PdfColor.fromInt(0xFF215373);

class _Th {
  final pw.Font base, bold;
  _Th(this.base, this.bold);
  pw.ThemeData get data => pw.ThemeData.withFont(base: base, bold: bold);
}

Future<_Th> _theme() async => _Th(
      pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Regular.ttf')),
      pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Bold.ttf')),
    );

Future<Uint8List?> _fileBytes(String? path) async {
  if (path == null || path.isEmpty) return null;
  try {
    final f = File(path);
    if (await f.exists()) return await f.readAsBytes();
  } catch (_) {}
  return null;
}

/// يحوّل نص تاريخ (ISO أو غيره) إلى أجزاء. null إذا تعذّر.
DateTime? _parse(String? v) {
  if (v == null || v.trim().isEmpty) return null;
  return DateTime.tryParse(v.trim());
}

/// 26/9/2026
String _dmy(String? value, {String sep = '/'}) {
  if (value == null || value.isEmpty) return '—';
  final d = _parse(value);
  if (d == null) return value;
  return '${d.day}$sep${d.month}$sep${d.year}';
}

/// 2026/9/26
String _ymd(String? value) {
  if (value == null || value.isEmpty) return '—';
  final d = _parse(value);
  if (d == null) return value;
  return '${d.year}/${d.month}/${d.day}';
}

pw.Widget _t(
  String s, {
  double size = 11,
  bool bold = true,
  PdfColor color = PdfColors.black,
  pw.TextAlign align = pw.TextAlign.center,
  bool rtl = true,
}) {
  return pw.Text(
    s,
    textAlign: align,
    textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
    style: pw.TextStyle(
      fontSize: size,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      color: color,
    ),
  );
}

// ═════════════════════════════ كشف درجات الطالب الفردي ═════════════════════════════
// المرجع: ملف «خالد.docx» — A4 أفقي، جدول بحدود سوداء 1.5pt ورأس أزرق داكن.

// أعمدة الجدول من اليمين إلى اليسار (twips ÷ 20 = pt) كما في الملف المرجعي.
const double _wNo = 453 / 20;
const double _wSub = 2882 / 20;
const double _wFrom = 1406 / 20;
const double _wTo = 1537 / 20;
const double _wHrs = 1270 / 20;
const double _wMax = 1275 / 20;
const double _wGot = 1417 / 20;
const double _wRate = 1276 / 20;
const double _wNote = 3550 / 20;

Future<Uint8List> buildStudentTranscript({
  required String institute,
  required Student student,
  required List<Course> courses,
  required Map<int, double> scores,
  required String Function(double) rating,
  required String cohort,
  String registrar = 'أ/ متعبة محمد فارع',
  String trainer = 'م/ أسامة محمد رامي',
  String director = 'أ/ نبيل عبدالرزاق القنبولي',
}) async {
  final theme = await _theme();
  final doc = pw.Document();
  final total = courses.fold<double>(0, (a, c) => a + (scores[c.id] ?? 0));
  final complete = courses.isNotEmpty && courses.every((c) => scores.containsKey(c.id));
  final avg = complete ? total / courses.length : null;
  final hoursTotal = courses.fold<int>(0, (a, c) => a + c.hours);

  final bs = pw.BorderSide(color: PdfColors.black, width: 1.5);

  // خلية بحدين علوي وأيسر؛ ويُغلق الجدول كله بحدين أيمن وسفلي.
  pw.Widget cell(
    String text,
    double w,
    double h, {
    PdfColor? fill,
    PdfColor color = PdfColors.black,
    double size = 10.5,
  }) {
    return pw.Container(
      width: w,
      height: h,
      alignment: pw.Alignment.center,
      padding: const pw.EdgeInsets.symmetric(horizontal: 2),
      decoration: pw.BoxDecoration(color: fill, border: pw.Border(top: bs, left: bs)),
      child: text.isEmpty
          ? null
          : pw.FittedBox(
              fit: pw.BoxFit.scaleDown,
              child: _t(text, size: size, color: color),
            ),
    );
  }

  // الصف يُبنى من اليمين إلى اليسار منطقياً، ثم يُعكس ترتيبه فيزيائياً.
  pw.Widget rowOf(List<pw.Widget> rtlCells) =>
      pw.Row(mainAxisSize: pw.MainAxisSize.min, children: rtlCells.reversed.toList());

  const double h1 = 38.3;
  const double h2 = 25.0;
  final header = rowOf(<pw.Widget>[
    cell('م', _wNo, h1 + h2, fill: _navy, color: PdfColors.white),
    cell('المادة', _wSub, h1 + h2, fill: _navy, color: PdfColors.white),
    pw.Column(mainAxisSize: pw.MainAxisSize.min, children: <pw.Widget>[
      cell('الفترة', _wFrom + _wTo, h1, fill: _navy, color: PdfColors.white),
      rowOf(<pw.Widget>[
        cell('من', _wFrom, h2, fill: _navy, color: PdfColors.white),
        cell('إلى', _wTo, h2, fill: _navy, color: PdfColors.white),
      ]),
    ]),
    cell('عدد\nالساعات', _wHrs, h1 + h2, fill: _navy, color: PdfColors.white),
    cell('الدرجة\nالنهائية', _wMax, h1 + h2, fill: _navy, color: PdfColors.white),
    cell('الدرجة\nالحاصل عليها', _wGot, h1 + h2, fill: _navy, color: PdfColors.white),
    cell('التقدير', _wRate, h1 + h2, fill: _navy, color: PdfColors.white),
    cell('الملاحظات', _wNote, h1 + h2, fill: _navy, color: PdfColors.white),
  ]);

  const double rowH = 25.0;
  final body = <pw.Widget>[];
  for (var i = 0; i < courses.length; i++) {
    final c = courses[i];
    final score = scores[c.id];
    body.add(rowOf(<pw.Widget>[
      cell('${i + 1}', _wNo, rowH, fill: _navy, color: PdfColors.white),
      cell(c.name, _wSub, rowH),
      cell(_dmy(c.startDate) == '—' ? '—' : '${_dmy(c.startDate)}م', _wFrom, rowH, size: 9.5),
      cell(_dmy(c.endDate) == '—' ? '—' : '${_dmy(c.endDate)}م', _wTo, rowH, size: 9.5),
      cell('${c.hours}', _wHrs, rowH),
      cell('100', _wMax, rowH),
      cell(score == null ? '—' : score.toStringAsFixed(0), _wGot, rowH),
      cell(score == null ? '—' : rating(score), _wRate, rowH),
      cell('', _wNote, rowH),
    ]));
  }

  const double labelW = _wNo + _wSub + _wFrom + _wTo;
  const double restW = _wHrs + _wMax + _wGot + _wRate + _wNote;
  final footer = <pw.Widget>[
    rowOf(<pw.Widget>[
      cell('المجموع', labelW, 28),
      cell('$hoursTotal', _wHrs, 28),
      cell('${courses.length * 100}', _wMax, 28),
      cell(total.toStringAsFixed(0), _wGot, 28),
      cell('', _wRate, 28),
      cell('', _wNote, 28),
    ]),
    rowOf(<pw.Widget>[
      cell('المعدل', labelW, 24),
      cell(avg == null ? 'غير مكتمل' : '${avg.toStringAsFixed(2)}%', restW, 24),
    ]),
    rowOf(<pw.Widget>[
      cell('التقدير العام', labelW, 24, fill: _navy, color: PdfColors.white),
      cell(avg == null ? 'غير مكتمل' : rating(avg), restW, 24, fill: _navy, color: PdfColors.white),
    ]),
  ];

  final table = pw.Container(
    decoration: pw.BoxDecoration(border: pw.Border(right: bs, bottom: bs)),
    child: pw.Column(
      mainAxisSize: pw.MainAxisSize.min,
      children: <pw.Widget>[header, ...body, ...footer],
    ),
  );

  // «وقد حصل الطالب / الاسم خلال دراسته على الدرجات التالية :»
  final title = pw.FittedBox(
    fit: pw.BoxFit.scaleDown,
    child: pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: <pw.Widget>[
        _t('خلال دراسته على الدرجات التالية :', size: 17),
        pw.SizedBox(width: 6),
        _t(student.name, size: 19, color: _titleBlue),
        pw.SizedBox(width: 6),
        _t('وقد حصل الطالب /', size: 17),
      ],
    ),
  );

  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.fromLTRB(44, 18, 44, 18),
    theme: theme.data,
    build: (_) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: <pw.Widget>[
        pw.SizedBox(height: 30, child: title),
        pw.SizedBox(height: 8),
        table,
      ],
    ),
  ));
  return doc.save();
}

// ═════════════════════════════ كشف درجات الدفعة ═════════════════════════════

class CohortRow {
  final String rank; // «—» إن لم يكتمل الرصد
  final int number;
  final String name;
  final List<String> scores; // نصوص جاهزة لكل مادة
  final String total;
  final String average;
  final String rating;
  const CohortRow({
    required this.rank,
    required this.number,
    required this.name,
    required this.scores,
    required this.total,
    required this.average,
    required this.rating,
  });
}

/// كشف شامل للدفعة بنفس هوية كشف الطالب (رأس 2F5496 وحدود سوداء ثقيلة).
Future<Uint8List> buildCohortTranscript({
  required String cohortName,
  required List<String> courseNames,
  required List<CohortRow> rows,
}) async {
  final theme = await _theme();
  final doc = pw.Document();

  pw.Widget c(String s, {bool head = false, double size = 8.5}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: pw.Center(
          child: _t(s, size: size, color: head ? PdfColors.white : PdfColors.black),
        ),
      );

  final headers = <String>[
    'الترتيب',
    'رقم الطالب',
    'اسم الطالب',
    ...courseNames,
    'المجموع',
    'المعدل',
    'التقدير',
  ];

  // الأعمدة منطقياً من اليمين: الترتيب، الرقم، الاسم، المواد، المجموع،
  // المعدل، التقدير — وتُعكس فيزيائياً لأن pw.Table يرسم من اليسار.
  final tableRows = <pw.TableRow>[
    pw.TableRow(
      repeat: true,
      decoration: const pw.BoxDecoration(color: _navy),
      children: rtlPhysical(<pw.Widget>[
        for (final h in headers) c(h, head: true, size: 8.5)
      ]),
    ),
    for (final r in rows)
      pw.TableRow(
          children: rtlPhysical(<pw.Widget>[
        c(r.rank),
        c('${r.number}'),
        c(r.name),
        for (final s in r.scores) c(s),
        c(r.total),
        c(r.average),
        c(r.rating),
      ])),
  ];

  // عروض منطقية من اليمين ثم تُعكس مفاتيحها مع انعكاس الأعمدة.
  final widths = rtlFlexWidths(<double>[
    1.0, // الترتيب
    1.1, // رقم الطالب
    3.6, // اسم الطالب
    for (var i = 0; i < courseNames.length; i++) 1.5, // المواد
    1.2, // المجموع
    1.3, // المعدل
    1.4, // التقدير
  ]).map((k, v) => MapEntry(k, pw.FlexColumnWidth(v)));

  doc.addPage(pw.MultiPage(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.fromLTRB(36, 28, 36, 28),
      theme: theme.data,
      textDirection: pw.TextDirection.rtl,
    ),
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    build: (ctx) => <pw.Widget>[
      _t('كشف درجات $cohortName', size: 18, color: _titleBlue),
      pw.SizedBox(height: 3),
      _t('نظام التقييم: أوزان متساوية — كل مادة من 100 درجة', size: 9, bold: false),
      pw.SizedBox(height: 10),
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.black, width: 1.2),
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
        columnWidths: widths,
        children: tableRows,
      ),
      pw.SizedBox(height: 8),
      _t('لا يُحتسب المعدل النهائي إلا بعد رصد درجات جميع المواد.', size: 9, bold: false),
    ],
  ));
  return doc.save();
}


// ═════════════════════════════ كشف نتائج اختبار واحد ═════════════════════════════

class ExamSheetRow {
  final int number;
  final String name;
  final String variant; // فارغ إن لم يُصحَّح
  final double? score; // null = لم يُصحَّح
  final bool essayPending;
  const ExamSheetRow({
    required this.number,
    required this.name,
    this.variant = '',
    this.score,
    this.essayPending = false,
  });
}

String _fmt2(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

Future<Uint8List> buildExamResultsSheet({
  required String institute,
  required String examTitle,
  required String courseName,
  required String cohortName,
  required String date,
  required double total,
  required List<ExamSheetRow> rows,
  required String Function(double percent) rating,
  bool showVariant = false,
}) async {
  final theme = await _theme();
  final doc = pw.Document();

  pw.Widget c(String s, {bool head = false, double size = 10, pw.Alignment? al}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        child: pw.Align(
          alignment: al ?? pw.Alignment.center,
          child: _t(s, size: size, bold: head, color: head ? PdfColors.white : PdfColors.black),
        ),
      );

  final graded = rows.where((r) => r.score != null).toList();
  final scores = graded.map((r) => r.score!).toList();
  final avg = scores.isEmpty ? null : scores.reduce((a, b) => a + b) / scores.length;
  final hi = scores.isEmpty ? null : scores.reduce((a, b) => a > b ? a : b);
  final lo = scores.isEmpty ? null : scores.reduce((a, b) => a < b ? a : b);

  // الترتيب بحسب الدرجة (المتساوون بنفس الترتيب)
  final sorted = List<double>.of(scores)..sort((a, b) => b.compareTo(a));
  String rank(double v) => '${sorted.indexOf(v) + 1}';

  final headers = <String>[
    'م',
    'اسم الطالب',
    if (showVariant) 'النموذج',
    'الدرجة',
    'من',
    'النسبة',
    'التقدير',
    'الترتيب',
  ];

  // الأعمدة منطقياً من اليمين: م، اسم الطالب، (النموذج)، الدرجة، من،
  // النسبة، التقدير، الترتيب — وتُعكس فيزيائياً لرسم pw.Table.
  final body = <pw.TableRow>[
    pw.TableRow(
      repeat: true,
      decoration: const pw.BoxDecoration(color: _navy),
      children: rtlPhysical(<pw.Widget>[
        for (final h in headers) c(h, head: true)
      ]),
    ),
    for (final r in rows)
      pw.TableRow(
          children: rtlPhysical(<pw.Widget>[
        c('${r.number}'),
        c(r.name, al: pw.Alignment.centerRight),
        if (showVariant) c(r.variant.isEmpty ? '—' : r.variant),
        c(r.score == null ? '—' : _fmt2(r.score!) + (r.essayPending ? '*' : '')),
        c(_fmt2(total)),
        c(r.score == null || total <= 0 ? '—' : '${(r.score! / total * 100).toStringAsFixed(1)}%'),
        c(r.score == null || total <= 0 ? 'لم يُصحَّح' : rating(r.score! / total * 100)),
        c(r.score == null ? '—' : rank(r.score!)),
      ])),
  ];

  final widths = rtlFlexWidths(<double>[
    0.8, // م
    4.2, // اسم الطالب
    if (showVariant) 1.1, // النموذج
    1.2, // الدرجة
    1.0, // من
    1.4, // النسبة
    1.6, // التقدير
    1.1, // الترتيب
  ]).map((k, v) => MapEntry(k, pw.FlexColumnWidth(v)));

  doc.addPage(pw.MultiPage(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(36, 32, 36, 32),
      theme: theme.data,
      textDirection: pw.TextDirection.rtl,
    ),
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    build: (ctx) => <pw.Widget>[
      pw.Center(child: _t(institute, size: 12, color: _navy)),
      pw.SizedBox(height: 4),
      pw.Center(child: _t('كشف نتائج $examTitle', size: 18, color: _titleBlue)),
      pw.SizedBox(height: 4),
      pw.Center(
        child: _t(
          [
            if (courseName.isNotEmpty) 'المادة: $courseName',
            if (cohortName.isNotEmpty) 'الدفعة: $cohortName',
            if (date.isNotEmpty) 'التاريخ: $date',
            'الدرجة الكلية: ${_fmt2(total)}',
          ].join('   |   '),
          size: 9.5,
          bold: false,
        ),
      ),
      pw.SizedBox(height: 10),
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.black, width: 1.0),
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
        columnWidths: widths,
        children: body,
      ),
      pw.SizedBox(height: 10),
      _t(
        'عدد الطلاب: ${rows.length}   |   المصحَّح: ${graded.length}'
        '   |   المتوسط: ${avg == null ? '—' : _fmt2(double.parse(avg.toStringAsFixed(1)))}'
        '   |   الأعلى: ${hi == null ? '—' : _fmt2(hi)}'
        '   |   الأدنى: ${lo == null ? '—' : _fmt2(lo)}',
        size: 10,
      ),
      if (rows.any((r) => r.essayPending))
        _t('* الدرجة مبدئية: توجد أسئلة مقالية لم تُصحَّح بعد.', size: 9, bold: false),
    ],
  ));
  return doc.save();
}

// ═════════════════════════════ شهادة الدبلوم ═════════════════════════════
// المرجع: صورة الشهادة المرفقة (11.25 × 8.75 بوصة). الخلفية الزخرفية (المثلثات والخريطة
// والبسملة والعناوين الثابتة والختم وعناوين التواقيع) مستخرجة من الصورة نفسها، وكل ما
// يتغير من بيانات يُكتب فوقها نصاً حياً بإحداثيات مأخوذة من الصورة (بالبكسل عند 300 نقطة/بوصة).

const double _pageW = 841.89; // A4 أفقي
const double _pageH = 595.28;
// الصورة الأصلية 4:3 تقريباً؛ تُمدّ لتملأ A4 كاملة بلا هوامش بيضاء (النصوص حيّة فلا تتشوّه).
double _px(num v) => v * 72 / 300 * (_pageW / 810);
double _py(num v) => v * 72 / 300 * (_pageH / 630);

class _Seg {
  final String t;
  final bool value;
  final bool ltr;
  const _Seg(this.t, {this.value = false, this.ltr = false});
}

String _gradeEn(String g) {
  switch (g.trim()) {
    case 'ممتاز':
      return 'Excellent';
    case 'جيد جداً':
    case 'جيد جدا':
      return 'Very Good';
    case 'جيد':
      return 'Good';
    case 'مقبول':
      return 'Acceptable';
    case 'راسب':
      return 'Fail';
    default:
      return g;
  }
}

String _nationalityEn(String ar) {
  switch (ar.trim()) {
    case 'يمني':
    case 'يمنية':
      return 'Yemeni';
    default:
      return ar;
  }
}

pw.Widget _arLine(List<_Seg> segs, double size) {
  return pw.FittedBox(
    fit: pw.BoxFit.scaleDown,
    alignment: pw.Alignment.centerRight,
    child: pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: <pw.Widget>[
        for (final s in segs.reversed)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 2.2),
            child: pw.Text(
              s.t,
              textDirection: s.ltr ? pw.TextDirection.ltr : pw.TextDirection.rtl,
              style: pw.TextStyle(
                fontSize: size,
                fontWeight: s.value ? pw.FontWeight.normal : pw.FontWeight.bold,
                color: s.value ? _valAr : _ink,
              ),
            ),
          ),
      ],
    ),
  );
}

pw.Widget _enLine(List<_Seg> segs, double size) {
  return pw.FittedBox(
    fit: pw.BoxFit.scaleDown,
    alignment: pw.Alignment.centerLeft,
    child: pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: <pw.Widget>[
        for (final s in segs)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 2.2),
            child: pw.Text(
              s.t,
              textDirection: pw.TextDirection.ltr,
              style: pw.TextStyle(
                fontSize: size,
                fontWeight: pw.FontWeight.normal,
                color: s.value ? _valEn : _ink,
              ),
            ),
          ),
      ],
    ),
  );
}

/// يضع [child] في صندوق مركزه الرأسي [cy] بالبكسل.
pw.Widget _at(double left, double cy, double w, pw.Widget child, {double h = 96}) {
  return pw.Positioned(
    left: _px(left),
    top: _py(cy - h / 2),
    child: pw.SizedBox(width: _px(w), height: _py(h), child: child),
  );
}

Future<Uint8List> buildDiplomaCertificate({
  required String institute,
  required Student student,
  required String diplomaName,
  required double? average,
  required String grade,
  required String registration,
  required String startDate,
  required String endDate,
  required String issueDate,
  String birthplace = '—',
  String nationality = '—',
  String birthDate = '—',
  required int trainingHours,
  String registrar = 'أ/ متعبة محمد فارع',
  String trainer = 'م/ أسامة محمد رامي',
  String director = 'أ/ نبيل عبدالرزاق القنبولي',
  String? logoPath,
  String diplomaNameAr = 'دبلوم حاسوب - برامج تطبيقية',
  String instituteEn = 'Smart Skills Institute For Trining and Qualification',
  String licenseText = 'مرخص من وزارة التربية والتعليم والبحث العلمي برقم ( غ غ .. 47 - 22 - 0 )',
  bool isCourse = false,
  String courseNameAr = '',
  String courseNameEn = '',
  String signTitle = 'قسم الحاسوب',
}) async {
  final theme = await _theme();
  final doc = pw.Document();
  final photo = await _fileBytes(student.photoPath);
  final customLogo = await _fileBytes(logoPath);
  final bg = (await rootBundle
          .load(isCourse ? 'assets/cert/course_bg.jpg' : 'assets/cert/cert_bg.jpg'))
      .buffer
      .asUint8List();
  final fem = student.gender == 'f';
  final progAr = isCourse ? 'دورة $courseNameAr' : diplomaNameAr;
  final progEn = isCourse ? courseNameEn : diplomaName;
  final defaultLogo = (await rootBundle.load('assets/cert/cert_logo.png')).buffer.asUint8List();

  // شعار الشهادة الأصلي (أزرق شفاف) هو الافتراضي لمعهد سمارت سكلز؛ ويُستعمل شعار الإعدادات لمعهد آخر.
  final useCustomLogo = customLogo != null && !institute.contains('سمارت');
  final avgText = average == null ? '—' : average.toStringAsFixed(2);
  final birthPlaceAr = student.birthPlace.isNotEmpty ? student.birthPlace : birthplace;
  final birthPlaceEn = student.birthPlaceEn.isNotEmpty ? student.birthPlaceEn : birthPlaceAr;
  final natAr = student.nationality.isNotEmpty ? student.nationality : nationality;
  final bornSrc = student.birthDate.isNotEmpty ? student.birthDate : birthDate;
  final nameEn = student.nameEn; // يُترك فارغاً إن لم يُدخل (لا نعرض الاسم العربي في سطر إنجليزي)
  final instituteLine = institute.contains('زبيد') ? institute : '$institute - زبيد';

  const double ar = 11.2; // خط الأسطر العربية (نقطة)
  const double en = 12.4; // خط الأسطر الإنجليزية (نقطة)
  const double arRight = 3273; // الحافة اليمنى للعمود العربي (بكسل)
  const double arWidth = 1560;
  const double enLeft = 120; // الحافة اليسرى للعمود الإنجليزي (بكسل)
  const double enWidth = 1760;
  const arY = <double>[1063, 1171, 1275, 1380, 1488, 1595, 1700];
  const enY = <double>[1056, 1162, 1256, 1352, 1446, 1541, 1635, 1729];
  const arYc = <double>[1082, 1190, 1295, 1403, 1510, 1616, 1722];
  const enYc = <double>[1066, 1174, 1267, 1360, 1456, 1550, 1643, 1749];
  final aY = isCourse ? arYc : arY;
  final eY = isCourse ? enYc : enY;

  final arLines = <List<_Seg>>[
    <_Seg>[_Seg(fem ? 'نشهد بأن الطالبة/' : 'نشهد بأن الطالب/'), _Seg(student.name, value: true)],
    <_Seg>[
      _Seg(fem ? 'المولودة في (' : 'المولود في ('),
      _Seg(birthPlaceAr, value: true),
      const _Seg(') بتاريخ'),
      _Seg(_ymd(bornSrc), value: true, ltr: true),
      _Seg(natAr, value: true),
      const _Seg('الجنسية'),
    ],
    <_Seg>[
      _Seg(fem ? 'قد أكملت بنجاح' : 'قد أكمل بنجاح'),
      _Seg(progAr, value: true),
      const _Seg('لمدة ('),
      _Seg('$trainingHours', value: true, ltr: true),
      const _Seg(') ساعة تدريبية'),
    ],
    <_Seg>[
      const _Seg('بتقدير عام ('),
      _Seg(grade, value: true),
      const _Seg(') وبمعدل عام ('),
      _Seg('$avgText%', value: true, ltr: true),
      const _Seg(')'),
    ],
    <_Seg>[
      const _Seg('خلال الفترة من تاريخ :'),
      _Seg('${_dmy(startDate, sep: ' / ')}م', value: true),
      const _Seg('وحتى تاريخ :'),
      _Seg('${_dmy(endDate, sep: ' / ')}م', value: true),
    ],
    <_Seg>[
      const _Seg('صدرت هذه الشهادة بتاريخ'),
      _Seg('${_dmy(issueDate, sep: ' / ')} م', value: true),
    ],
    <_Seg>[
      const _Seg('والمقيدة برقم ('),
      _Seg(registration, value: true, ltr: true),
      const _Seg(')'),
    ],
  ];

  final enLines = <List<_Seg>>[
    <_Seg>[_Seg(fem ? 'We certify that Miss :' : 'We certify that Mr :'), _Seg(nameEn, value: true)],
    <_Seg>[
      const _Seg('was born in ('),
      _Seg(birthPlaceEn, value: true),
      const _Seg(') on'),
      _Seg(_dmy(bornSrc), value: true),
      _Seg('of ${_nationalityEn(natAr)} Nationality'),
    ],
    if (isCourse) ...<List<_Seg>>[
      <_Seg>[
        const _Seg('has successfully completed The Course of'),
        _Seg(progEn, value: true),
      ],
      <_Seg>[
        const _Seg('of'),
        _Seg('$trainingHours', value: true),
        const _Seg('Training hours with an overall grade'),
        _Seg(_gradeEn(grade), value: true),
      ],
      <_Seg>[
        const _Seg('percentage: ('),
        _Seg('$avgText%', value: true),
        const _Seg(')'),
      ],
    ] else ...<List<_Seg>>[
      <_Seg>[const _Seg('has successfully completed'), _Seg(progEn, value: true)],
      <_Seg>[
        const _Seg('of'),
        _Seg('$trainingHours', value: true),
        const _Seg('Training hours'),
      ],
      <_Seg>[
        const _Seg('with an overall grade'),
        _Seg(_gradeEn(grade), value: true),
        const _Seg('Percentage: ('),
        _Seg('$avgText%', value: true),
        const _Seg(')'),
      ],
    ],
    <_Seg>[
      const _Seg('During the period from'),
      _Seg(_dmy(startDate, sep: ' / '), value: true),
      const _Seg('to'),
      _Seg(_dmy(endDate, sep: ' / '), value: true),
    ],
    <_Seg>[
      const _Seg('This certificate was issued on: ('),
      _Seg(_dmy(issueDate, sep: ' / '), value: true),
      const _Seg(')'),
    ],
    <_Seg>[
      const _Seg('Registered under No: ('),
      _Seg(registration, value: true),
      const _Seg(')'),
    ],
  ];

  pw.Widget sigName(String s) => pw.FittedBox(
        fit: pw.BoxFit.scaleDown,
        child: pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: _t(s, size: 15.5, bold: false, color: _valAr),
        ),
      );

  final children = <pw.Widget>[
    // الخلفية الزخرفية الكاملة
    pw.Image(pw.MemoryImage(bg), width: _pageW, height: _pageH, fit: pw.BoxFit.fill),

    // الشعار (من الإعدادات، وإلا الشعار الافتراضي المستخرج من النموذج)
    pw.Positioned(
      left: _px(1622),
      top: _py(294),
      child: pw.SizedBox(
        width: _px(456),
        height: _py(394),
        child: pw.Image(
          pw.MemoryImage(useCustomLogo ? customLogo! : defaultLogo),
          fit: pw.BoxFit.contain,
        ),
      ),
    ),

    // السطر الثالث من الإكليشة (عربي يمين / إنجليزي يسار) — كل كتلة متوسّطة الأسطر كما في الأصل
    _at(2398, isCourse ? 502 : 425, 900,
        pw.FittedBox(
          fit: pw.BoxFit.scaleDown,
          alignment: pw.Alignment.center,
          child: _t(instituteLine, size: 9.3, bold: false, color: _ink),
        ),
        h: 70),
    _at(243, isCourse ? 386 : 388, 1050,
        pw.FittedBox(
          fit: pw.BoxFit.scaleDown,
          alignment: pw.Alignment.center,
          child: _t('$instituteEn - Zabid', size: 8.4, bold: false, color: _ink, rtl: false),
        ),
        h: 70),

    // صورة الطالب (للدبلوم فقط)
    if (!isCourse) pw.Positioned(
      left: _px(561),
      top: _py(471),
      child: pw.SizedBox(
        width: _px(386),
        height: _py(506),
        child: photo == null
            ? pw.Container(
                alignment: pw.Alignment.center,
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey500, width: 0.6),
                ),
                child: _t('صورة الطالب', size: 8, bold: false, color: PdfColors.grey700),
              )
            : pw.ClipRect(
                child: pw.Image(pw.MemoryImage(photo), fit: pw.BoxFit.cover),
              ),
      ),
    ),

    // الأسطر العربية (العمود الأيمن) والإنجليزية (العمود الأيسر)
    for (var i = 0; i < arLines.length; i++)
      _at(arRight - arWidth - (isCourse ? 31 : 0), aY[i], arWidth, _arLine(arLines[i], ar)),
    for (var i = 0; i < enLines.length; i++)
      _at(isCourse ? 73 : enLeft, eY[i], enWidth, _enLine(enLines[i], en)),

    // أسماء الموقّعين تحت العناوين الثابتة (المسجل / قسم الحاسوب / مدير المعهد)
    _at(isCourse ? 2216 : 2115, 2145, 900, sigName(registrar), h: 110),
    if (!isCourse) _at(1338, 2145, 900, sigName(trainer), h: 110),
    _at(isCourse ? 168 : 341, 2145, 900, sigName(director), h: 110),

    // المسمى الأوسط للتوقيع (حسب برنامج الدفعة)
    _at(1500, isCourse ? 2058 : 2033, 640,
        pw.FittedBox(
          fit: pw.BoxFit.scaleDown,
          child: _t(signTitle, size: 14.5, bold: false, color: PdfColors.black),
        ),
        h: 110),

    // سطر الترخيص
    _at(827, isCourse ? 2369 : 2457, 1700,
        pw.FittedBox(
          fit: pw.BoxFit.scaleDown,
          child: _t(licenseText, size: 11.4, color: _ink),
        ),
        h: 90),
  ];

  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: pw.EdgeInsets.zero,
    theme: theme.data,
    build: (_) => pw.Stack(children: children),
  ));
  return doc.save();
}
