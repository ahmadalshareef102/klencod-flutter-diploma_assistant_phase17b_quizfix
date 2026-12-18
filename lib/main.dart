import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'core/app_state.dart';
import 'core/platform.dart';
import 'core/theme.dart';
import 'screens/security_screen.dart';
import 'screens/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (isDesktop) {
    // على الحاسوب تعمل SQLite عبر FFI، وتُحفظ القاعدة في مجلد بيانات التطبيق.
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await getApplicationSupportDirectory();
    await databaseFactory.setDatabasesPath(dir.path);
  }
  runApp(const DiplomaApp());
}

class DiplomaApp extends StatefulWidget {
  const DiplomaApp({super.key});

  @override
  State<DiplomaApp> createState() => _DiplomaAppState();
}

class _DiplomaAppState extends State<DiplomaApp> with WidgetsBindingObserver {
  final AppState _state = AppState();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _state.init();
  }

  @override
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // قفل عند إخفاء التطبيق (لا في وضع عرض الطالب: الخروج منه بالرقم).
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _state.lockNow();
    }
    if (state == AppLifecycleState.resumed) {
      _state.maybeAutoBackup();
    }
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: _state,
      child: ListenableBuilder(
        listenable: _state,
        builder: (context, _) {
          return MaterialApp(
            title: 'مساعد المدرب',
            debugShowCheckedModeBanner: false,
            locale: const Locale('ar'),
            supportedLocales: const <Locale>[Locale('ar')],
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: buildTheme(Brightness.light),
            darkTheme: buildTheme(Brightness.dark),
            themeMode: _state.themeMode,
            // طبقة القفل فوق كل الشاشات المفتوحة حتى لا تُتجاوز بالرجوع.
            builder: (context, child) => Stack(
              children: <Widget>[
                if (child != null) child,
                if (!_state.loading && _state.isLocked)
                  const Positioned.fill(child: LockScreen()),
              ],
            ),
            home: _state.loading
                ? const _Splash()
                : _state.loadError != null
                    ? _ErrorView(message: _state.loadError!)
                    : const Shell(),
          );
        },
      ),
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.gradient),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.school_rounded, color: Colors.white, size: 72),
              SizedBox(height: 16),
              Text(
                'مساعد مدرس الدورات والدبلومات',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 24),
              CircularProgressIndicator(color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  const _ErrorView({required this.message});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.error_outline, size: 56, color: AppColors.red),
              const SizedBox(height: 12),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => AppScope.read(context).init(),
                child: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}