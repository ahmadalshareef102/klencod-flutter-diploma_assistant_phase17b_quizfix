import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/security.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';

/// المرحلة 12: شاشة قفل الرقم السري (لا بصمة: لا حزمة local_auth أصلاً)،
/// نوافذ تعيين/تغيير/إزالة الرقم، الخروج من وضع عرض الطالب، وسجل التعديلات.

class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final TextEditingController _ctrl = TextEditingController();
  int _fails = 0;
  int _waitSeconds = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_waitSeconds > 0) return;
    final app = AppScope.read(context);
    if (app.unlockWithPin(toWesternDigits(_ctrl.text.trim()))) return;
    _ctrl.clear();
    setState(() => _fails++);
    if (_fails >= 5) {
      // إبطاء التخمين: انتظار 30 ثانية بعد 5 محاولات خاطئة.
      setState(() => _waitSeconds = 30);
      _timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        setState(() => _waitSeconds--);
        if (_waitSeconds <= 0) {
          t.cancel();
          _fails = 0;
        }
      });
    }
    showSnack(context, 'الرقم السري غير صحيح');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.gradient),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.lock_rounded, color: Colors.white, size: 64),
                const SizedBox(height: 14),
                const Text('مساعد مدرس الدورات والدبلومات',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                const Text('أدخل الرقم السري لفتح التطبيق',
                    style: TextStyle(color: Colors.white70)),
                const SizedBox(height: 22),
                SizedBox(
                  width: 280,
                  child: TextField(
                    controller: _ctrl,
                    autofocus: true,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    maxLength: 6,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    style: const TextStyle(
                        fontSize: 24, letterSpacing: 8, color: Colors.black87),
                    decoration: InputDecoration(
                      counterText: '',
                      filled: true,
                      fillColor: Colors.white,
                      hintText: '••••',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: 280,
                  child: FilledButton.icon(
                    onPressed: _waitSeconds > 0 ? null : _submit,
                    icon: const Icon(Icons.lock_open_rounded),
                    label: Text(_waitSeconds > 0
                        ? 'انتظر $_waitSeconds ثانية'
                        : 'فتح'),
                  ),
                ),
                if (_fails > 0 && _waitSeconds == 0) ...<Widget>[
                  const SizedBox(height: 10),
                  Text('محاولات خاطئة: $_fails من 5',
                      style: const TextStyle(color: Colors.white70)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// نافذة إدخال رقم سري واحد؛ ترجع null عند الإلغاء.
Future<String?> askPin(BuildContext context,
    {required String title, String? helper}) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        obscureText: true,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        maxLength: 6,
        inputFormatters: <TextInputFormatter>[
          FilteringTextInputFormatter.digitsOnly,
        ],
        style: const TextStyle(fontSize: 22, letterSpacing: 6),
        decoration: InputDecoration(
          counterText: '',
          labelText: 'الرقم السري (4–6 أرقام)',
          helperText: helper,
        ),
        onSubmitted: (v) => Navigator.pop(ctx, toWesternDigits(v.trim())),
      ),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () =>
              Navigator.pop(ctx, toWesternDigits(ctrl.text.trim())),
          child: const Text('تأكيد'),
        ),
      ],
    ),
  );
}

/// تعيين رقم سري جديد أو تغييره (يطلب الحالي إن وجد، وتأكيد الجديد).
Future<void> setupOrChangePin(BuildContext context) async {
  final app = AppScope.read(context);
  if (app.pinEnabled) {
    final current = await askPin(context, title: 'الرقم السري الحالي');
    if (current == null || !context.mounted) return;
    if (!verifyPin(current, app.settings['security_pin_hash'])) {
      showSnack(context, 'الرقم السري الحالي غير صحيح');
      return;
    }
  }
  if (!context.mounted) return;
  final pin = await askPin(context,
      title: app.pinEnabled ? 'الرقم السري الجديد' : 'تعيين رقم سري',
      helper: 'سيُطلب عند فتح التطبيق وعند الخروج من وضع عرض الطالب');
  if (pin == null || !context.mounted) return;
  if (!isValidPin(pin)) {
    showSnack(context, 'الرقم السري يجب أن يكون 4 إلى 6 أرقام');
    return;
  }
  final again = await askPin(context, title: 'أعد إدخال الرقم السري');
  if (again == null || !context.mounted) return;
  if (again != pin) {
    showSnack(context, 'الرقمان غير متطابقين، لم يُحفظ شيء');
    return;
  }
  await app.setPin(pin);
  if (context.mounted) {
    showSnack(context,
        'تم حفظ الرقم السري. احفظه جيداً: لا توجد طريقة استرجاع بدونه.');
  }
}

Future<void> removePinFlow(BuildContext context) async {
  final app = AppScope.read(context);
  final current = await askPin(context, title: 'الرقم السري الحالي');
  if (current == null || !context.mounted) return;
  if (!verifyPin(current, app.settings['security_pin_hash'])) {
    showSnack(context, 'الرقم السري غير صحيح');
    return;
  }
  final ok = await confirmDialog(context,
      title: 'إزالة الرقم السري',
      message: 'سيفتح التطبيق دون رقم سري، وسيتعطل وضع عرض الطالب. متابعة؟',
      confirmText: 'إزالة',
      danger: true);
  if (!ok) return;
  await app.removePin();
  if (context.mounted) showSnack(context, 'أُزيل الرقم السري');
}

/// الخروج من وضع عرض الطالب بالرقم السري.
Future<void> exitStudentModeFlow(BuildContext context) async {
  final app = AppScope.read(context);
  final pin = await askPin(context, title: 'الرقم السري للخروج من وضع الطالب');
  if (pin == null || !context.mounted) return;
  if (!app.exitStudentMode(pin)) {
    showSnack(context, 'الرقم السري غير صحيح');
  }
}

/// سجل تعديلات الدرجات والرسوم والدفعات: قبل/بعد والتاريخ.
class AuditLogScreen extends StatelessWidget {
  const AuditLogScreen({super.key});

  (IconData, Color) _style(String entity) => switch (entity) {
        'grade' => (Icons.grade_rounded, AppColors.violet),
        'payment' => (Icons.payments_rounded, AppColors.green),
        _ => (Icons.account_balance_wallet_rounded, AppColors.amber),
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('سجل التعديلات')),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: AppDb.instance.auditLog(),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snap.data ?? const <Map<String, Object?>>[];
          if (rows.isEmpty) {
            return const EmptyState(
              icon: Icons.history_rounded,
              title: 'لا تعديلات مسجلة بعد',
              message:
                  'من الآن ستُسجل هنا تعديلات الدرجات والرسوم والدفعات بقيمها قبل التعديل وبعده.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            itemCount: rows.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final r = rows[i];
              final (icon, color) = _style('${r['entity']}');
              final when = DateTime.tryParse('${r['created_at']}');
              final whenText = when == null
                  ? '${r['created_at']}'
                  : '${fmtDate(when.toIso8601String())} '
                      '${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}';
              final contextText = '${r['context']}';
              return AppCard(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: color),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('${r['action']} — ${r['student_name']}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          if (contextText.isNotEmpty)
                            Text(contextText,
                                style: const TextStyle(fontSize: 12)),
                          const SizedBox(height: 4),
                          Text('قبل: ${r['old_value']}',
                              style: const TextStyle(fontSize: 13)),
                          Text('بعد: ${r['new_value']}',
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text(whenText,
                              style: TextStyle(
                                  fontSize: 11,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant)),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
