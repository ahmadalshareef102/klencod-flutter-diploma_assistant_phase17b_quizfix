import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/adaptive.dart';
import '../core/app_state.dart';
import '../core/dashboard.dart';
import '../core/db.dart';
import '../core/fees.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';
import 'courses_screen.dart';
import 'fees_screen.dart';
import 'settings_screen.dart';

/// لوحة المتابعة في الرئيسية: مهام اليوم + الرسوم البيانية.
/// المرحلة 16: التنبيهات انتقلت من جسم الرئيسية (كانت تُنزل
/// الاختصارات السريعة للأسفل) إلى جرس بعدّاد في الترويسة يفتح
/// نافذة خاصة بها (AlertsBell)، وتذكير النسخ الاحتياطي معها.
/// تحميل بيانات اللوحة والتنبيهات من قاعدة البيانات (مشترك).
Future<DashboardData?> loadDashboardData(AppState app) async {
  final cohortId = app.cohortId;
  if (cohortId == null) return null;
  final db = AppDb.instance;
  final attendanceByCourse = <int, List<Map<String, Object?>>>{};
  for (final c in app.courses) {
    attendanceByCourse[c.id] = await db.attendanceAll(c.id);
  }
  final exams = await db.exams(cohortId);
  final feeRows = await db.feeRows(cohortId);
  final payments = await db.paymentsOfCohort(cohortId);
  final gradeRows = await db.gradeRecords(cohortId);
  return computeDashboard(
    students: app.students,
    courses: app.courses,
    attendanceByCourse: attendanceByCourse,
    exams: exams,
    feeSummaries: buildFeeSummaries(app.students, feeRows, app.cohortFee),
    payments: payments,
    gradeRows: gradeRows,
    settings: app.settings,
    currency: app.currency,
  );
}

String alertStateKey(AppState app) => 'dash_alert_state_${app.cohortId ?? 0}';

/// التنبيهات الظاهرة حالياً (بعد التأجيل والتجاهل).
List<DashAlert> visibleAlerts(AppState app, DashboardData? data) {
  if (data == null) return const <DashAlert>[];
  final state = parseAlertState(app.settings[alertStateKey(app)]);
  final now = DateTime.now();
  return data.alerts.where((a) => !alertHidden(a.id, state, now)).toList();
}

class DashboardSection extends StatefulWidget {
  final ValueChanged<int> onNavigate;
  const DashboardSection({super.key, required this.onNavigate});

  @override
  State<DashboardSection> createState() => _DashboardSectionState();
}

class _DashboardSectionState extends State<DashboardSection> {
  DashboardData? _data;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final data = await loadDashboardData(AppScope.read(context));
    if (mounted) {
      setState(() {
        _data = data;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final data = _data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SectionTitle('مهام اليوم'),
        if (_loading)
          const AppCard(
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 12),
                Text('جارٍ تجهيز لوحة المتابعة…'),
              ],
            ),
          )
        else if (data != null) ...<Widget>[
          LayoutBuilder(builder: (context, box) {
            final cards = <Widget>[
              _TaskCard(
                icon: Icons.menu_book_rounded,
                color: AppColors.cyan,
                title: 'محاضرة اليوم',
                value: data.todayLecture,
                detail: data.todayLectureDetail,
                onTap: () => widget.onNavigate(2),
              ),
              _TaskCard(
                icon: Icons.description_rounded,
                color: AppColors.violet,
                title: 'اختبار قادم',
                value: data.nextExam,
                detail: data.nextExamDetail,
                onTap: () => widget.onNavigate(4),
              ),
              _TaskCard(
                icon: Icons.account_balance_wallet_rounded,
                color: AppColors.amber,
                title: 'أقساط مستحقة',
                value: data.dueCount == 0
                    ? 'لا متبقٍّ'
                    : '${fmtMoney(data.dueTotal)} ${app.currency}',
                detail: data.dueCount == 0
                    ? 'كل الرسوم المحددة مسددة'
                    : 'على ${data.dueCount} طالباً',
                onTap: () => Navigator.push<void>(
                  context,
                  AppRoute<void>(builder: (_) => const FeesScreen()),
                ),
              ),
            ];
            if (box.maxWidth >= 640) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (var i = 0; i < cards.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: cards[i]),
                  ],
                ],
              );
            }
            return Column(
              children: <Widget>[
                for (var i = 0; i < cards.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(height: 10),
                  cards[i],
                ],
              ],
            );
          }),

          // ---------- الرسوم البيانية ----------
          const SectionTitle('لوحة المتابعة'),
          LayoutBuilder(builder: (context, box) {
            final charts = <Widget>[
              _ChartCard(
                title: 'حضور الدفعة لكل دورة',
                points: data.attendanceChart,
                maxValue: 100,
                color: AppColors.green,
                emptyText: 'لا سجلات حضور بعد',
              ),
              _ChartCard(
                title: 'توزيع التقديرات (المكتملة درجاتهم)',
                points: data.gradeChart,
                color: AppColors.violet,
                emptyText: 'لا طالب اكتملت درجاته بعد',
              ),
              _ChartCard(
                title: 'تحصيل الرسوم شهرياً (آخر 6 أشهر)',
                points: data.feesChart,
                color: AppColors.amber,
                emptyText: 'لا مدفوعات مسجلة بعد',
              ),
            ];
            if (box.maxWidth >= 900) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (var i = 0; i < charts.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: charts[i]),
                  ],
                ],
              );
            }
            return Column(
              children: <Widget>[
                for (var i = 0; i < charts.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(height: 10),
                  charts[i],
                ],
              ],
            );
          }),
        ],
      ],
    );
  }
}

/// جرس التنبيهات في ترويسة الرئيسية بعدّاد، يفتح نافذة التنبيهات.
/// لا يظهر في وضع عرض الطالب (التنبيهات فيها رسوم ودرجات).
class AlertsBell extends StatefulWidget {
  final ValueChanged<int> onNavigate;
  const AlertsBell({super.key, required this.onNavigate});

  @override
  State<AlertsBell> createState() => _AlertsBellState();
}

class _AlertsBellState extends State<AlertsBell> {
  int _count = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final app = AppScope.read(context);
    final data = await loadDashboardData(app);
    if (!mounted) return;
    setState(() {
      _count = visibleAlerts(app, data).length +
          (app.backupReminder ? 1 : 0);
    });
  }

  Future<void> _open() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AlertsSheet(onNavigate: widget.onNavigate),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        IconButton(
          tooltip: 'التنبيهات',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.notifications_rounded, color: Colors.white),
          onPressed: _open,
        ),
        if (_count > 0)
          PositionedDirectional(
            top: 2,
            end: 2,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: AppColors.red,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _count > 99 ? '99+' : '$_count',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800),
              ),
            ),
          ),
      ],
    );
  }
}

/// نافذة التنبيهات الخاصة: القائمة كاملة مع التأجيل والتجاهل
/// وإظهار المخفية وحدود التنبيهات وتذكير النسخ الاحتياطي.
class _AlertsSheet extends StatefulWidget {
  final ValueChanged<int> onNavigate;
  const _AlertsSheet({required this.onNavigate});

  @override
  State<_AlertsSheet> createState() => _AlertsSheetState();
}

class _AlertsSheetState extends State<_AlertsSheet> {
  DashboardData? _data;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final data = await loadDashboardData(AppScope.read(context));
    if (mounted) {
      setState(() {
        _data = data;
        _loading = false;
      });
    }
  }

  Future<void> _setAlertState(String id, String value) async {
    final app = AppScope.read(context);
    final state = parseAlertState(app.settings[alertStateKey(app)]);
    state[id] = value;
    await app.setSettingValue(alertStateKey(app), jsonEncode(state));
    if (mounted) setState(() {});
  }

  Future<void> _restoreHidden() async {
    final app = AppScope.read(context);
    await app.setSettingValue(alertStateKey(app), '{}');
    if (mounted) setState(() {});
  }

  Future<void> _editThresholds() async {
    final app = AppScope.read(context);
    final absenceCtrl =
        TextEditingController(text: '${dashAbsenceLimit(app.settings)}');
    final endCtrl =
        TextEditingController(text: '${dashCourseEndDays(app.settings)}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حدود التنبيهات'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: absenceCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'حد الغياب (عدد مرات)',
                helperText: 'يُنبَّه عن الطالب إذا بلغ غيابه هذا العدد',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: endCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'تنبيه انتهاء الدورة قبل (أيام)',
                helperText: 'يُنبَّه عن الدورة الجارية إذا بقي على نهايتها هذا العدد أو أقل',
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final absence = int.tryParse(toWesternDigits(absenceCtrl.text.trim()));
    final endDays = int.tryParse(toWesternDigits(endCtrl.text.trim()));
    if (absence == null || absence < 1 || endDays == null || endDays < 0) {
      showSnack(context, 'أدخل أرقاماً صحيحة: حد الغياب 1 فأكثر، وأيام الانتهاء 0 فأكثر');
      return;
    }
    await app.setSettingValue('dash_absence_limit', '$absence');
    await app.setSettingValue('dash_course_end_days', '$endDays');
    if (mounted) {
      setState(() => _loading = true);
      await _load();
    }
  }

  void _openAlert(DashAlert a) {
    final navigator = Navigator.of(context);
    navigator.pop();
    switch (a.kind) {
      case DashAlertKind.absence:
        widget.onNavigate(2); // الحضور
      case DashAlertKind.gradesMissing:
        widget.onNavigate(5); // الدرجات
      case DashAlertKind.fees:
        navigator.push<void>(
          AppRoute<void>(builder: (_) => const FeesScreen()),
        );
      case DashAlertKind.courseEnding:
        navigator.push<void>(
          AppRoute<void>(builder: (_) => const CoursesScreen()),
        );
    }
  }

  (IconData, Color) _alertStyle(DashAlertKind kind) {
    switch (kind) {
      case DashAlertKind.absence:
        return (Icons.person_off_rounded, AppColors.red);
      case DashAlertKind.fees:
        return (Icons.account_balance_wallet_rounded, AppColors.amber);
      case DashAlertKind.courseEnding:
        return (Icons.hourglass_bottom_rounded, AppColors.cyan);
      case DashAlertKind.gradesMissing:
        return (Icons.grade_rounded, AppColors.violet);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final data = _data;
    final visible = visibleAlerts(app, data);
    final hiddenCount = data == null ? 0 : data.alerts.length - visible.length;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'التنبيهات${visible.isEmpty ? '' : ' (${visible.length})'}',
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (hiddenCount > 0)
                    TextButton.icon(
                      onPressed: _restoreHidden,
                      icon: const Icon(Icons.visibility_rounded, size: 18),
                      label: Text('إظهار المخفية ($hiddenCount)'),
                    ),
                  IconButton(
                    tooltip: 'حدود التنبيهات',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.tune_rounded),
                    onPressed: _editThresholds,
                  ),
                ],
              ),
            ),
            Flexible(
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      children: <Widget>[
                        if (app.backupReminder) ...<Widget>[
                          AppCard(
                            child: Row(children: <Widget>[
                              const Icon(Icons.backup_rounded,
                                  color: AppColors.amber),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(app.lastBackup == null
                                    ? 'لا توجد نسخة احتياطية بعد. صدّر نسخة واحفظها خارج الجوال.'
                                    : 'مرّ وقت على آخر نسخة احتياطية. صدّر نسخة جديدة واحفظها خارج الجوال.'),
                              ),
                              TextButton(
                                onPressed: () {
                                  final navigator = Navigator.of(context);
                                  navigator.pop();
                                  navigator.push<void>(AppRoute<void>(
                                      builder: (_) =>
                                          const SettingsScreen()));
                                },
                                child: const Text('نسخ الآن'),
                              ),
                              TextButton(
                                onPressed: () async {
                                  await app.snoozeBackupReminder();
                                  if (mounted) setState(() {});
                                },
                                child: const Text('غداً'),
                              ),
                            ]),
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (visible.isEmpty && !app.backupReminder)
                          AppCard(
                            child: Row(
                              children: <Widget>[
                                const Icon(Icons.check_circle_rounded,
                                    color: AppColors.green),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'لا تنبيهات حالياً — الغياب ضمن الحد، ولا رسوم متبقية بعد بدء الدراسة، ولا دورة قاربت تنتهي، ودرجات المواد المنتهية مرصودة.',
                                    style: TextStyle(
                                        color: cs.onSurfaceVariant),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          for (final a in visible) ...<Widget>[
                            _AlertTile(
                              alert: a,
                              style: _alertStyle(a.kind),
                              onTap: () => _openAlert(a),
                              onSnooze: () => _setAlertState(
                                a.id,
                                isoDate(DateTime.now()
                                    .add(const Duration(days: 3))),
                              ),
                              onDismiss: () =>
                                  _setAlertState(a.id, 'forever'),
                            ),
                            const SizedBox(height: 8),
                          ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String value;
  final String detail;
  final VoidCallback onTap;

  const _TaskCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.value,
    required this.detail,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AppCard(
      onTap: onTap,
      child: Row(
        children: <Widget>[
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(title,
                    style:
                        TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700),
                ),
                Text(detail,
                    style:
                        TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AlertTile extends StatelessWidget {
  final DashAlert alert;
  final (IconData, Color) style;
  final VoidCallback onTap;
  final VoidCallback onSnooze;
  final VoidCallback onDismiss;

  const _AlertTile({
    required this.alert,
    required this.style,
    required this.onTap,
    required this.onSnooze,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (icon, color) = style;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(8, 10, 14, 10),
      child: Row(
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
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(alert.title,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(alert.detail,
                    style:
                        TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'خيارات التنبيه',
            onSelected: (v) {
              if (v == 'snooze') onSnooze();
              if (v == 'dismiss') onDismiss();
            },
            itemBuilder: (_) => const <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'snooze',
                child: Text('تأجيل 3 أيام'),
              ),
              PopupMenuItem<String>(
                value: 'dismiss',
                child: Text('تجاهل هذا التنبيه'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  final String title;
  final List<ChartPoint> points;
  final double? maxValue;
  final Color color;
  final String emptyText;

  const _ChartCard({
    required this.title,
    required this.points,
    this.maxValue,
    required this.color,
    required this.emptyText,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasData = points.any((p) => p.value > 0);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          if (!hasData)
            Text(emptyText, style: TextStyle(color: cs.onSurfaceVariant))
          else
            CustomPaint(
              size: Size(double.infinity, points.length * 36.0),
              painter: _BarChartPainter(
                points: points,
                maxValue: maxValue,
                color: color,
                labelColor: cs.onSurface,
                trackColor: cs.surfaceContainerHighest,
              ),
            ),
        ],
      ),
    );
  }
}

/// رسم أعمدة أفقية بـ CustomPainter (دون حزم خارجية).
/// التسمية عند جهة البداية (اليمين في RTL) والعمود يمتد نحو اليسار.
class _BarChartPainter extends CustomPainter {
  final List<ChartPoint> points;
  final double? maxValue;
  final Color color;
  final Color labelColor;
  final Color trackColor;

  const _BarChartPainter({
    required this.points,
    required this.maxValue,
    required this.color,
    required this.labelColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width <= 0) return;
    final maxV = maxValue ??
        points.map((p) => p.value).fold<double>(0, math.max);
    if (maxV <= 0) return;

    const labelW = 118.0;
    const valueW = 64.0;
    final barAreaW = math.max(40.0, size.width - labelW - valueW - 16);
    final rowH = size.height / points.length;
    final barH = math.min(18.0, rowH - 12);
    final trackPaint = Paint()..color = trackColor;
    final barPaint = Paint()..color = color;

    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final top = i * rowH + (rowH - barH) / 2;
      // التسمية يميناً
      _drawText(canvas, p.label, size.width - labelW, i * rowH + 4,
          labelW, 11, FontWeight.w600, TextAlign.right);
      // مسار العمود وخلفه
      final barRight = size.width - labelW - 8;
      final track = RRect.fromRectAndRadius(
        Rect.fromLTWH(barRight - barAreaW, top, barAreaW, barH),
        const Radius.circular(9),
      );
      canvas.drawRRect(track, trackPaint);
      final w = barAreaW * (p.value / maxV).clamp(0.0, 1.0);
      if (w > 0) {
        final bar = RRect.fromRectAndRadius(
          Rect.fromLTWH(barRight - w, top, w, barH),
          const Radius.circular(9),
        );
        canvas.drawRRect(bar, barPaint);
      }
      // القيمة يسار العمود
      _drawText(canvas, p.valueLabel, 0, i * rowH + 4, valueW, 11,
          FontWeight.w700, TextAlign.left);
    }
  }

  void _drawText(Canvas canvas, String text, double x, double y, double w,
      double fontSize, FontWeight weight, TextAlign align) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: fontSize,
          fontWeight: weight,
          color: labelColor,
        ),
      ),
      textDirection: TextDirection.rtl,
      textAlign: align,
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: w);
    tp.paint(canvas, Offset(x, y));
  }

  @override
  bool shouldRepaint(_BarChartPainter old) =>
      old.points != points ||
      old.maxValue != maxValue ||
      old.color != color ||
      old.labelColor != labelColor ||
      old.trackColor != trackColor;
}
