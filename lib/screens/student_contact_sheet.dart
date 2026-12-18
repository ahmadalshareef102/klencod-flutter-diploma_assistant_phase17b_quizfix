import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/export_utils.dart';
import '../core/fees.dart';
import '../core/fees_pdf.dart';
import '../core/models.dart';
import '../core/notify.dart';
import '../core/platform.dart';
import '../core/student_documents.dart';
import '../core/widgets.dart';
import 'grades_screen.dart' show GradeBand, defaultGradeBands;

/// تواصل ومشاركة من بطاقة الطالب (المرحلة 10):
/// نتيجة وتذكير قسط عبر واتساب بصياغة قابلة للتعديل،
/// ومشاركة كشف الدرجات والشهادة وآخر إيصال PDF.
/// لا يُرسل شيء دون ضغط المستخدم ومراجعة النص.

List<GradeBand> _bands(AppState app) {
  try {
    final raw = jsonDecode(app.settings['grade_scale'] ?? '');
    if (raw is List) {
      final list = raw
          .whereType<Map>()
          .map((e) => GradeBand('${e['label']}', (e['min'] as num).toDouble()))
          .toList();
      if (list.length == 5) return list;
    }
  } catch (_) {}
  return defaultGradeBands;
}

String _rating(double score, List<GradeBand> bands) {
  for (final b in bands) {
    if (score >= b.min) return b.label;
  }
  return 'راسب';
}

Future<Map<int, double>> _scores(BuildContext context, Student s) async {
  final app = AppScope.read(context);
  if (app.cohortId == null) return <int, double>{};
  final records = await AppDb.instance.gradeRecords(app.cohortId!);
  return <int, double>{
    for (final r in records)
      if (r['student_id'] == s.id)
        r['course_id'] as int: (r['score'] as num).toDouble(),
  };
}

Future<String?> _phone(BuildContext context, Student s) async {
  var phone = s.phone.trim();
  if (phone.isEmpty) {
    final v = await askText(context,
        title: 'رقم هاتف ${s.name}',
        label: 'رقم الواتساب أو الجوال (مثال: 777123456)');
    if (v == null || v.trim().isEmpty) return null;
    phone = v.trim();
  }
  return phone;
}

/// يعرض الرسالة قابلة للتعديل، ثم يفتح واتساب أو الرسائل النصية.
Future<void> _sendEditable(
    BuildContext context, Student s, String title, String initial) async {
  final phone = await _phone(context, s);
  if (phone == null || !context.mounted) return;
  final ctrl = TextEditingController(text: initial);
  final how = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            20, 0, 20, 16 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(title,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text('راجع النص وعدّله إن أردت، فلن يُرسل شيء إلا بضغطك.',
                style: TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            TextField(
              controller: ctrl,
              maxLines: 10,
              minLines: 4,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, 'wa'),
              icon: const Icon(Icons.chat_rounded),
              label: const Text('إرسال عبر واتساب'),
            ),
            if (!isDesktop)
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(ctx, 'sms'),
                icon: const Icon(Icons.sms_outlined),
                label: const Text('إرسال رسالة نصية'),
              ),
          ],
        ),
      ),
    ),
  );
  if (how == null) return;
  final msg = ctrl.text.trim();
  if (msg.isEmpty) return;
  final ok =
      how == 'wa' ? await openWhatsApp(phone, msg) : await openSms(phone, msg);
  if (!ok && context.mounted) showSnack(context, 'تعذّر فتح التطبيق');
}

Future<void> sendStudentResult(BuildContext context, Student s) async {
  final app = AppScope.read(context);
  final scores = await _scores(context, s);
  if (!context.mounted) return;
  if (scores.isEmpty) {
    showSnack(context, 'لا درجات مرصودة لهذا الطالب بعد');
    return;
  }
  final bands = _bands(app);
  final msg = buildResultMessage(
    studentName: s.name,
    institute: app.instituteName,
    courseNames: app.courses.map((c) => c.name).toList(),
    scores: app.courses.map((c) => scores[c.id]).toList(),
    rating: (v) => _rating(v, bands),
  );
  await _sendEditable(context, s, 'إرسال نتيجة ${s.name}', msg);
}

Future<void> sendInstallmentReminder(BuildContext context, Student s) async {
  final app = AppScope.read(context);
  if (app.cohortId == null) return;
  final rows = await AppDb.instance.feeRows(app.cohortId!);
  if (!context.mounted) return;
  final fee = buildFeeSummaries(<Student>[s], rows, app.cohortFee)[s.id!];
  if (fee == null || !fee.hasFee) {
    showSnack(context, 'لا رسوم مسجلة لهذا الطالب');
    return;
  }
  if (fee.remaining <= 0) {
    showSnack(context, 'رسوم هذا الطالب مسددة كاملة');
    return;
  }
  final msg = buildReminderMessage(
      studentName: s.name,
      institute: app.instituteName,
      currency: app.currency,
      fee: fee);
  await _sendEditable(context, s, 'تذكير قسط ${s.name}', msg);
}

Future<void> _sharePdf(BuildContext context, Uint8List bytes, String name,
        String title, Student s) =>
    shareBytes(bytes, name, 'application/pdf', text: '$title — ${s.name}');

Future<void> shareStudentTranscript(BuildContext context, Student s) async {
  final app = AppScope.read(context);
  final scores = await _scores(context, s);
  if (!context.mounted) return;
  final bytes = await buildStudentTranscript(
    institute: app.instituteName,
    student: s,
    courses: app.courses,
    scores: scores,
    rating: (v) => _rating(v, _bands(app)),
    cohort: app.currentCohort?.name ?? '',
    registrar: app.settings['registrar_name'] ?? 'أ/ متعبة محمد فارع',
    trainer: app.settings['trainer_name'] ?? 'م/ أسامة محمد رامي',
    director: app.settings['director_name'] ?? 'أ/ نبيل عبدالرزاق القنبولي',
  );
  if (!context.mounted) return;
  await _sharePdf(context, bytes, 'transcript_${s.number}.pdf', 'كشف درجات', s);
}

Future<void> shareStudentCertificate(BuildContext context, Student s) async {
  final app = AppScope.read(context);
  final scores = await _scores(context, s);
  if (!context.mounted) return;
  final complete =
      app.courses.isNotEmpty && app.courses.every((c) => scores.containsKey(c.id));
  if (!complete) {
    showSnack(context, 'لا يمكن إصدار الشهادة قبل رصد درجات جميع المواد');
    return;
  }
  final total = app.courses.fold<double>(0, (a, c) => a + (scores[c.id] ?? 0));
  final avg = total / app.courses.length;
  final dates = app.courses
      .map((c) => c.startDate)
      .whereType<String>()
      .where((e) => e.isNotEmpty)
      .toList()
    ..sort();
  final ends = app.courses
      .map((c) => c.endDate)
      .whereType<String>()
      .where((e) => e.isNotEmpty)
      .toList()
    ..sort();
  final now = DateTime.now();
  final issue =
      '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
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
    student: s,
    diplomaName: (co?.programEn.isNotEmpty ?? false)
        ? co!.programEn
        : (app.settings['diploma_name'] ??
            'Computer Diploma - Application Programs'),
    average: avg,
    grade: _rating(avg, _bands(app)),
    registration: app.settings['certificate_prefix'] == null ||
            app.settings['certificate_prefix']!.isEmpty
        ? '${app.currentCohort?.id ?? 1}${s.number.toString().padLeft(4, '0')}'
        : '${app.settings['certificate_prefix']}-${s.number.toString().padLeft(4, '0')}',
    startDate: dates.isEmpty ? '' : dates.first,
    endDate: ends.isEmpty ? '' : ends.last,
    issueDate: issue,
    trainingHours: app.courses.fold<int>(0, (a, c) => a + c.hours),
    registrar: app.settings['registrar_name'] ?? 'أ/ متعبة محمد فارع',
    trainer: trainerName,
    director: app.settings['director_name'] ?? 'أ/ نبيل عبدالرزاق القنبولي',
    logoPath: app.instituteLogoPath,
    birthplace: s.birthPlace.isEmpty ? '—' : s.birthPlace,
    birthDate: s.birthDate.isEmpty ? '—' : s.birthDate,
    nationality: s.nationality.isEmpty ? 'يمني' : s.nationality,
    diplomaNameAr: (co?.programAr.isNotEmpty ?? false)
        ? co!.programAr
        : (app.settings['diploma_name_ar'] ?? 'دبلوم حاسوب - برامج تطبيقية'),
    instituteEn: app.settings['institute_en'] ??
        'Smart Skills Institute For Trining and Qualification',
    licenseText: app.settings['license_text'] ??
        'مرخص من وزارة التربية والتعليم والبحث العلمي برقم ( غ غ .. 47 - 22 - 0 )',
  );
  if (!context.mounted) return;
  await _sharePdf(context, bytes, 'certificate_${s.number}.pdf', 'شهادة', s);
}

Future<void> shareLastReceipt(BuildContext context, Student s) async {
  final app = AppScope.read(context);
  if (app.cohortId == null) return;
  final pays = await AppDb.instance.paymentsOf(s.id!);
  if (!context.mounted) return;
  if (pays.isEmpty) {
    showSnack(context, 'لا دفعات مسجلة لهذا الطالب بعد');
    return;
  }
  final payments = pays.map(Payment.fromMap).toList();
  final p = payments.last;
  final rows = await AppDb.instance.feeRows(app.cohortId!);
  if (!context.mounted) return;
  final fee = buildFeeSummaries(<Student>[s], rows, app.cohortFee)[s.id!];
  final upto =
      payments.where((x) => x.id <= p.id).fold<double>(0, (a, x) => a + x.amount);
  final bytes = await buildReceiptPdf(
    payment: p,
    studentName: s.name,
    remainingAfter: fee == null || !fee.hasFee ? null : fee.due - upto,
  );
  if (!context.mounted) return;
  await _sharePdf(
      context, bytes, 'receipt_${p.receiptNo}.pdf', 'سند قبض رقم ${p.receiptNo}', s);
}
