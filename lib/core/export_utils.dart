import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

import 'platform.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

/// يفتح معاينة الطباعة (ومنها الطباعة أو الحفظ كملف PDF).
Future<void> printPdfBytes(Uint8List bytes, String name) async {
  await Printing.layoutPdf(
    name: name,
    onLayout: (_) async => bytes,
  );
}

/// يحفظ الملف مؤقتاً ثم يفتح نافذة المشاركة (واتساب، حفظ، إلخ).
Future<void> shareBytes(
  Uint8List bytes,
  String fileName,
  String mime, {
  String? text,
}) async {
  if (isDesktop) {
    await _saveOnDesktop(fileName, bytes);
    return;
  }
  final dir = await getTemporaryDirectory();
  final f = File(p.join(dir.path, fileName));
  await f.writeAsBytes(bytes, flush: true);
  await Share.shareXFiles(
    <XFile>[XFile(f.path, mimeType: mime)],
    text: text,
  );
}

/// يشارك ملفاً موجوداً: على الجوال نافذة المشاركة، وعلى الحاسوب حفظ في مكان تختاره.
Future<void> shareFilePath(String path, {String? text}) async {
  if (isDesktop) {
    await _saveOnDesktop(p.basename(path), await File(path).readAsBytes());
    return;
  }
  await Share.shareXFiles(<XFile>[XFile(path)], text: text);
}

Future<void> _saveOnDesktop(String fileName, Uint8List bytes) async {
  final target = await FilePicker.platform.saveFile(
    dialogTitle: 'حفظ الملف',
    fileName: fileName,
  );
  if (target == null) return;
  await File(target).writeAsBytes(bytes, flush: true);
}
