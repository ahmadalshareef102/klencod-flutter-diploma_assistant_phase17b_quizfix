import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'exam_logic.dart';
import 'exam_models.dart';
import 'models.dart';

// ═════════════════════════════ ورقة الاختبار ═════════════════════════════
// المرجع: نموذج امتحان Word (مركز تنمية المجتمع والتعليم - زبيد) — A4 عمودي، إطار صفحة أسود 1.5pt،
// ترويسة ثلاثة أعمدة: الجهة يميناً وشعار وسطاً والقسم/المستوى/المادة/المدرس يساراً،
// شريط تعليمات 1F3864، وأقسام بعنوان DBE5F1 وخلايا أرقام F2F2F2. عرض المحتوى 495pt.

const PdfColor _ink = PdfColor.fromInt(0xFF000000);
const PdfColor _navy = PdfColor.fromInt(0xFF1F3864);
const PdfColor _soft = PdfColor.fromInt(0xFFDBE5F1);
const PdfColor _numFill = PdfColor.fromInt(0xFFF2F2F2);
const PdfColor _greyText = PdfColor.fromInt(0xFF595959);

const double _w = 495; // عرض المحتوى
const double _numW = 28; // خلية رقم السؤال
const List<String> _letters = <String>['أ', 'ب', 'ج', 'د', 'هـ', 'و', 'ز', 'ح'];

/// أرقام عربية هندية للعناوين والدرجات.
String _ar(String s) {
  const west = '0123456789.';
  const east = '٠١٢٣٤٥٦٧٨٩٫';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = west.indexOf(ch);
    b.write(i >= 0 ? east[i] : ch);
  }
  return b.toString();
}

String _marks(double v) {
  if (v != v.roundToDouble()) return '( ${_ar(fmtNum(v))} درجة )';
  final n = v.round();
  if (n == 1) return '( درجة )';
  if (n == 2) return '( درجتان )';
  if (n >= 3 && n <= 10) return '( ${_ar('$n')} درجات )';
  return '( ${_ar('$n')} درجة )';
}

/// درجة القسم، ومعها درجة كل فقرة إن تساوت (كما في النموذج: ١٥ درجة — ٣ درجات لكل تعريف).
String _sectionMarks(ExamPrintSection sec) {
  final items = sec.items;
  if (items.length > 1 &&
      items.every((v) => v.q.points == items.first.q.points)) {
    final per = sec.instruction == 'عرّف ما يلي' ? 'لكل تعريف' : 'لكل سؤال';
    final each = items.first.q.points;
    final eachText = each == 1
        ? 'درجة واحدة'
        : each == 2
            ? 'درجتان'
            : '${_ar(fmtNum(each))} درجات';
    return '( ${_ar(fmtNum(sec.points))} درجة — $eachText $per )';
  }
  return _marks(sec.points);
}

String _durationText(int minutes) {
  if (minutes <= 0) return 'مفتوح';
  if (minutes == 30) return 'نصف ساعة';
  if (minutes == 60) return 'ساعة';
  if (minutes == 90) return 'ساعة ونصف';
  if (minutes == 120) return 'ساعتان';
  return '${_ar('$minutes')} دقيقة';
}

pw.ThemeData? _themeCache;

Future<pw.ThemeData> _theme() async {
  final cached = _themeCache;
  if (cached != null) return cached;
  final reg = pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  final t = pw.ThemeData.withFont(base: reg, bold: bold);
  _themeCache = t;
  return t;
}

pw.Widget _t(
  String text, {
  double size = 10.5,
  bool bold = true,
  PdfColor color = _ink,
  pw.TextAlign align = pw.TextAlign.right,
}) {
  return pw.Text(
    text,
    textAlign: align,
    textDirection: pw.TextDirection.rtl,
    style: pw.TextStyle(
      fontSize: size,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      color: color,
      height: 1.3,
    ),
  );
}

final pw.BorderSide _bs = pw.BorderSide(color: _ink, width: 0.75);

pw.PageTheme _pageTheme(pw.ThemeData theme, {required bool frame}) {
  return pw.PageTheme(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(50, 50, 50, 45),
    theme: theme,
    buildBackground: frame
        ? (pw.Context ctx) => pw.FullPage(
              ignoreMargins: true,
              child: pw.Container(
                margin: const pw.EdgeInsets.all(20),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: _ink, width: 1.5),
                ),
              ),
            )
        : null,
  );
}

// ───────────── الترويسة ─────────────

pw.Widget _box(List<String> lines, pw.TextAlign align) {
  return pw.Container(
    width: 190,
    height: 74,
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    decoration: pw.BoxDecoration(border: pw.Border.all(color: _ink, width: 0.75)),
    child: pw.Column(
      mainAxisAlignment: pw.MainAxisAlignment.center,
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: <pw.Widget>[
        for (final l in lines) _t(l, size: 10, align: align),
      ],
    ),
  );
}

pw.Widget _header({
  required String institute,
  required String entity,
  required String city,
  required String courseName,
  required String trainer,
  required String level,
  required String department,
  Uint8List? logoBytes,
}) {
  // الترتيب الفيزيائي من اليسار: صندوق القسم، الشعار، صندوق الجهة.
  final dept = department.trim();
  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.center,
    children: <pw.Widget>[
      _box(<String>[
        'القسم: ${dept.isEmpty ? '..............' : dept}',
        'المستوى: ${level.isEmpty ? '..............' : level}',
        'المادة: $courseName',
        'مدرس المقرر: ${trainer.isEmpty ? '........................' : trainer}',
      ], pw.TextAlign.right),
      pw.Container(
        width: 115,
        height: 74,
        alignment: pw.Alignment.center,
        child: logoBytes == null
            ? null
            : pw.Image(pw.MemoryImage(logoBytes), width: 44, height: 62, fit: pw.BoxFit.contain),
      ),
      _box(<String>[
        'الجمهورية اليمنية',
        entity.trim().isEmpty ? institute : entity.trim(),
        if (city.trim().isNotEmpty) city.trim(),
        if (dept.isNotEmpty) 'قسم $dept',
      ], pw.TextAlign.center),
    ],
  );
}

pw.Widget _banner(String text) {
  return pw.Container(
    width: _w,
    padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
    alignment: pw.Alignment.center,
    decoration: pw.BoxDecoration(
      color: _navy,
      border: pw.Border.all(color: _ink, width: 0.75),
    ),
    child: _t(text, size: 10, color: PdfColors.white, align: pw.TextAlign.center),
  );
}

// ───────────── الأقسام والأسئلة ─────────────

/// عنوان القسم: خلية العنوان يميناً وخلية الدرجات يساراً (DBE5F1).
pw.Widget _secHead(String title, String marks) {
  return pw.Row(children: <pw.Widget>[
    pw.Container(
      width: 185,
      constraints: const pw.BoxConstraints(minHeight: 24),
      alignment: pw.Alignment.centerLeft,
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: pw.BoxDecoration(
        color: _soft,
        border: pw.Border(top: _bs, left: _bs, bottom: _bs),
      ),
      child: _t(marks, size: 9.5, align: pw.TextAlign.left),
    ),
    pw.Container(
      width: _w - 185,
      constraints: const pw.BoxConstraints(minHeight: 24),
      alignment: pw.Alignment.centerRight,
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: pw.BoxDecoration(
        color: _soft,
        border: pw.Border(top: _bs, left: _bs, right: _bs, bottom: _bs),
      ),
      child: _t(title, size: 10.5, color: _navy),
    ),
  ]);
}

/// سؤال بخلية رقم رمادية يميناً ومحتوى يساراً؛ بلا حد علوي (يشاركه ما فوقه).
pw.Widget _block(pw.Widget content, String num, {double? minH}) {
  return pw.Table(
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
    columnWidths: <int, pw.TableColumnWidth>{
      0: const pw.FixedColumnWidth(_w - _numW),
      1: const pw.FixedColumnWidth(_numW),
    },
    children: <pw.TableRow>[
      pw.TableRow(children: <pw.Widget>[
        pw.Container(
          height: minH,
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: pw.BoxDecoration(border: pw.Border(left: _bs, bottom: _bs)),
          child: content,
        ),
        pw.Container(
          alignment: pw.Alignment.center,
          decoration: pw.BoxDecoration(
            color: _numFill,
            border: pw.Border(left: _bs, right: _bs, bottom: _bs),
          ),
          child: _t(num, align: pw.TextAlign.center),
        ),
      ]),
    ],
  );
}

pw.Widget _mcq(VQuestion v, String num) {
  final q = v.q;
  final opts = <String>[for (final i in v.optionOrder) q.options[i]];
  // المرحلة 16: كل خيار في خلية منظمة بحدود بدل سطر واحد مزدحم.
  // الخيارات القصيرة في صف واحد، والطويلة خليتان في كل صف،
  // والنص كامل دون قصّ (الخلية تتمدد بسطوره).
  final longest =
      opts.fold<int>(0, (m, o) => o.runes.length > m ? o.runes.length : m);
  final perRow = (opts.length <= 4 && longest <= 24) ? opts.length : 2;
  final rows = <pw.TableRow>[];
  for (var start = 0; start < opts.length; start += perRow) {
    final cells = <pw.Widget>[];
    for (var k = 0; k < perRow; k++) {
      final i = start + k;
      cells.add(pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: pw.BoxDecoration(
          border: pw.Border(
            left: _bs,
            right: _bs,
            top: start == 0 ? _bs : pw.BorderSide.none,
            bottom: _bs,
          ),
        ),
        child: i < opts.length
            ? _t('${_letters[i % _letters.length]} / ${opts[i]}', size: 10)
            : pw.SizedBox(),
      ));
    }
    // أول خيار يميناً (RTL): الخلايا تُعكس فيزيائياً للرسم.
    rows.add(pw.TableRow(children: cells.reversed.toList()));
  }
  return _block(
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: <pw.Widget>[
        _t(q.text, size: 10.5),
        pw.SizedBox(height: 4),
        pw.Table(
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
          columnWidths: <int, pw.TableColumnWidth>{
            for (var i = 0; i < perRow; i++) i: const pw.FlexColumnWidth(),
          },
          children: rows,
        ),
      ],
    ),
    num,
  );
}

pw.Widget _tfRow(VQuestion v, String num) {
  return pw.Table(
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
    columnWidths: <int, pw.TableColumnWidth>{
      0: const pw.FixedColumnWidth(62),
      1: const pw.FixedColumnWidth(_w - 62 - _numW),
      2: const pw.FixedColumnWidth(_numW),
    },
    children: <pw.TableRow>[
      pw.TableRow(children: <pw.Widget>[
        pw.Container(
          alignment: pw.Alignment.center,
          decoration: pw.BoxDecoration(border: pw.Border(left: _bs, bottom: _bs)),
          child: _t('(          )', align: pw.TextAlign.center),
        ),
        pw.Container(
          alignment: pw.Alignment.centerRight,
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          decoration: pw.BoxDecoration(border: pw.Border(left: _bs, bottom: _bs)),
          child: _t(v.q.text, size: 10.5),
        ),
        pw.Container(
          alignment: pw.Alignment.center,
          decoration: pw.BoxDecoration(
            color: _numFill,
            border: pw.Border(left: _bs, right: _bs, bottom: _bs),
          ),
          child: _t(num, align: pw.TextAlign.center),
        ),
      ]),
    ],
  );
}

pw.Widget _fill(VQuestion v, String num) {
  final t = v.q.text;
  final hasBlank = t.contains('_') || t.contains('…') || t.contains('...');
  return _block(_t(hasBlank ? t : '$t ..................', size: 10.5), num);
}

pw.Widget _essay(VQuestion v, String num) {
  final h = (56 + v.q.points * 6).clamp(60, 120).toDouble();
  return _block(
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: <pw.Widget>[
        _t(v.q.text, size: 10.5),
        pw.SizedBox(height: 2),
        _t(_marks(v.q.points), size: 8.5, bold: false, color: _greyText),
      ],
    ),
    num,
    minH: h,
  );
}

// ═════════════════════════════ ورقة الاختبار (للطالب) ═════════════════════════════

Future<Uint8List> buildExamPdf({
  required Exam exam,
  required String variant,
  required String institute,
  required String courseName,
  Uint8List? logoBytes,
  String trainer = '',
  String level = '',
  String department = '',
  String entity = '',
  String city = 'زبيد',
  String term = 'الفصل الدراسي الأول ١٤٤٨هـ',
}) async {
  final theme = await _theme();
  final vq = buildVariant(exam, variant);
  final dots = '.' * 84;
  final heading = term.trim().isEmpty
      ? exam.title
      : 'امتحان نهائي لل${term.trim()}';

  final children = <pw.Widget>[
    _header(
      institute: institute,
      entity: entity,
      city: city,
      courseName: courseName,
      trainer: trainer,
      level: level,
      department: department,
      logoBytes: logoBytes,
    ),
    pw.SizedBox(height: 8),
    // المرحلة 16: عنوان الاختبار واسمه واسم الطالب موسّطة بعرض الصفحة.
    pw.SizedBox(
      width: _w,
      child: _t(heading, size: 13, align: pw.TextAlign.center),
    ),
    pw.SizedBox(height: 4),
    pw.SizedBox(
      width: _w,
      child: _t(
        exam.shuffleB ? '${exam.title} — النموذج $variant' : exam.title,
        size: 10,
        bold: false,
        color: _greyText,
        align: pw.TextAlign.center,
      ),
    ),
    pw.SizedBox(height: 6),
    pw.SizedBox(
      width: _w,
      child: pw.FittedBox(
        fit: pw.BoxFit.scaleDown,
        alignment: pw.Alignment.center,
        child: _t('اسم الطالب: $dots', align: pw.TextAlign.center),
      ),
    ),
    pw.SizedBox(height: 3),
    pw.SizedBox(
      width: _w,
      child: _t(
        'الدرجة الكلية: ${_ar(fmtNum(exam.total))} درجة        |        الزمن: ${_durationText(exam.duration)}',
        align: pw.TextAlign.center,
      ),
    ),
    pw.SizedBox(height: 7),
    _banner('استعن بالله ثم أجب عن الأسئلة التالية بوضوح، مع توضيح الخطوات والأمثلة حيثما يلزم.'),
    pw.SizedBox(height: 9),
  ];

  final sections = buildPrintSections(vq);
  for (var sec = 0; sec < sections.length; sec++) {
    final section = sections[sec];
    final group = section.items;
    children.add(_secHead(
        'السؤال ${ordinalAr(sec)} : ${section.instruction}',
        _sectionMarks(section)));
    for (var i = 0; i < group.length; i++) {
      final num = _ar('${i + 1}');
      switch (section.type) {
        case QType.mcq:
          children.add(_mcq(group[i], num));
        case QType.tf:
          children.add(_tfRow(group[i], num));
        case QType.fill:
          children.add(_fill(group[i], num));
        case QType.essay:
          children.add(_essay(group[i], num));
      }
    }
    children.add(pw.SizedBox(height: 10));
  }
  children.add(pw.SizedBox(height: 4));
  children.add(pw.SizedBox(
    width: _w,
    child: _t('كلي أمل بصواب إجابتكم', size: 11, align: pw.TextAlign.center),
  ));

  final doc = pw.Document(title: exam.title, author: institute);
  doc.addPage(pw.MultiPage(
    pageTheme: _pageTheme(theme, frame: true),
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    build: (pw.Context ctx) => children,
  ));
  return doc.save();
}

// ═════════════════════════════ نموذج الإجابة (للمعلم) ═════════════════════════════

String _modelAnswer(VQuestion v) {
  final q = v.q;
  switch (q.type) {
    case QType.mcq:
      final pos = v.correctPosition;
      if (pos < 0) return '—';
      return _letters[pos % _letters.length];
    case QType.tf:
      return q.answer == 'true' ? 'صح' : 'خطأ';
    case QType.fill:
      return q.answer.isEmpty ? '—' : q.answer.replaceAll('|', ' أو ');
    case QType.essay:
      return q.answer.isEmpty ? 'تصحيح يدوي حسب الفكرة العامة' : q.answer;
  }
}

/// جدول إجابات: صف أرقام (F2F2F2) فوق صف إجابات، [perRow] عموداً.
pw.Widget _keyGrid(List<VQuestion> group, int start, int perRow, QType t) {
  final nums = <pw.Widget>[];
  final answers = <pw.Widget>[];
  for (var k = 0; k < perRow; k++) {
    final i = start + k;
    final has = i < group.length;
    nums.add(pw.Container(
      alignment: pw.Alignment.center,
      padding: const pw.EdgeInsets.symmetric(vertical: 4),
      child: has ? _t(_ar('${i + 1}'), align: pw.TextAlign.center) : pw.SizedBox(),
    ));
    answers.add(pw.Container(
      alignment: pw.Alignment.center,
      padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 6),
      child: has
          ? _t(_modelAnswer(group[i]),
              size: t == QType.fill ? 9 : 10.5, bold: false, align: pw.TextAlign.center)
          : pw.SizedBox(),
    ));
  }
  return pw.Table(
    border: pw.TableBorder.all(color: _ink, width: 0.75),
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    children: <pw.TableRow>[
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: _numFill),
        children: nums.reversed.toList(),
      ),
      pw.TableRow(children: answers.reversed.toList()),
    ],
  );
}

Future<Uint8List> buildAnswerKeyPdf({
  required Exam exam,
  required String variant,
  required String institute,
  required String courseName,
}) async {
  final theme = await _theme();
  final vq = buildVariant(exam, variant);
  final children = <pw.Widget>[
    _t('نموذج الإجابة (للمعلم)', size: 13, color: _navy),
    pw.SizedBox(height: 2),
    _t(
      exam.shuffleB
          ? 'لا يُطبع مع ورقة الطلاب — $courseName — النموذج $variant'
          : 'لا يُطبع مع ورقة الطلاب — $courseName',
      size: 10,
      bold: false,
    ),
    pw.SizedBox(height: 4),
    pw.Container(height: 1.5, color: _navy),
    pw.SizedBox(height: 10),
  ];

  final sections = buildPrintSections(vq);
  for (var sec = 0; sec < sections.length; sec++) {
    final section = sections[sec];
    final t = section.type;
    final group = section.items;
    children.add(_t(
        'السؤال ${ordinalAr(sec)} : ${section.instruction} ${_sectionMarks(section)}',
        size: 11));
    children.add(pw.SizedBox(height: 4));
    if (t == QType.essay) {
      for (var i = 0; i < group.length; i++) {
        children.add(pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 4),
          child: _t('${_ar('${i + 1}')}) ${_modelAnswer(group[i])}  (${_ar(fmtNum(group[i].q.points))} درجة)',
              size: 10, bold: false),
        ));
      }
    } else {
      final perRow = t == QType.fill ? 5 : 10;
      for (var s = 0; s < group.length; s += perRow) {
        children.add(_keyGrid(group, s, perRow, t));
        children.add(pw.SizedBox(height: 6));
      }
    }
    children.add(pw.SizedBox(height: 8));
  }
  children.add(_t('مجموع الدرجات: ${_ar(fmtNum(exam.total))}', size: 11, align: pw.TextAlign.center));

  final doc = pw.Document(title: 'نموذج الإجابة - ${exam.title}', author: institute);
  doc.addPage(pw.MultiPage(
    pageTheme: _pageTheme(theme, frame: false),
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    build: (pw.Context ctx) => children,
  ));
  return doc.save();
}
