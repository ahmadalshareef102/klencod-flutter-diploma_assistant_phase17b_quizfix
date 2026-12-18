import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/adaptive.dart';
import '../core/app_state.dart';
import '../core/db.dart';
import '../core/exam_logic.dart';
import '../core/exam_models.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'result_page.dart';

/// ماسح رموز الطلاب: يقرأ QR، يطابق الاختبار والطالب، ويصحّح تلقائياً.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final MobileScannerController _ctrl = MobileScannerController(
    formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
    facing: CameraFacing.back,
    detectionSpeed: DetectionSpeed.normal,
  );
  final ScanAssembler _asm = ScanAssembler();
  final Map<String, DateTime> _recent = <String, DateTime>{};
  final List<String> _sessionRaws = <String>[];

  bool _busy = false;
  bool _torch = false;
  bool _isError = false;
  int _done = 0;
  String _status = 'وجّه الكاميرا نحو رمز الطالب';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _setStatus(String s, {bool error = false}) {
    if (!mounted) return;
    if (_status == s && _isError == error) return;
    setState(() {
      _status = s;
      _isError = error;
    });
  }

  // ---------------- استقبال الرموز ----------------

  void _onDetect(BarcodeCapture cap) {
    if (_busy) return;
    for (final b in cap.barcodes) {
      final raw = b.rawValue;
      if (raw == null || raw.isEmpty) continue;
      _handleRaw(raw);
      if (_busy) break;
    }
  }

  Future<void> _handleRaw(String raw) async {
    final now = DateTime.now();
    final last = _recent[raw];
    if (last != null && now.difference(last).inSeconds < 4) return;
    final feed = _asm.feed(raw);
    switch (feed.status) {
      case ScanStatus.invalid:
        _setStatus(feed.error ?? 'رمز غير صالح', error: true);
      case ScanStatus.partial:
        _sessionRaws.add(raw);
        _setStatus('تم مسح ${feed.have} من ${feed.total} رموز — امسح الباقي');
      case ScanStatus.complete:
        _sessionRaws.add(raw);
        final sub = feed.submission;
        if (sub != null) await _process(sub);
    }
  }

  Future<void> _process(ScanSubmission sub) async {
    _busy = true;
    try {
      await _ctrl.stop();
    } catch (_) {}
    try {
      await _processInner(sub);
    } catch (e) {
      if (mounted) await _info('تعذّر التصحيح', '$e');
    }
    final t = DateTime.now();
    for (final r in _sessionRaws) {
      _recent[r] = t;
    }
    _sessionRaws.clear();
    _asm.reset();
    if (!mounted) return;
    try {
      await _ctrl.start();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _busy = false;
        _isError = false;
        _status = 'جاهز لمسح الطالب التالي';
      });
    }
  }

  Future<void> _processInner(ScanSubmission sub) async {
    final db = AppDb.instance;
    final exam = await db.examByCode(sub.code);
    if (!mounted) return;
    if (exam == null || exam.id == null) {
      await _info(
        'اختبار غير معروف',
        'رمز الاختبار (${sub.code}) لا يطابق أي اختبار منشأ في هذا التطبيق. '
            'تأكد أن الطالب فتح ملف الاختبار الذي أرسلته من هذا الجهاز.',
      );
      return;
    }
    final cohortId = await db.cohortIdOfCourse(exam.courseId);
    final students =
        cohortId == null ? <Student>[] : await db.students(cohortId);
    if (!mounted) return;
    if (students.isEmpty) {
      await _info('لا يوجد طلاب', 'لا يوجد طلاب في الدفعة المرتبطة بهذا الاختبار.');
      return;
    }

    final matches = matchStudents(sub.name, students);
    Student? st;
    if (matches.length == 1) {
      st = matches.first;
    } else {
      st = await _pickStudent(
        sub.name,
        matches.isEmpty ? students : matches,
        notFound: matches.isEmpty,
      );
    }
    if (st == null || st.id == null || !mounted) return;

    final existing = await db.examResult(exam.id!, st.id!);
    if (existing != null) {
      if (!mounted) return;
      final ok = await confirmDialog(
        context,
        title: 'مسح مكرر',
        message:
            'سبق تسجيل نتيجة ${st.name} في «${exam.title}» '
            '(${fmtNum(existing.score)} من ${fmtNum(exam.total)}).\n'
            'هل تريد استبدالها بالنتيجة الجديدة؟',
        confirmText: 'استبدال',
        danger: true,
      );
      if (!ok) return;
    }

    final g = gradeSubmission(exam, sub.answers);
    await db.saveExamResult(
      ExamResult(
        examId: exam.id!,
        studentId: st.id!,
        variant: sub.variant,
        answers: sub.answers,
        earned: g.earned,
        score: g.score,
        essayPending: g.essayPending,
        seconds: sub.seconds,
        scannedAt: DateTime.now().toIso8601String(),
      ),
    );
    _done++;
    if (!mounted) return;
    AppScope.read(context).bump();
    await _showOutcome(exam, st, g);
  }

  // ---------------- النوافذ ----------------

  Future<void> _info(String title, String msg) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.info_outline_rounded,
            color: AppColors.amber, size: 36),
        title: Text(title),
        content: Text(msg),
        actions: <Widget>[
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('حسناً'),
          ),
        ],
      ),
    );
  }

  Future<Student?> _pickStudent(
    String scannedName,
    List<Student> list, {
    required bool notFound,
  }) {
    return showModalBottomSheet<Student>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.92,
        builder: (ctx, scroll) => Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    notFound ? 'الطالب غير موجود في القائمة' : 'عدة طلاب متشابهون',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text('الاسم في الرمز: «$scannedName»\nاختر الطالب الصحيح:'),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: scroll,
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final s = list[i];
                  return ListTile(
                    leading: CircleAvatar(
                      backgroundColor:
                          AppColors.primary.withValues(alpha: 0.12),
                      child: Text('${s.number}',
                          style: const TextStyle(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w700)),
                    ),
                    title: Text(s.name),
                    onTap: () => Navigator.pop(ctx, s),
                  );
                },
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('تخطّي هذا الرمز'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showOutcome(Exam exam, Student st, GradeOutcome g) async {
    final open = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.check_circle_rounded,
                  color: AppColors.green, size: 44),
              const SizedBox(height: 6),
              Text(st.name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                '${fmtNum(g.score)} / ${fmtNum(exam.total)}',
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: <Widget>[
                  Pill('صحيحة ${g.correct}', color: AppColors.green),
                  Pill('خاطئة ${g.wrong}', color: AppColors.red),
                  if (g.blank > 0) Pill('بلا إجابة ${g.blank}', color: Colors.grey),
                  if (g.pending > 0)
                    Pill('مقالي بانتظار التصحيح ${g.pending}',
                        color: AppColors.amber),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('التفاصيل'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('الطالب التالي'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (open == true && mounted) {
      await Navigator.push<bool>(
        context,
        AppRoute<bool>(
          builder: (_) => ExamResultPage(exam: exam, student: st),
        ),
      );
    }
  }

  // ---------------- أدوات الشريط السفلي ----------------

  Future<void> _fromGallery() async {
    if (_busy) return;
    try {
      final res = await FilePicker.platform
          .pickFiles(type: FileType.image, allowMultiple: true);
      final files = res?.files ?? <PlatformFile>[];
      if (files.isEmpty) return;
      var found = 0;
      for (final f in files) {
        final path = f.path;
        if (path == null) continue;
        final cap = await _ctrl.analyzeImage(path);
        if (cap == null) continue;
        for (final b in cap.barcodes) {
          final raw = b.rawValue;
          if (raw == null || raw.isEmpty) continue;
          found++;
          _recent.remove(raw);
          await _handleRaw(raw);
          if (_busy) break;
        }
      }
      if (found == 0) {
        _setStatus('لم يُعثر على رمز QR في الصور المختارة', error: true);
      }
    } catch (_) {
      _setStatus('تعذّر قراءة الصورة', error: true);
    }
  }

  Future<void> _pasteText() async {
    if (_busy) return;
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('لصق بيانات الإجابة'),
        content: TextField(
          controller: c,
          maxLines: 6,
          autofocus: true,
          decoration: fieldDecoration(
            'الصق النص الذي أرسله الطالب',
            hint: 'DX1.…',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text),
            child: const Text('تصحيح'),
          ),
        ],
      ),
    );
    c.dispose();
    if (text == null || text.trim().isEmpty) return;
    _asm.reset();
    final feed = _asm.feedText(text);
    switch (feed.status) {
      case ScanStatus.invalid:
        _setStatus(feed.error ?? 'النص غير صالح', error: true);
        if (mounted) await _info('نص غير صالح', feed.error ?? 'تعذّرت قراءة النص');
      case ScanStatus.partial:
        _setStatus('النص ناقص: ${feed.have} من ${feed.total} أجزاء', error: true);
        if (mounted) {
          await _info('بيانات ناقصة',
              'وصل ${feed.have} من ${feed.total} أجزاء. الصق كل أسطر الرسالة.');
        }
      case ScanStatus.complete:
        final sub = feed.submission;
        if (sub != null) await _process(sub);
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _ctrl.toggleTorch();
      if (mounted) setState(() => _torch = !_torch);
    } catch (_) {
      _setStatus('الفلاش غير متاح في هذا الجهاز', error: true);
    }
  }

  Widget _tool(IconData icon, String label, VoidCallback onTap,
      {bool active = false}) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, color: active ? AppColors.amber : Colors.white),
              const SizedBox(height: 2),
              Text(label,
                  style: const TextStyle(color: Colors.white, fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          MobileScanner(controller: _ctrl, onDetect: _onDetect),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 250,
                height: 250,
                decoration: BoxDecoration(
                  border: Border.all(
                      color: _isError ? AppColors.red : Colors.white, width: 3),
                  borderRadius: BorderRadius.circular(28),
                ),
              ),
            ),
          ),
          Positioned(
            top: top + 6,
            left: 8,
            right: 8,
            child: Row(
              children: <Widget>[
                IconButton(
                  icon: const Icon(Icons.arrow_forward_rounded,
                      color: Colors.white),
                  onPressed: () => Navigator.pop(context),
                ),
                const Expanded(
                  child: Text(
                    'مسح وتصحيح الاختبارات',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700),
                  ),
                ),
                if (_done > 0) Pill('صُحّح $_done', color: AppColors.green),
              ],
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 96 + MediaQuery.of(context).padding.bottom,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: (_isError ? AppColors.red : Colors.black)
                    .withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                _status,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, height: 1.4),
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12 + MediaQuery.of(context).padding.bottom,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Row(
                children: <Widget>[
                  _tool(
                    _torch ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                    'الفلاش',
                    _toggleTorch,
                    active: _torch,
                  ),
                  _tool(Icons.cameraswitch_rounded, 'قلب الكاميرا', () async {
                    try {
                      await _ctrl.switchCamera();
                    } catch (_) {}
                  }),
                  _tool(Icons.photo_library_rounded, 'من الصور', _fromGallery),
                  _tool(Icons.content_paste_rounded, 'لصق نص', _pasteText),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
