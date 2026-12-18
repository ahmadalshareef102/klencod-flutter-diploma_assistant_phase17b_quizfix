import '../core/adaptive.dart';
import '../core/platform.dart';
import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/attendance_utils.dart';
import '../core/db.dart';
import '../core/home_shortcuts.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'cohort_sheet.dart';
import 'courses_screen.dart';
import 'dashboard_section.dart';
import 'fees_screen.dart';
import 'global_search_screen.dart';
import 'lecture_plan_screen.dart';
import 'scan_screen.dart';
import 'security_screen.dart';
import 'settings_screen.dart';
import 'student_cards_screen.dart';
import 'student_form.dart';

class HomeScreen extends StatefulWidget {
  final ValueChanged<int> onNavigate;
  const HomeScreen({super.key, required this.onNavigate});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  Widget build(BuildContext context) {
    final onNavigate = widget.onNavigate;
    final app = AppScope.of(context);
    final top = MediaQuery.of(context).padding.top;
    final course = app.currentCourse;

    return ListView(
      padding: EdgeInsets.zero,
      children: <Widget>[
        // ---------- الترويسة ----------
        Container(
          padding: EdgeInsets.fromLTRB(20, top + 22, 20, 30),
          decoration: const BoxDecoration(
            gradient: AppColors.gradient,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      app.instituteName,
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ),
                  IconButton(
                    tooltip: 'بحث شامل',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.search_rounded, color: Colors.white),
                    onPressed: () =>
                        _open(context, const GlobalSearchScreen()),
                  ),
                  // المرحلة 16: التنبيهات في جرس بعدّاد يفتح نافذتها
                  // الخاصة، بدل إزاحة الاختصارات لأسفل الرئيسية.
                  if (!app.studentMode)
                    AlertsBell(
                      key: ValueKey<String>(
                          'bell|${app.cohortId}|${app.dataVersion}|${app.backupReminder}'),
                      onNavigate: onNavigate,
                    ),
                  if (app.studentMode)
                    IconButton(
                      tooltip: 'الخروج من وضع عرض الطالب',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.lock_open_rounded,
                          color: Colors.white),
                      onPressed: () => exitStudentModeFlow(context),
                    )
                  else
                    IconButton(
                      tooltip: 'الإعدادات والنسخ الاحتياطي',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.settings_rounded,
                          color: Colors.white),
                      onPressed: () => _open(context, const SettingsScreen()),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'مساعد مدرس الدورات والدبلومات',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              InkWell(
                borderRadius: BorderRadius.circular(30),
                onTap: app.studentMode ? null : () => showCohortSheet(context),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(Icons.layers_outlined,
                          color: Colors.white, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        app.currentCohort?.name ?? 'الدفعة',
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.expand_more,
                          color: Colors.white, size: 20),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AppCard(
                onTap: () => _open(context, const GlobalSearchScreen()),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.search_rounded,
                        color: AppColors.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        app.studentMode
                            ? 'بحث شامل: طالب أو دورة أو سؤال'
                            : 'بحث شامل: طالب أو دورة أو اختبار أو سؤال',
                        style: TextStyle(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Icon(Icons.chevron_left_rounded),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (app.studentMode)
                AppCard(
                  child: Row(children: <Widget>[
                    const Icon(Icons.visibility_rounded,
                        color: AppColors.primary),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                          'وضع عرض الطالب: الرسوم والدرجات والاختبارات مخفية.'),
                    ),
                    TextButton(
                      onPressed: () => exitStudentModeFlow(context),
                      child: const Text('خروج'),
                    ),
                  ]),
                ),
              // ---------- اختصارات سريعة (أعلى الرئيسية) ----------
              LayoutBuilder(builder: (context, box) {
                final cols = box.maxWidth >= 900 ? 4 : 3;
                return _shortcutGrid(context, app, cols);
              }),
              const SizedBox(height: 8),
              // ---------- عرض الحاسوب (شبكة عريضة) ----------
              LayoutBuilder(builder: (context, box) {
                final wide = box.maxWidth >= 640;
                if (!wide) return const SizedBox.shrink();
                final cols = box.maxWidth >= 900 ? 4 : 3;
                final w = (box.maxWidth - 12 * (cols - 1)) / cols;
                Widget cell(Widget c) => SizedBox(width: w, child: c);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(spacing: 12, runSpacing: 12, children: <Widget>[
                      cell(StatCard(
                        icon: Icons.groups_rounded,
                        label: 'طلاب الدفعة',
                        value: '${app.students.length}',
                        color: AppColors.primary,
                      )),
                      cell(StatCard(
                        icon: Icons.layers_rounded,
                        label: 'عدد الدفعات',
                        value: '${app.cohorts.length}',
                        color: AppColors.violet,
                      )),
                      cell(StatCard(
                        icon: Icons.menu_book_rounded,
                        label: 'الدورة الحالية',
                        value: course?.name ?? 'لا توجد دورة محددة',
                        valueSize: 15,
                        color: AppColors.cyan,
                      )),
                      cell(_AttendanceStat(
                        key: ValueKey<String>(
                            'w${app.cohortId}|${course?.id}|${app.dataVersion}|${app.students.length}'),
                        courseId: course?.id,
                        students: app.students,
                      )),
                    ]),
                  ],
                );
              }),
              // ---------- عرض الجوال ----------
              LayoutBuilder(builder: (context, box) {
                if (box.maxWidth >= 640) return const SizedBox.shrink();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: StatCard(
                      icon: Icons.groups_rounded,
                      label: 'طلاب الدفعة',
                      value: '${app.students.length}',
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: StatCard(
                      icon: Icons.layers_rounded,
                      label: 'عدد الدفعات',
                      value: '${app.cohorts.length}',
                      color: AppColors.violet,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              StatCard(
                icon: Icons.menu_book_rounded,
                label: 'الدورة الحالية',
                value: course?.name ?? 'لا توجد دورة محددة',
                valueSize: 17,
                color: AppColors.cyan,
              ),
              const SizedBox(height: 10),
              _AttendanceStat(
                key: ValueKey<String>(
                    '${app.cohortId}|${course?.id}|${app.dataVersion}|${app.students.length}'),
                courseId: course?.id,
                students: app.students,
              ),

                  ],
                );
              }),
              if (!app.studentMode) ...<Widget>[
              // ---------- مهام اليوم ولوحة المتابعة (بعد الاختصارات) ----------
              DashboardSection(
                key: ValueKey<String>(
                    'dash|${app.cohortId}|${app.dataVersion}|${app.students.map((s) => '${s.id}:${s.name}').join(',')}|${app.courses.map((c) => '${c.id}:${c.name}:${c.startDate}:${c.endDate}').join(',')}|${app.settings['dash_absence_limit']}|${app.settings['dash_course_end_days']}|${app.cohortFee}'),
                onNavigate: onNavigate,
              ),
              ],
              if (!app.studentMode) ...<Widget>[
                const SectionTitle('التقييم وكشوف الدرجات'),
                _ComingSoonGrid(onNavigate: onNavigate),
              ],
            ],
          ),
        ),
      ],
    );
  }
  /// تعريفات الاختصارات بمعرّفاتها الثابتة (المرحلة 13).
  List<({String id, IconData icon, String label, Color color, VoidCallback onTap})>
      _shortcutDefs(BuildContext context, AppState app) {
    final all =
        <({String id, IconData icon, String label, Color color, VoidCallback onTap})>[
      (
        id: 'search',
        icon: Icons.search_rounded,
        label: 'بحث شامل',
        color: AppColors.primary,
        onTap: () => _open(context, const GlobalSearchScreen()),
      ),
      (
        id: 'add_student',
        icon: Icons.person_add_alt_1,
        label: 'إضافة طالب',
        color: AppColors.primary,
        onTap: () => showStudentForm(context),
      ),
      (
        id: 'attendance',
        icon: Icons.fact_check_rounded,
        label: 'تحضير اليوم',
        color: AppColors.amber,
        onTap: () => widget.onNavigate(2),
      ),
      (
        id: 'cards',
        icon: Icons.badge_rounded,
        label: 'بطاقات QR',
        color: AppColors.green,
        onTap: () => _open(context, const StudentCardsScreen()),
      ),
      (
        id: 'courses',
        icon: Icons.event_note_rounded,
        label: 'الدورات',
        color: AppColors.cyan,
        onTap: () => _open(context, const CoursesScreen()),
      ),
      (
        id: 'lectures',
        icon: Icons.route_rounded,
        label: 'خطة المحاضرات والكوزات',
        color: AppColors.cyan,
        onTap: () => _open(context, const LecturePlanScreen()),
      ),
      (
        id: 'questions',
        icon: Icons.quiz_rounded,
        label: 'بنك الأسئلة',
        color: AppColors.pink,
        onTap: () => widget.onNavigate(3),
      ),
      (
        id: 'exams',
        icon: Icons.description_rounded,
        label: 'الاختبارات',
        color: AppColors.violet,
        onTap: () => widget.onNavigate(4),
      ),
      (
        id: 'fees',
        icon: Icons.account_balance_wallet_rounded,
        label: 'الرسوم والمحاسبة',
        color: AppColors.amber,
        onTap: () => _open(context, const FeesScreen()),
      ),
      (
        id: 'scan',
        icon: Icons.qr_code_scanner_rounded,
        label: 'مسح وتصحيح',
        color: AppColors.green,
        onTap: () => _open(context, const ScanScreen()),
      ),
      (
        id: 'backup',
        icon: Icons.backup_rounded,
        label: 'نسخة احتياطية',
        color: AppColors.green,
        onTap: () => _open(context, const SettingsScreen()),
      ),
    ];
    // وضع عرض الطالب: الحساسة مخفية مهما كان ترتيبها المحفوظ،
    // والمسح بالكاميرا لا يظهر على الحاسوب كما كان.
    final visible = all.where((d) {
      if (app.studentMode && sensitiveShortcuts.contains(d.id)) return false;
      if (isDesktop && d.id == 'scan') return false;
      return true;
    }).toList();
    final order = parseShortcutOrder(app.settings['home_shortcut_order']);
    visible.sort((a, b) => order.indexOf(a.id).compareTo(order.indexOf(b.id)));
    return visible;
  }

  Widget _shortcutGrid(BuildContext context, AppState app, int cols) {
    final defs = _shortcutDefs(context, app);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Expanded(child: SectionTitle('اختصارات سريعة')),
            if (!app.studentMode)
              TextButton.icon(
                onPressed: () => _reorderShortcuts(context, app),
                icon: const Icon(Icons.swap_vert_rounded, size: 18),
                label: const Text('ترتيب'),
              ),
          ],
        ),
        LayoutBuilder(builder: (context, box) {
          final w = (box.maxWidth - 10 * (cols - 1)) / cols;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              for (final d in defs)
                SizedBox(
                  width: w,
                  child: _QuickAction(
                    icon: d.icon,
                    label: d.label,
                    color: d.color,
                    onTap: d.onTap,
                  ),
                ),
            ],
          );
        }),
      ],
    );
  }

  /// ترتيب الاختصارات بالسحب، ويُحفظ فوراً في الإعدادات.
  Future<void> _reorderShortcuts(BuildContext context, AppState app) async {
    // الترتيب الكامل المحفوظ (يشمل المخفية في وضع الطالب/الحاسوب)
    // حتى لا يضيع موضع اختصار مخفي مؤقتاً.
    var order = parseShortcutOrder(app.settings['home_shortcut_order']);
    final labels = <String, String>{
      for (final d in _shortcutDefs(context, app)) d.id: d.label,
      'add_student': 'إضافة طالب',
      'cards': 'بطاقات QR',
      'exams': 'الاختبارات',
      'fees': 'الرسوم والمحاسبة',
      'scan': 'مسح وتصحيح',
      'backup': 'نسخة احتياطية',
    };
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    'ترتيب الاختصارات — اسحب من المقبض',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              Flexible(
                child: ReorderableListView.builder(
                  shrinkWrap: true,
                  itemCount: order.length,
                  onReorder: (oldIndex, newIndex) async {
                    order = moveShortcut(order, oldIndex, newIndex);
                    setSheet(() {});
                    await app.setSettingValue(
                        'home_shortcut_order', serializeShortcutOrder(order));
                  },
                  itemBuilder: (_, i) => ListTile(
                    key: ValueKey<String>(order[i]),
                    leading: const Icon(Icons.drag_handle_rounded),
                    title: Text(labels[order[i]] ?? order[i]),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: <Widget>[
                    TextButton(
                      onPressed: () async {
                        order = List<String>.of(defaultShortcutOrder);
                        setSheet(() {});
                        await app.setSettingValue('home_shortcut_order',
                            serializeShortcutOrder(order));
                      },
                      child: const Text('استعادة الترتيب الافتراضي'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('تم'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

}

void _open(BuildContext context, Widget page) {
  Navigator.push<void>(
    context,
    AppRoute<void>(builder: (_) => page),
  );
}

/// بطاقة نسبة حضور الدورة الحالية (متوسط نسب الطلاب).
class _AttendanceStat extends StatelessWidget {
  final int? courseId;
  final List<Student> students;
  const _AttendanceStat({super.key, required this.courseId, required this.students});

  Future<double?> _load() async {
    final id = courseId;
    if (id == null) return null;
    final rows = await AppDb.instance.attendanceAll(id);
    final counts = summarizeAttendance(rows);
    final rates = <double>[
      for (final s in students)
        if (counts[s.id]?.rate != null) counts[s.id]!.rate!,
    ];
    if (rates.isEmpty) return null;
    return rates.reduce((a, b) => a + b) / rates.length;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<double?>(
      future: _load(),
      builder: (context, snap) => StatCard(
        icon: Icons.fact_check_rounded,
        label: 'نسبة الحضور (الدورة الحالية)',
        value: snap.connectionState == ConnectionState.done
            ? fmtRate(snap.data)
            : '…',
        color: AppColors.green,
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _QuickAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      child: Column(
        children: <Widget>[
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _ComingSoonGrid extends StatelessWidget {
  final ValueChanged<int> onNavigate;
  const _ComingSoonGrid({required this.onNavigate});

  static const List<(IconData, String, String)> _items =
      <(IconData, String, String)>[
    (Icons.grade_rounded, 'الدرجات والتقدير', 'رصد المواد من 100'),
    (Icons.table_chart_rounded, 'كشوف الدرجات', 'PDF وExcel'),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 2.3,
      children: <Widget>[
        for (final it in _items)
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => onNavigate(5),
            child: AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: <Widget>[
                  Icon(it.$1, color: cs.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          it.$2,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          it.$3,
                          style: TextStyle(
                              fontSize: 10, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
