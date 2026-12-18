import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/models.dart';
import '../core/student_card.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';

/// المرحلة 13: مسح بطاقات الطلاب QR لتسجيل الحضور.
/// يستخدم ماسح الكاميرا الموجود أصلاً (mobile_scanner)،
/// ويسجل «حاضر» فوراً ثم يبقى جاهزاً للطالب التالي.
class AttendanceScanScreen extends StatefulWidget {
  final Course course;
  final DateTime date;

  const AttendanceScanScreen({
    super.key,
    required this.course,
    required this.date,
  });

  @override
  State<AttendanceScanScreen> createState() => _AttendanceScanScreenState();
}

class _AttendanceScanScreenState extends State<AttendanceScanScreen> {
  final MobileScannerController _ctrl = MobileScannerController(
    formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
    facing: CameraFacing.back,
    detectionSpeed: DetectionSpeed.normal,
  );

  /// آخر مسح لكل طالب، لمنع تكرار الكاميرا للرمز نفسه.
  final Map<int, DateTime> _recent = <int, DateTime>{};
  final Set<int> _doneIds = <int>{};
  bool _busy = false;
  bool _torch = false;
  bool _isError = false;
  String _status = 'وجّه الكاميرا نحو بطاقة الطالب';
  String? _lastName;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _setStatus(String s, {bool error = false, String? name}) {
    if (!mounted) return;
    setState(() {
      _status = s;
      _isError = error;
      if (name != null) _lastName = name;
    });
  }

  void _onDetect(BarcodeCapture cap) {
    if (_busy) return;
    for (final b in cap.barcodes) {
      final raw = b.rawValue;
      if (raw == null || raw.isEmpty) continue;
      _handle(raw);
      if (_busy) break;
    }
  }

  Future<void> _handle(String raw) async {
    final ref = parseStudentCardPayload(raw);
    if (ref == null) {
      _setStatus('هذا ليس رمز بطاقة طالب صالحاً', error: true);
      return;
    }
    final now = DateTime.now();
    final last = _recent[ref.studentId];
    if (last != null && now.difference(last).inSeconds < 4) return;
    _recent[ref.studentId] = now;

    final app = AppScope.read(context);
    if (ref.cohortId != app.cohortId) {
      _setStatus('هذه البطاقة من دفعة أخرى، لا من ${app.currentCohort?.name ?? 'الدفعة الحالية'}',
          error: true);
      return;
    }
    Student? student;
    for (final s in app.students) {
      if (s.id == ref.studentId) student = s;
    }
    if (student == null || student.id == null) {
      _setStatus('الطالب غير موجود في هذه الدفعة (ربما حُذف)', error: true);
      return;
    }
    if (_doneIds.contains(student.id)) {
      _setStatus('${student.name} مسجل حاضراً أصلاً في هذه الجلسة',
          name: student.name);
      return;
    }

    _busy = true;
    try {
      // لا نطمس حالة مسجلة يدوياً (متأخر/بعذر) بمسح لاحق.
      final existing = await AppDb.instance
          .attendanceOn(widget.course.id, isoDate(widget.date));
      final current = existing[student.id];
      if (current != null && current != AttStatus.present.name) {
        _doneIds.add(student.id!);
        _setStatus(
          '${student.name} مسجل «${attStatusFromKey(current)?.label ?? current}» من قبل، لم يُغيَّر',
          name: student.name,
        );
        return;
      }
      await AppDb.instance.setAttendance(
        widget.course.id,
        student.id!,
        isoDate(widget.date),
        AttStatus.present.name,
      );
      _doneIds.add(student.id!);
      app.bump();
      _setStatus('تم تسجيل ${student.name} حاضراً ✓ — التالي',
          name: student.name);
    } catch (e) {
      _setStatus('تعذّر الحفظ: $e', error: true);
    } finally {
      _busy = false;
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
                      color: _isError ? AppColors.red : AppColors.green,
                      width: 3),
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
                  onPressed: () => Navigator.pop(context, _doneIds.length),
                ),
                Expanded(
                  child: Text(
                    'مسح بطاقات الحضور · ${widget.course.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700),
                  ),
                ),
                if (_doneIds.isNotEmpty)
                  Pill('حضر ${_doneIds.length}', color: AppColors.green),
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
                    .withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (_lastName != null)
                    Text(
                      _lastName!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800),
                    ),
                  Text(
                    _status,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, height: 1.4),
                  ),
                  Text(
                    fmtDate(isoDate(widget.date)),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ],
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
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: _toggleTorch,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              _torch
                                  ? Icons.flash_on_rounded
                                  : Icons.flash_off_rounded,
                              color: _torch ? AppColors.amber : Colors.white,
                            ),
                            const SizedBox(height: 2),
                            const Text('الفلاش',
                                style: TextStyle(
                                    color: Colors.white, fontSize: 11)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () async {
                        try {
                          await _ctrl.switchCamera();
                        } catch (_) {}
                      },
                      child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(Icons.cameraswitch_rounded,
                                color: Colors.white),
                            SizedBox(height: 2),
                            Text('قلب الكاميرا',
                                style: TextStyle(
                                    color: Colors.white, fontSize: 11)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
