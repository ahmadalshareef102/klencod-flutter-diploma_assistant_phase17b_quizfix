import 'package:url_launcher/url_launcher.dart';

import 'fees.dart';

const String defaultPayMessage =
    'السلام عليكم {الاسم}\\n'
    'تم استلام مبلغ {المبلغ} {العملة} ({البيان}) بسند رقم {السند} بتاريخ {التاريخ}.\\n'
    '{الحالة}\\n'
    '{المعهد}';

/// يملأ قالب الرسالة. المتغيرات: {الاسم} {المبلغ} {العملة} {البيان} {السند}
/// {التاريخ} {المدفوع} {المستحق} {المتبقي} {الحالة} {المعهد}
String buildPaymentMessage({
  required String template,
  required String studentName,
  required String institute,
  required String currency,
  required FeeSummary fee,
  Payment? payment,
}) {
  final rest = fee.remaining;
  final status = !fee.hasFee
      ? ''
      : rest <= 0
          ? 'تم سداد الرسوم كاملةً، شكراً لكم.'
          : 'المتبقي عليكم: ${fmtMoney(rest)} $currency.';
  final map = <String, String>{
    '{الاسم}': studentName,
    '{المبلغ}': payment == null ? '' : fmtMoney(payment.amount),
    '{العملة}': currency,
    '{البيان}': payment == null || payment.purpose.isEmpty ? 'رسوم دراسية' : payment.purpose,
    '{السند}': payment == null ? '' : '${payment.receiptNo}',
    '{التاريخ}': payment == null ? '' : payment.date.replaceAll('-', '/'),
    '{المدفوع}': fmtMoney(fee.paid),
    '{المستحق}': fmtMoney(fee.due),
    '{المتبقي}': fmtMoney(rest < 0 ? 0 : rest),
    '{الحالة}': status,
    '{المعهد}': institute,
  };
  var out = template.replaceAll(r'\n', '\n');
  map.forEach((k, v) => out = out.replaceAll(k, v));
  return out.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

/// تذكير بالمتبقي (دون دفعة محددة).
String buildReminderMessage({
  required String studentName,
  required String institute,
  required String currency,
  required FeeSummary fee,
}) =>
    'السلام عليكم $studentName\n'
    'نذكّركم بأن المتبقي من رسوم الدراسة: ${fmtMoney(fee.remaining < 0 ? 0 : fee.remaining)} $currency '
    '(المدفوع ${fmtMoney(fee.paid)} من ${fmtMoney(fee.due)}).\n'
    '$institute';

/// يحوّل رقماً يمنياً/دولياً إلى صيغة واتساب (أرقام فقط مع رمز الدولة 967).
String normalizePhone(String raw) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  final b = StringBuffer();
  for (final ch in raw.split('')) {
    final i = ar.indexOf(ch);
    b.write(i >= 0 ? '$i' : ch);
  }
  var d = b.toString().replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('00')) d = d.substring(2);
  if (d.startsWith('967')) return d;
  if (d.startsWith('0')) d = d.substring(1);
  if (d.length == 9) return '967$d';
  return d;
}

Future<bool> openWhatsApp(String phone, String message) => launchUrl(
      Uri.parse(
          'https://wa.me/${normalizePhone(phone)}?text=${Uri.encodeComponent(message)}'),
      mode: LaunchMode.externalApplication,
    );

Future<bool> openSms(String phone, String message) => launchUrl(
      Uri(
        scheme: 'sms',
        path: normalizePhone(phone).startsWith('967')
            ? '+${normalizePhone(phone)}'
            : phone,
        queryParameters: <String, String>{'body': message},
      ),
    );

/// رسالة نتيجة الطالب: درجات المواد المرصودة، والمعدل والتقدير عند اكتمالها.
String buildResultMessage({
  required String studentName,
  required String institute,
  required List<String> courseNames,
  required List<double?> scores,
  required String Function(double) rating,
}) {
  final b = StringBuffer('السلام عليكم $studentName\nنتيجتك في $institute:\n');
  var total = 0.0;
  var complete = courseNames.isNotEmpty;
  for (var i = 0; i < courseNames.length; i++) {
    final s = i < scores.length ? scores[i] : null;
    if (s == null) {
      complete = false;
      b.writeln('- ${courseNames[i]}: لم تُرصد بعد');
    } else {
      total += s;
      b.writeln('- ${courseNames[i]}: ${s.toStringAsFixed(0)} من 100 (${rating(s)})');
    }
  }
  if (complete) {
    final avg = total / courseNames.length;
    b.writeln('المعدل العام: ${avg.toStringAsFixed(2)}% — التقدير: ${rating(avg)}');
  } else {
    b.writeln('المعدل العام يظهر بعد رصد درجات جميع المواد.');
  }
  b.write('بالتوفيق والنجاح.');
  return b.toString();
}
