import 'dart:io';

/// هل يعمل التطبيق على حاسوب (ويندوز/لينكس/ماك)؟
bool get isDesktop =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;
