String _p2(int n) => n.toString().padLeft(2, '0');

/// يحوّل الأرقام العربية الهندية (٠١٢...) إلى أرقام غربية (012...).
String toWesternDigits(String s) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  final b = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    final i = ar.indexOf(c);
    b.write(i >= 0 ? '$i' : c);
  }
  return b.toString();
}

/// تنسيق تاريخ مخزّن بصيغة ISO للعرض: 2026/12/11
String fmtDate(String? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso);
  if (d == null) return 'غير محدد';
  return '${d.year}/${_p2(d.month)}/${_p2(d.day)}';
}

/// تاريخ للتخزين: 2026-12-11
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${_p2(d.month)}-${_p2(d.day)}';

/// ختم زمني لاسم ملف: 20261211_0930
String fileStamp([DateTime? now]) {
  final d = now ?? DateTime.now();
  return '${d.year}${_p2(d.month)}${_p2(d.day)}_${_p2(d.hour)}${_p2(d.minute)}';
}
