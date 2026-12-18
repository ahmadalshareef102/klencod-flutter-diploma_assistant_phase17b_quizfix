import 'package:flutter/material.dart';

import '../core/adaptive.dart';
import '../core/app_state.dart';

import 'attendance_screen.dart';
import 'exams_screen.dart';
import 'home_screen.dart';
import 'grades_screen.dart';
import 'questions_screen.dart';
import 'fees_screen.dart';
import 'security_screen.dart';
import 'settings_screen.dart';
import 'students_screen.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _index = 0;
  final List<int> _history = <int>[];

  bool? _studentMode;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final student = AppScope.of(context).studentMode;
    if (_studentMode != student) {
      _studentMode = student;
      // عند تبديل الوضع ارجع للرئيسية حتى لا يبقى تبويب مخفي مفتوحاً.
      _index = 0;
      _history.clear();
    }
  }

  /// تبويبات ظاهرة: في وضع عرض الطالب تُخفى الاختبارات والدرجات.
  List<int> get _visible =>
      (_studentMode ?? false) ? const <int>[0, 1, 2, 3] : const <int>[0, 1, 2, 3, 4, 5];

  void _go(int i) {
    if (!_visible.contains(i)) i = 0;
    if (i == _index) return;
    setState(() {
      _history.add(_index);
      _index = i;
    });
  }

  /// زر الرجوع: يعود للتبويب السابق ثم للرئيسية، ولا يخرج من التطبيق إلا من الرئيسية.
  void _back() {
    setState(() {
      if (_history.isNotEmpty) {
        _index = _history.removeLast();
      } else {
        _index = 0;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _back();
      },
      child: _scaffold(context),
    );
  }

  static const List<(IconData, IconData, String)> _items =
      <(IconData, IconData, String)>[
    (Icons.home_outlined, Icons.home_rounded, 'الرئيسية'),
    (Icons.groups_outlined, Icons.groups_rounded, 'الطلاب'),
    (Icons.fact_check_outlined, Icons.fact_check_rounded, 'الحضور'),
    (Icons.quiz_outlined, Icons.quiz_rounded, 'الأسئلة'),
    (Icons.description_outlined, Icons.description_rounded, 'الاختبارات'),
    (Icons.assessment_outlined, Icons.assessment_rounded, 'الدرجات'),
  ];

  Widget _pages() => IndexedStack(
        index: _index,
        children: <Widget>[
          HomeScreen(onNavigate: _go),
          const StudentsScreen(),
          const AttendanceScreen(),
          const QuestionsScreen(),
          const ExamsScreen(),
          const GradesScreen(),
        ],
      );

  void _push(Widget w) => Navigator.push<void>(
      context, AppRoute<void>(builder: (_) => w));

  Widget _scaffold(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (width >= 900) {
      // عرض الحاسوب: قائمة جانبية بدل الشريط السفلي، ومحتوى بعرض مريح في الوسط.
      return Scaffold(
        body: Row(
          children: <Widget>[
            NavigationRail(
              extended: true,
              minExtendedWidth: 210,
              selectedIndex: _visible.indexOf(_index) < 0 ? 0 : _visible.indexOf(_index),
              onDestinationSelected: (pos) => _go(_visible[pos]),
              leading: const Padding(
                padding: EdgeInsets.fromLTRB(12, 20, 12, 12),
                child: Text('مساعد المدرب',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ),
              trailing: Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (_studentMode ?? false)
                          TextButton.icon(
                            onPressed: () => exitStudentModeFlow(context),
                            icon: const Icon(Icons.lock_open_rounded),
                            label: const Text('خروج من وضع الطالب'),
                          )
                        else ...<Widget>[
                          TextButton.icon(
                            onPressed: () => _push(const FeesScreen()),
                            icon: const Icon(Icons.account_balance_wallet_rounded),
                            label: const Text('الرسوم والمحاسبة'),
                          ),
                          TextButton.icon(
                            onPressed: () => _push(const SettingsScreen()),
                            icon: const Icon(Icons.settings_rounded),
                            label: const Text('الإعدادات'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              destinations: <NavigationRailDestination>[
                for (final it in _visible.map((i) => _items[i]))
                  NavigationRailDestination(
                    icon: Icon(it.$1),
                    selectedIcon: Icon(it.$2),
                    label: Text(it.$3),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: _pages(),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: _pages(),
      bottomNavigationBar: NavigationBar(
        selectedIndex:
            _visible.indexOf(_index) < 0 ? 0 : _visible.indexOf(_index),
        onDestinationSelected: (pos) => _go(_visible[pos]),
        destinations: <NavigationDestination>[
          for (final i in _visible)
            NavigationDestination(
              icon: Icon(_items[i].$1),
              selectedIcon: Icon(_items[i].$2),
              label: _items[i].$3,
            ),
        ],
      ),
    );
  }
}
