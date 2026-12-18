import 'models.dart';

/// دفعة مالية (سند قبض).
class Payment {
  final int id;
  final int studentId;
  final int receiptNo;
  final double amount;
  final String currency;
  final String date; // yyyy-MM-dd
  final String method;
  final String receivedFrom;
  final String purpose;

  const Payment({
    required this.id,
    required this.studentId,
    required this.receiptNo,
    required this.amount,
    required this.currency,
    required this.date,
    required this.method,
    required this.receivedFrom,
    required this.purpose,
  });

  factory Payment.fromMap(Map<String, Object?> m) => Payment(
        id: m['id'] as int,
        studentId: m['student_id'] as int,
        receiptNo: m['receipt_no'] as int,
        amount: (m['amount'] as num).toDouble(),
        currency: (m['currency'] as String?) ?? '',
        date: (m['date'] as String?) ?? '',
        method: (m['method'] as String?) ?? 'نقداً',
        receivedFrom: (m['received_from'] as String?) ?? '',
        purpose: (m['purpose'] as String?) ?? '',
      );
}

/// ملخص رسوم طالب واحد.
class FeeSummary {
  final double? ownFee; // null = رسوم الدفعة الافتراضية
  final double cohortFee;
  final double discount;
  final double paid;
  final String note;

  const FeeSummary({
    required this.ownFee,
    required this.cohortFee,
    required this.discount,
    required this.paid,
    this.note = '',
  });

  double get gross => ownFee ?? cohortFee;
  double get due => (gross - discount) < 0 ? 0 : gross - discount;
  double get remaining => due - paid;
  bool get settled => due > 0 && remaining <= 0;
  bool get hasFee => due > 0;
}

/// يحسب الملخّص لكل طالب في الدفعة الحالية: المفتاح = رقم الطالب في القاعدة.
Map<int, FeeSummary> buildFeeSummaries(
  List<Student> students,
  List<Map<String, Object?>> rows,
  double cohortFee,
) {
  final byId = <int, Map<String, Object?>>{
    for (final r in rows) r['student_id'] as int: r,
  };
  final out = <int, FeeSummary>{};
  for (final s in students) {
    final r = byId[s.id];
    out[s.id!] = FeeSummary(
      ownFee: (r?['fee'] as num?)?.toDouble(),
      cohortFee: cohortFee,
      discount: ((r?['discount'] as num?) ?? 0).toDouble(),
      paid: ((r?['paid'] as num?) ?? 0).toDouble(),
      note: (r?['note'] as String?) ?? '',
    );
  }
  return out;
}

/// تنسيق مبلغ بفواصل الآلاف: 125000 → 125,000
String fmtMoney(double v) {
  final neg = v < 0;
  final n = v.abs();
  final isInt = n == n.roundToDouble();
  final s = isInt ? n.round().toString() : n.toStringAsFixed(2);
  final parts = s.split('.');
  final b = StringBuffer();
  final ip = parts[0];
  for (var i = 0; i < ip.length; i++) {
    if (i > 0 && (ip.length - i) % 3 == 0) b.write(',');
    b.write(ip[i]);
  }
  if (parts.length > 1) b.write('.${parts[1]}');
  return '${neg ? '-' : ''}$b';
}

// ───────────────────────── تفقيط المبلغ بالعربية ─────────────────────────

const List<String> _ones = <String>[
  '', 'واحد', 'اثنان', 'ثلاثة', 'أربعة', 'خمسة', 'ستة', 'سبعة', 'ثمانية', 'تسعة',
  'عشرة', 'أحد عشر', 'اثنا عشر', 'ثلاثة عشر', 'أربعة عشر', 'خمسة عشر',
  'ستة عشر', 'سبعة عشر', 'ثمانية عشر', 'تسعة عشر',
];
const List<String> _tens = <String>[
  '', '', 'عشرون', 'ثلاثون', 'أربعون', 'خمسون', 'ستون', 'سبعون', 'ثمانون', 'تسعون',
];
const List<String> _hundreds = <String>[
  '', 'مائة', 'مائتان', 'ثلاثمائة', 'أربعمائة', 'خمسمائة', 'ستمائة', 'سبعمائة',
  'ثمانمائة', 'تسعمائة',
];

String _triplet(int n) {
  final parts = <String>[];
  final h = n ~/ 100;
  final r = n % 100;
  if (h > 0) parts.add(_hundreds[h]);
  if (r > 0) {
    if (r < 20) {
      parts.add(_ones[r]);
    } else {
      final u = r % 10;
      final t = r ~/ 10;
      parts.add(u > 0 ? '${_ones[u]} و${_tens[t]}' : _tens[t]);
    }
  }
  return parts.join(' و');
}

String _scaled(int n, String one, String two, String few, String many) {
  if (n == 1) return one;
  if (n == 2) return two;
  final w = _triplet(n);
  if (n >= 3 && n <= 10) return '$w $few';
  if (n >= 11 && n <= 99) return '$w $many';
  // مئات: الأحرى «مائة ألف» ونحوها
  final r = n % 100;
  if (r >= 3 && r <= 10) return '$w $few';
  if (r >= 11) return '$w $many';
  return '$w $one';
}

/// يحوّل عدداً صحيحاً إلى كلمات عربية (حتى المليارات).
String numberToArabicWords(int n) {
  if (n == 0) return 'صفر';
  final parts = <String>[];
  final billions = n ~/ 1000000000;
  final millions = (n ~/ 1000000) % 1000;
  final thousands = (n ~/ 1000) % 1000;
  final rest = n % 1000;
  if (billions > 0) {
    parts.add(_scaled(billions, 'مليار', 'ملياران', 'مليارات', 'ملياراً'));
  }
  if (millions > 0) {
    parts.add(_scaled(millions, 'مليون', 'مليونان', 'ملايين', 'مليوناً'));
  }
  if (thousands > 0) {
    parts.add(_scaled(thousands, 'ألف', 'ألفان', 'آلاف', 'ألفاً'));
  }
  if (rest > 0) parts.add(_triplet(rest));
  return parts.join(' و');
}

/// مثال: 125000 + «ريال يمني» → «مائة وخمسة وعشرون ألفاً ريال يمني فقط لا غير»
String amountInWords(double amount, String currency) {
  final w = numberToArabicWords(amount.round());
  return '$w ${currency.trim()} فقط لا غير'.replaceAll(RegExp(' +'), ' ');
}

/// المبلغ بالحروف دون «فقط لا غير» (لأنها مطبوعة في السند).
String amountWordsBody(double amount, String currency) =>
    '${numberToArabicWords(amount.round())} ${currency.trim()}'
        .replaceAll(RegExp(' +'), ' ');
