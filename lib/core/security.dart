import 'dart:convert';
import 'dart:math';

/// المرحلة 12: حماية البيانات — قفل برقم سري، نسخ احتياطي دوري،
/// والتحقق من ملف الاستعادة قبل لمس البيانات.
///
/// لا توجد حزمة بصمة (local_auth) في pubspec أصلاً، فالقفل برقم سري فقط،
/// ولا يُحفظ الرقم نفسه بل تجزئته بملح عشوائي وتكرار (SHA-256 منفذة هنا
/// حتى لا نضيف حزمة تشفير جديدة).

// ---------------- SHA-256 (تنفيذ نقي) ----------------

const List<int> _k = <int>[
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

int _rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xffffffff;

/// تجزئة SHA-256 لبيانات، ترجع نصاً ست عشرياً صغير الحروف.
String sha256Hex(List<int> input) {
  final h = <int>[
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ];
  final bitLen = input.length * 8;
  final msg = List<int>.of(input)..add(0x80);
  while (msg.length % 64 != 56) {
    msg.add(0);
  }
  for (var i = 7; i >= 0; i--) {
    msg.add((bitLen >> (8 * i)) & 0xff);
  }
  final w = List<int>.filled(64, 0);
  for (var chunk = 0; chunk < msg.length; chunk += 64) {
    for (var i = 0; i < 16; i++) {
      final j = chunk + i * 4;
      w[i] = (msg[j] << 24) | (msg[j + 1] << 16) | (msg[j + 2] << 8) | msg[j + 3];
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }
    var a = h[0], b = h[1], c = h[2], d = h[3];
    var e = h[4], f = h[5], g = h[6], hh = h[7];
    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final t1 = (hh + s1 + ch + _k[i] + w[i]) & 0xffffffff;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final t2 = (s0 + maj) & 0xffffffff;
      hh = g;
      g = f;
      f = e;
      e = (d + t1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & 0xffffffff;
    }
    h[0] = (h[0] + a) & 0xffffffff;
    h[1] = (h[1] + b) & 0xffffffff;
    h[2] = (h[2] + c) & 0xffffffff;
    h[3] = (h[3] + d) & 0xffffffff;
    h[4] = (h[4] + e) & 0xffffffff;
    h[5] = (h[5] + f) & 0xffffffff;
    h[6] = (h[6] + g) & 0xffffffff;
    h[7] = (h[7] + hh) & 0xffffffff;
  }
  return h.map((x) => x.toRadixString(16).padLeft(8, '0')).join();
}

// ---------------- الرقم السري ----------------

/// الرقم السري المقبول: 4 إلى 6 أرقام.
bool isValidPin(String pin) => RegExp(r'^[0-9]{4,6}$').hasMatch(pin);

const int _pinRounds = 20000;

String _pinDigest(String pin, String saltHex) {
  var digest = sha256Hex(utf8.encode('$saltHex:$pin'));
  for (var i = 1; i < _pinRounds; i++) {
    digest = sha256Hex(utf8.encode('$digest:$saltHex'));
  }
  return digest;
}

/// يبني قيمة الحفظ: v1$<ملح>$<تجزئة>. الملح عشوائي في كل مرة.
String hashPin(String pin, {String? saltHex}) {
  final salt = saltHex ??
      List<int>.generate(16, (_) => Random.secure().nextInt(256))
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
  return 'v1\$$salt\$${_pinDigest(pin, salt)}';
}

/// يتحقق من الرقم مقابل القيمة المحفوظة (مقارنة كاملة الطول).
bool verifyPin(String pin, String? stored) {
  if (stored == null || stored.isEmpty) return false;
  final parts = stored.split('\$');
  if (parts.length != 3 || parts[0] != 'v1') return false;
  final expected = parts[2];
  final actual = _pinDigest(pin, parts[1]);
  if (expected.length != actual.length) return false;
  var diff = 0;
  for (var i = 0; i < expected.length; i++) {
    diff |= expected.codeUnitAt(i) ^ actual.codeUnitAt(i);
  }
  return diff == 0;
}

// ---------------- النسخ الاحتياطي الدوري ----------------

/// هل النسخ التلقائي مفعّل؟ (مفعّل افتراضياً)
bool autoBackupEnabled(Map<String, String> settings) =>
    settings['backup_auto_enabled'] != '0';

/// كل كم يوم؟ (افتراضياً 7، وبين 1 و90)
int backupIntervalDays(Map<String, String> settings) {
  final v = int.tryParse(settings['backup_interval_days'] ?? '');
  if (v == null || v < 1) return 7;
  return v > 90 ? 90 : v;
}

DateTime? lastBackupAt(Map<String, String> settings) =>
    DateTime.tryParse(settings['last_backup_at'] ?? '');

/// هل حان موعد نسخة جديدة؟ لا نسخة سابقة = حان.
bool backupDue(Map<String, String> settings, DateTime now) {
  final last = lastBackupAt(settings);
  if (last == null) return true;
  return now.difference(last).inDays >= backupIntervalDays(settings);
}

/// هل يظهر تذكير النسخ؟ متأخر ولم يُؤجَّل التذكير بعد.
bool backupReminderDue(Map<String, String> settings, DateTime now) {
  if (!backupDue(settings, now)) return false;
  final snooze = DateTime.tryParse(settings['backup_reminder_snooze'] ?? '');
  return snooze == null || !now.isBefore(snooze);
}

// ---------------- التحقق من ملف الاستعادة ----------------

class BackupInfo {
  final String exportedAt;
  final Map<String, int> counts;
  const BackupInfo(this.exportedAt, this.counts);
  int get total => counts.values.fold<int>(0, (a, b) => a + b);
}

/// يفحص نص النسخة الاحتياطية قبل أي استبدال للبيانات، ويرمي
/// [FormatException] برسالة عربية إن كان الملف تالفاً أو لغير هذا التطبيق.
/// [knownTables] جداول التطبيق الحالية؛ الجداول الغائبة (نسخة أقدم) مقبولة
/// وتُعد صفراً، والجداول المجهولة تُتجاهل.
BackupInfo inspectBackup(String text, List<String> knownTables) {
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    throw const FormatException('ملف النسخة الاحتياطية غير صالح (ليس JSON)');
  }
  if (decoded is! Map) {
    throw const FormatException('ملف النسخة الاحتياطية غير صالح');
  }
  if (decoded['app'] != 'diploma_assistant') {
    throw const FormatException('هذا الملف ليس نسخة احتياطية من هذا التطبيق');
  }
  final tables = decoded['tables'];
  if (tables is! Map) {
    throw const FormatException('ملف النسخة الاحتياطية تالف (لا جداول فيه)');
  }
  final counts = <String, int>{};
  for (final name in knownTables) {
    final rows = tables[name];
    if (rows == null) {
      counts[name] = 0;
      continue;
    }
    if (rows is! List) {
      throw FormatException('ملف النسخة الاحتياطية تالف (جدول $name)');
    }
    for (final r in rows) {
      if (r is! Map) {
        throw FormatException('ملف النسخة الاحتياطية تالف (سجل في $name)');
      }
    }
    counts[name] = rows.length;
  }
  if ((counts['cohorts'] ?? 0) == 0 && (counts['students'] ?? 0) == 0) {
    throw const FormatException('النسخة الاحتياطية فارغة (لا دفعات ولا طلاب)');
  }
  return BackupInfo('${decoded['exported_at'] ?? ''}', counts);
}
