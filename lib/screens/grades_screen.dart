import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/export_utils.dart';
import '../core/models.dart';
import '../core/widgets.dart';
import '../core/student_documents.dart';

class GradeBand {
  final String label;
  final double min;
  const GradeBand(this.label, this.min);
  Map<String, Object> toJson() => {'label': label, 'min': min};
}

const List<GradeBand> defaultGradeBands = <GradeBand>[
  GradeBand('ممتاز', 90),
  GradeBand('جيد جداً', 80),
  GradeBand('جيد', 70),
  GradeBand('مقبول', 60),
  GradeBand('راسب', 0),
];

class GradesScreen extends StatefulWidget {
  const GradesScreen({super.key});
  @override
  State<GradesScreen> createState() => _GradesScreenState();
}

class _GradesScreenState extends State<GradesScreen> {
  int? _courseId;
  Map<int, double> _grades = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = AppScope.of(context);
    if (_courseId == null && app.courses.isNotEmpty) {
      _courseId = app.courses.first.id;
      _load();
    }
  }

  Future<void> _load() async {
    if (_courseId == null) return;
    final g = await AppDb.instance.gradesForCourse(_courseId!);
    if (mounted) setState(() => _grades = g);
  }

  List<GradeBand> _bands(AppState app) {
    try {
      final raw = jsonDecode(app.settings['grade_scale'] ?? '');
      if (raw is List) {
        final list = raw.whereType<Map>().map((e) => GradeBand(
          '${e['label']}', (e['min'] as num).toDouble())).toList();
        if (list.length == 5) return list;
      }
    } catch (_) {}
    return defaultGradeBands;
  }

  String _rating(double score, List<GradeBand> bands) {
    for (final b in bands) { if (score >= b.min) return b.label; }
    return 'راسب';
  }

  Future<void> _editGrade(Student student) async {
    final ctrl = TextEditingController(text: _grades[student.id]?.toString() ?? '');
    final value = await showDialog<double>(context: context, builder: (ctx) => AlertDialog(
      title: Text('درجة ${student.name}'),
      content: TextField(controller: ctrl, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'الدرجة من 100', helperText: 'اترك الحقل فارغاً لإلغاء الرصد')),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () { final v = double.tryParse(ctrl.text.trim()); if (ctrl.text.trim().isEmpty) { Navigator.pop(ctx, -1); } else if (v != null && v >= 0 && v <= 100) { Navigator.pop(ctx, v); } }, child: const Text('حفظ'))],
    ));
    if (value == null) return;
    if (value == -1) { await AppDb.instance.deleteGrade(_courseId!, student.id!); }
    else { await AppDb.instance.saveGrade(_courseId!, student.id!, value); }
    if (mounted) AppScope.read(context).bump(); // تحديث لوحة المتابعة
    await _load();
  }

  Future<void> _editScale() async {
    final app = AppScope.read(context);
    final bands = _bands(app);
    final ctrls = bands
        .map((b) => TextEditingController(text: b.min.toString()))
        .toList();
    final labels = bands
        .map((b) => TextEditingController(text: b.label))
        .toList();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('سلّم التقدير'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(5, (i) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: labels[i],
                            decoration: InputDecoration(
                              labelText: 'التقدير ${i + 1}',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 88,
                          child: TextField(
                            controller: ctrls[i],
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration:
                                const InputDecoration(labelText: 'من %'),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ'),
            ),
          ],
        );
      },
    );

    if (ok != true) return;

    final updated = <GradeBand>[];
    for (var i = 0; i < 5; i++) {
      final n = double.tryParse(ctrls[i].text.trim());
      if (labels[i].text.trim().isEmpty ||
          n == null ||
          n < 0 ||
          n > 100) {
        if (mounted) {
          showSnack(context, 'تحقق من أسماء التقديرات وحدودها (0–100)');
        }
        return;
      }
      updated.add(GradeBand(labels[i].text.trim(), n));
    }

    updated.sort((a, b) => b.min.compareTo(a.min));
    if (updated.last.min != 0 ||
        updated.map((e) => e.min).toSet().length != 5) {
      if (mounted) {
        showSnack(context, 'يجب أن يبدأ آخر حد من 0 وأن تكون الحدود مختلفة');
      }
      return;
    }

    await app.setSettingValue(
      'grade_scale',
      jsonEncode(updated.map((e) => e.toJson()).toList()),
    );
    if (mounted) setState(() {});
  }

  Future<List<Map<String, Object?>>> _reportRows() async {
    final app = AppScope.read(context);
    final records = await AppDb.instance.gradeRecords(app.cohortId!);
    final byPair = <String,double>{for (final r in records) '${r['course_id']}:${r['student_id']}': (r['score'] as num).toDouble()};
    final rows = <Map<String,Object?>>[];
    for (final st in app.students) {
      final scores = app.courses.map((c)=>byPair['${c.id}:${st.id}']).toList();
      final complete = scores.every((s)=>s != null);
      final total = scores.fold<double>(0,(a,s)=>a+(s ?? 0));
      rows.add({'student':st,'scores':scores,'complete':complete,'total':total,'average':complete && scores.isNotEmpty ? total/scores.length : null});
    }
    rows.sort((a,b) => ((b['average'] as double?) ?? -1).compareTo((a['average'] as double?) ?? -1));
    return rows;
  }

  Future<void> _exportCsv() async {
    final app = AppScope.read(context); final rows = await _reportRows();
    final header = ['الترتيب','رقم الطالب','اسم الطالب', ...app.courses.map((c)=>c.name), 'المجموع من ${app.courses.length*100}', 'المعدل %','التقدير','حالة الرصد'];
    final bands = _bands(app);
    String cell(Object? v) => '"${('$v').replaceAll('"','""')}"';
    final out = <String>[header.map(cell).join(',')];
    for (var i=0;i<rows.length;i++) {
      final r=rows[i]; final st=r['student'] as Student; final scores=r['scores'] as List<double?>; final avg=r['average'] as double?;
      out.add([r['average'] == null ? '' : '${i+1}',st.number,st.name,...scores.map((s)=>s == null ? '' : s.toStringAsFixed(2)),(r['total'] as double).toStringAsFixed(2),avg?.toStringAsFixed(2) ?? '',avg == null ? '' : _rating(avg,bands),r['complete'] == true ? 'مكتمل' : 'غير مكتمل'].map(cell).join(','));
    }
    final bom = [0xEF,0xBB,0xBF]; final bytes = Uint8List.fromList([...bom,...utf8.encode(out.join('\r\n'))]);
    await shareBytes(bytes,'كشف_درجات_${app.currentCohort?.name ?? 'الدفعة'}.csv','text/csv',text:'كشف درجات الدفعة');
  }

  Future<void> _printReport() async {
    final app = AppScope.read(context);
    final rows = await _reportRows();
    final bands = _bands(app);
    final data = <CohortRow>[];
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final st = r['student'] as Student;
      final scores = r['scores'] as List<double?>;
      final avg = r['average'] as double?;
      data.add(CohortRow(
        rank: avg == null ? '—' : '${i + 1}',
        number: st.number,
        name: st.name,
        scores: scores.map((s) => s == null ? '—' : s.toStringAsFixed(0)).toList(),
        total: (r['total'] as double).toStringAsFixed(0),
        average: avg == null ? 'غير مكتمل' : '${avg.toStringAsFixed(2)}%',
        rating: avg == null ? '—' : _rating(avg, bands),
      ));
    }
    final bytes = await buildCohortTranscript(
      cohortName: app.currentCohort?.name ?? '',
      courseNames: app.courses.map((c) => c.name).toList(),
      rows: data,
    );
    await printPdfBytes(bytes, 'كشف_درجات.pdf');
  }

  Future<Map<int,double>> _studentScores(Student student) async {
    final records = await AppDb.instance.gradeRecords(AppScope.read(context).cohortId!);
    return <int,double>{
      for (final r in records)
        if (r['student_id'] == student.id)
          r['course_id'] as int: (r['score'] as num).toDouble(),
    };
  }

  Future<void> _printStudent(Student student) async {
    final app = AppScope.read(context);
    final scores = await _studentScores(student);
    final bytes = await buildStudentTranscript(
      institute: app.instituteName,
      student: student,
      courses: app.courses,
      scores: scores,
      rating: (v) => _rating(v, _bands(app)),
      cohort: app.currentCohort?.name ?? '',
      registrar: app.settings['registrar_name'] ?? 'أ/ متعبة محمد فارع',
      trainer: app.settings['trainer_name'] ?? 'م/ أسامة محمد رامي',
      director: app.settings['director_name'] ?? 'أ/ نبيل عبدالرزاق القنبولي',
    );
    await printPdfBytes(bytes, 'كشف_درجات_${student.name}.pdf');
  }

  Future<void> _printCertificate(Student student) async {
    final app = AppScope.read(context);
    final scores = await _studentScores(student);
    final complete = app.courses.isNotEmpty && app.courses.every((c) => scores.containsKey(c.id));
    final total = app.courses.fold<double>(0, (a,c) => a + (scores[c.id] ?? 0));
    final avg = complete ? total / app.courses.length : null;
    if (avg == null) {
      if (mounted) showSnack(context, 'لا يمكن إصدار الشهادة قبل رصد درجات جميع المواد');
      return;
    }
    final dates = app.courses.map((c) => c.startDate).whereType<String>().where((s)=>s.isNotEmpty).toList()..sort();
    final ends = app.courses.map((c) => c.endDate).whereType<String>().where((s)=>s.isNotEmpty).toList()..sort();
    final now = DateTime.now();
    final issue = '${now.year}-${now.month.toString().padLeft(2,'0')}-${now.day.toString().padLeft(2,'0')}';
    final co = app.currentCohort;
    final isCourse = co?.isCourse ?? false;
    final firstName = app.courses.isEmpty ? '' : app.courses.first.name;
    final trainerName = (co?.trainer.isNotEmpty ?? false)
        ? co!.trainer
        : (app.settings['trainer_name'] ?? 'م/ أسامة محمد رامي');
    final bytes = await buildDiplomaCertificate(
      isCourse: isCourse,
      courseNameAr: (co?.programAr.isNotEmpty ?? false) ? co!.programAr : firstName,
      courseNameEn: (co?.programEn.isNotEmpty ?? false) ? co!.programEn : firstName,
      signTitle: (co?.signTitle.isNotEmpty ?? false)
          ? co!.signTitle
          : (isCourse ? 'مدرب الدورة' : 'قسم ${co?.department ?? ''}'.trim()),
      institute: app.instituteName,
      student: student,
      diplomaName: (co?.programEn.isNotEmpty ?? false) ? co!.programEn : (app.settings['diploma_name'] ?? 'Computer Diploma - Application Programs'),
      average: avg,
      grade: _rating(avg, _bands(app)),
      registration: app.settings['certificate_prefix'] == null || app.settings['certificate_prefix']!.isEmpty
          ? '${app.currentCohort?.id ?? 1}${student.number.toString().padLeft(4,'0')}'
          : '${app.settings['certificate_prefix']}-${student.number.toString().padLeft(4,'0')}',
      startDate: dates.isEmpty ? '' : dates.first,
      endDate: ends.isEmpty ? '' : ends.last,
      issueDate: issue,
      trainingHours: app.courses.fold<int>(0, (a,c) => a + c.hours),
      registrar: app.settings['registrar_name'] ?? 'أ/ متعبة محمد فارع',
      trainer: trainerName,
      director: app.settings['director_name'] ?? 'أ/ نبيل عبدالرزاق القنبولي',
      logoPath: app.instituteLogoPath,
      birthplace: student.birthPlace.isEmpty ? '—' : student.birthPlace,
      birthDate: student.birthDate.isEmpty ? '—' : student.birthDate,
      nationality: student.nationality.isEmpty ? 'يمني' : student.nationality,
      diplomaNameAr: (co?.programAr.isNotEmpty ?? false) ? co!.programAr : (app.settings['diploma_name_ar'] ?? 'دبلوم حاسوب - برامج تطبيقية'),
      instituteEn: app.settings['institute_en'] ?? 'Smart Skills Institute For Trining and Qualification',
      licenseText: app.settings['license_text'] ?? 'مرخص من وزارة التربية والتعليم والبحث العلمي برقم ( غ غ .. 47 - 22 - 0 )',
    );
    await printPdfBytes(bytes, 'شهادة_${student.name}.pdf');
  }

  pw.Widget _pdfCell(String value, pw.Font font) => pw.Padding(padding: const pw.EdgeInsets.all(4), child: pw.Text(value, textAlign: pw.TextAlign.center, style: pw.TextStyle(font:font,fontSize:7)));

  @override
  Widget build(BuildContext context) {
    final app=AppScope.of(context);
    if (app.studentMode) {
      return const Scaffold(body: EmptyState(icon: Icons.visibility_off_rounded, title: 'الدرجات مخفية', message: 'اخرج من وضع عرض الطالب بالرقم السري لعرض الدرجات.'));
    } final bands=_bands(app); Course? course; for (final c in app.courses) { if (c.id == _courseId) course = c; }
    return Scaffold(appBar: AppBar(title: const Text('الأوزان والدرجات والكشوف'), actions: [IconButton(tooltip:'سلّم التقدير',onPressed:_editScale,icon:const Icon(Icons.tune)),PopupMenuButton<String>(onSelected:(v){if(v=='csv')_exportCsv();if(v=='pdf')_printReport();},itemBuilder:(_)=>const [PopupMenuItem(value:'pdf',child:Text('طباعة / PDF')),PopupMenuItem(value:'csv',child:Text('تصدير Excel / CSV'))])]),
      body: ListView(padding: const EdgeInsets.all(16),children: [
        AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start,children: [const Text('نظام احتساب المعدل',style:TextStyle(fontWeight:FontWeight.bold,fontSize:16)),const SizedBox(height:6),const Text('أوزان متساوية: كل مادة من 100 درجة، والمعدل النهائي هو متوسط درجات جميع المواد. لا يُصدر معدل نهائي قبل اكتمال رصدها.'),const SizedBox(height:10),Wrap(spacing:8,runSpacing:8,children: [for(final b in bands) Chip(label:Text('${b.label}: ${b.min.toStringAsFixed(0)}% فأعلى'))]),TextButton.icon(onPressed:_editScale,icon:const Icon(Icons.edit),label:const Text('تعديل سلّم التقدير'))])),
        const SizedBox(height:12),
        if(app.courses.isNotEmpty) DropdownButtonFormField<int>(value:_courseId,decoration:const InputDecoration(labelText:'المادة'),items:app.courses.map((c)=>DropdownMenuItem(value:c.id,child:Text(c.name))).toList(),onChanged:(v){setState(()=>_courseId=v);_load();}),
        const SizedBox(height:12),
        if(course!=null) Row(children:[Expanded(child:Text('رصد درجات: ${course.name}',style:const TextStyle(fontWeight:FontWeight.bold))),Text('${_grades.length}/${app.students.length} مكتمل')]),
        const SizedBox(height:6),
        if(app.students.isEmpty) const EmptyState(icon:Icons.people_outline,title:'لا يوجد طلاب',message:'أضف الطلاب أولاً لبدء رصد الدرجات.'),
        ...app.students.map((st){final score=_grades[st.id];return Card(child:ListTile(leading:CircleAvatar(child:Text('${st.number}')),title:Text(st.name),subtitle:Text(score==null?'لم تُرصد الدرجة':'${score.toStringAsFixed(2)} من 100 • ${_rating(score,bands)}'),trailing:Wrap(children:[IconButton(tooltip:'طباعة كشف الطالب',icon:const Icon(Icons.print_outlined),onPressed:()=>_printStudent(st)),IconButton(tooltip:'إصدار الشهادة',icon:const Icon(Icons.workspace_premium_outlined),onPressed:()=>_printCertificate(st)),IconButton(tooltip:'تعديل الدرجة',icon:const Icon(Icons.edit_outlined),onPressed:()=>_editGrade(st))]),onTap:()=>_editGrade(st)));}),
        const Divider(height:24),
        const Text('كشوف الدرجات',style:TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
        const SizedBox(height:8),
        FilledButton.icon(onPressed:app.students.isEmpty?null:_printReport,icon:const Icon(Icons.picture_as_pdf),label:const Text('معاينة وطباعة كشف الدفعة PDF')),
        OutlinedButton.icon(onPressed:app.students.isEmpty?null:_exportCsv,icon:const Icon(Icons.table_view),label:const Text('تصدير كشف الدرجات إلى Excel (CSV)')),
      ]));
  }
}
