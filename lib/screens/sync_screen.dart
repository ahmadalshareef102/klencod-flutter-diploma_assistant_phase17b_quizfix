import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/app_state.dart';
import '../core/platform.dart';
import '../core/widgets.dart';

/// مزامنة الجوال والكمبيوتر عبر الشبكة المحلية (واي فاي واحد، بدون إنترنت).
/// الكمبيوتر يعرض باركود، والجوال يمسحه ثم يختار الاستلام أو الإرسال.
class SyncScreen extends StatelessWidget {
  const SyncScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('المزامنة بين الجوال والكمبيوتر')),
      body: isDesktop ? const _HostView() : const _ScanView(),
    );
  }
}

/// نسخة أمان قبل أي استبدال للبيانات.
Future<void> _safetyBackup(AppState app) async {
  try {
    final dir = await getApplicationSupportDirectory();
    await File(p.join(dir.path, 'before_sync_backup.json'))
        .writeAsString(await app.exportBackup());
  } catch (_) {}
}

// ---------------- جهة الكمبيوتر: يعرض الباركود ويخدم الجوال ----------------

class _HostView extends StatefulWidget {
  const _HostView();

  @override
  State<_HostView> createState() => _HostViewState();
}

class _HostViewState extends State<_HostView> {
  HttpServer? _server;
  String _token = '';
  List<String> _ips = <String>[];
  String? _ip;
  String _log = 'بانتظار مسح الباركود من الجوال…';
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _server?.close(force: true);
    super.dispose();
  }

  Future<void> _start() async {
    try {
      final rnd = Random.secure();
      _token = List<String>.generate(
          8, (_) => rnd.nextInt(16).toRadixString(16)).join();
      final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4);
      final ips = <String>[
        for (final i in ifs)
          for (final a in i.addresses)
            if (!a.isLoopback && !a.address.startsWith('169.254.')) a.address
      ];
      ips.sort((a, b) =>
          (b.startsWith('192.168.') ? 1 : 0) -
          (a.startsWith('192.168.') ? 1 : 0));
      final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      final app = AppScope.read(context);
      server.listen((r) => _handle(app, r));
      if (!mounted) {
        server.close(force: true);
        return;
      }
      setState(() {
        _server = server;
        _ips = ips;
        _ip = ips.isEmpty ? null : ips.first;
        if (ips.isEmpty) {
          _error = 'لا توجد شبكة متصلة. اربط الكمبيوتر بنفس شبكة الواي فاي.';
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذّر تشغيل المزامنة: $e');
    }
  }

  void _note(String s) {
    if (mounted) setState(() => _log = s);
  }

  Future<void> _handle(AppState app, HttpRequest req) async {
    final res = req.response;
    try {
      if (req.uri.queryParameters['t'] != _token) {
        res.statusCode = 403;
        await res.close();
        return;
      }
      if (req.method == 'GET' && req.uri.path == '/export') {
        final text = await app.exportBackup();
        res.headers.contentType =
            ContentType('application', 'json', charset: 'utf-8');
        res.add(utf8.encode(text));
        await res.close();
        _note('تم إرسال بيانات الكمبيوتر إلى الجوال ✔  (${_now()})');
      } else if (req.method == 'POST' && req.uri.path == '/import') {
        final text = await utf8.decoder.bind(req).join();
        await _safetyBackup(app);
        await app.importBackup(text);
        res.write('ok');
        await res.close();
        _note('تم استلام بيانات الجوال واستبدال بيانات الكمبيوتر ✔  (${_now()})');
      } else {
        res.statusCode = 404;
        await res.close();
      }
    } catch (e) {
      try {
        res.statusCode = 500;
        res.write('$e');
        await res.close();
      } catch (_) {}
      _note('فشلت العملية: $e');
    }
  }

  String _now() {
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final port = _server?.port;
    final ready = _ip != null && port != null && _error == null;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'افتح التطبيق على الجوال ← الإعدادات ← المزامنة، ثم امسح هذا الباركود.\n'
                'يجب أن يكون الجوال والكمبيوتر على نفس شبكة الواي فاي (لا يلزم إنترنت).',
                textAlign: TextAlign.center,
                style: TextStyle(height: 1.7, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              if (ready)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16)),
                  child: QrImageView(
                    data: 'smartsync|$_ip|$port|$_token',
                    size: 260,
                    backgroundColor: Colors.white,
                  ),
                )
              else if (_error != null)
                Text(_error!, style: TextStyle(color: cs.error))
              else
                const CircularProgressIndicator(),
              if (_ips.length > 1) ...<Widget>[
                const SizedBox(height: 14),
                DropdownButton<String>(
                  value: _ip,
                  items: <DropdownMenuItem<String>>[
                    for (final i in _ips)
                      DropdownMenuItem<String>(value: i, child: Text(i)),
                  ],
                  onChanged: (v) => setState(() => _ip = v),
                ),
                Text('إذا لم يتصل الجوال جرّب عنواناً آخر من القائمة',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ],
              const SizedBox(height: 20),
              AppCard(
                child: Text(_log,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 12),
              Text(
                'عند أول تشغيل قد يسألك ويندوز عن السماح بالشبكة — اضغط «السماح».',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------- جهة الجوال: يمسح الباركود ويختار الاتجاه ----------------

class _ScanView extends StatefulWidget {
  const _ScanView();

  @override
  State<_ScanView> createState() => _ScanViewState();
}

class _ScanViewState extends State<_ScanView> {
  final MobileScannerController _ctrl = MobileScannerController(
    formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
    facing: CameraFacing.back,
  );
  bool _busy = false;
  String _msg = 'وجّه الكاميرا نحو الباركود الظاهر على الكمبيوتر';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture cap) {
    if (_busy) return;
    for (final b in cap.barcodes) {
      final raw = b.rawValue ?? '';
      final parts = raw.split('|');
      if (parts.length == 4 && parts[0] == 'smartsync') {
        _busy = true;
        _choose(parts[1], int.tryParse(parts[2]) ?? 0, parts[3]);
        return;
      }
      if (raw.isNotEmpty) setState(() => _msg = 'هذا ليس باركود مزامنة');
    }
  }

  Future<void> _choose(String host, int port, String token) async {
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تم التعرّف على الكمبيوتر'),
        content: const Text('ماذا تريد أن تفعل؟'),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'pull'),
              child: const Text('استلام من الكمبيوتر')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'push'),
              child: const Text('إرسال إلى الكمبيوتر')),
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        ],
      ),
    );
    if (action == null || !mounted) {
      _busy = false;
      return;
    }
    final pull = action == 'pull';
    final ok = await confirmDialog(
      context,
      title: pull ? 'استلام من الكمبيوتر' : 'إرسال إلى الكمبيوتر',
      message: pull
          ? 'ستُستبدل كل بيانات الجوال ببيانات الكمبيوتر. هل تريد المتابعة؟'
          : 'ستُستبدل كل بيانات الكمبيوتر ببيانات الجوال. هل تريد المتابعة؟',
      confirmText: 'متابعة',
      danger: true,
    );
    if (!ok || !mounted) {
      _busy = false;
      return;
    }
    final app = AppScope.read(context);
    setState(() => _msg = 'جارٍ النقل… لا تغلق الشاشة');
    try {
      if (pull) {
        final text = await _get(host, port, token);
        await _safetyBackup(app);
        await app.importBackup(text);
        _done('تم استلام بيانات الكمبيوتر ✔');
      } else {
        await _post(host, port, token, await app.exportBackup());
        _done('تم إرسال بيانات الجوال إلى الكمبيوتر ✔');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _msg = 'تعذّرت المزامنة');
        showSnack(context,
            'تعذّرت المزامنة. تأكد أن الجوال والكمبيوتر على نفس الواي فاي ($e)');
      }
      _busy = false;
    }
  }

  void _done(String m) {
    if (!mounted) return;
    setState(() => _msg = m);
    showSnack(context, m);
    _busy = false;
  }

  Future<String> _get(String host, int port, String t) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await c.getUrl(Uri.parse('http://$host:$port/export?t=$t'));
      final r = await req.close();
      if (r.statusCode != 200) {
        throw HttpException('رفض الكمبيوتر الطلب (${r.statusCode})');
      }
      return await utf8.decoder.bind(r).join();
    } finally {
      c.close(force: true);
    }
  }

  Future<void> _post(String host, int port, String t, String text) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await c.postUrl(Uri.parse('http://$host:$port/import?t=$t'));
      req.headers.contentType =
          ContentType('application', 'json', charset: 'utf-8');
      req.add(utf8.encode(text));
      final r = await req.close();
      await r.drain<void>();
      if (r.statusCode != 200) {
        throw HttpException('رفض الكمبيوتر الطلب (${r.statusCode})');
      }
    } finally {
      c.close(force: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        MobileScanner(controller: _ctrl, onDetect: _onDetect),
        Positioned(
          left: 16,
          right: 16,
          bottom: 32,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(14)),
            child: Text(_msg,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, height: 1.6)),
          ),
        ),
      ],
    );
  }
}
