import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'db.dart';
import 'models.dart';
import 'security.dart';
import 'utils.dart';

/// حالة التطبيق العامة (بدون حزم خارجية): ChangeNotifier + InheritedNotifier.
class AppState extends ChangeNotifier {
  final AppDb _db = AppDb.instance;

  bool loading = true;
  String? loadError;
  List<Cohort> cohorts = <Cohort>[];
  int? cohortId;
  List<Student> students = <Student>[];
  List<Course> courses = <Course>[];
  Map<String, String> settings = <String, String>{};

  /// يزداد عند تغيّر الحضور أو الأسئلة ليُحدّث لوحة المعلومات.
  int dataVersion = 0;

  void bump() {
    dataVersion++;
    notifyListeners();
  }

  // ---------------- المرحلة 12: الحماية ----------------

  bool _sessionUnlocked = true;

  /// وضع عرض الطالب: يخفي الرسوم والدرجات والاختبارات والإعدادات.
  bool studentMode = false;

  String? autoBackupError;

  bool get pinEnabled => (settings['security_pin_hash'] ?? '').isNotEmpty;

  /// التطبيق مقفل الآن (يوجد رقم سري ولم يُفتح في هذه الجلسة،
  /// ولا نحن في وضع عرض الطالب).
  bool get isLocked => pinEnabled && !_sessionUnlocked && !studentMode;

  bool unlockWithPin(String pin) {
    if (!verifyPin(pin, settings['security_pin_hash'])) return false;
    _sessionUnlocked = true;
    notifyListeners();
    return true;
  }

  /// قفل فوري (عند إخفاء التطبيق أو بطلب المستخدم).
  void lockNow() {
    if (!pinEnabled || studentMode) return;
    _sessionUnlocked = false;
    notifyListeners();
  }

  Future<void> setPin(String pin) async {
    await setSettingValue('security_pin_hash', hashPin(pin));
    _sessionUnlocked = true;
    notifyListeners();
  }

  Future<void> removePin() async {
    await setSettingValue('security_pin_hash', '');
    _sessionUnlocked = true;
    studentMode = false;
    notifyListeners();
  }

  /// الدخول لوضع عرض الطالب يتطلب رقماً سرياً (للخروج منه).
  bool enterStudentMode() {
    if (!pinEnabled) return false;
    studentMode = true;
    notifyListeners();
    return true;
  }

  bool exitStudentMode(String pin) {
    if (!verifyPin(pin, settings['security_pin_hash'])) return false;
    studentMode = false;
    _sessionUnlocked = true;
    notifyListeners();
    return true;
  }

  bool get backupReminder => backupReminderDue(settings, DateTime.now());
  DateTime? get lastBackup => lastBackupAt(settings);

  Future<void> markBackupDone() async {
    final now = DateTime.now().toIso8601String();
    settings['last_backup_at'] = now;
    await _db.setSetting('last_backup_at', now);
    notifyListeners();
  }

  Future<void> snoozeBackupReminder() async {
    final until = DateTime.now().add(const Duration(days: 1));
    await setSettingValue(
        'backup_reminder_snooze', until.toIso8601String());
  }

  /// نسخة تلقائية في مجلد مستندات التطبيق عند استحقاقها،
  /// مع الاحتفاظ بآخر 5 نسخ تلقائية. لا توقف التطبيق عند فشلها.
  Future<void> maybeAutoBackup() async {
    if (!autoBackupEnabled(settings)) return;
    if (!backupDue(settings, DateTime.now())) return;
    try {
      final dir = Directory(
          p.join((await getApplicationDocumentsDirectory()).path, 'backups'));
      await dir.create(recursive: true);
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(RegExp(r'[^0-9]'), '')
          .substring(0, 14);
      final file = File(p.join(dir.path, 'diploma_auto_$stamp.json'));
      await file.writeAsString(await exportBackup(), flush: true);
      final autos = dir
          .listSync()
          .whereType<File>()
          .where((f) => p.basename(f.path).startsWith('diploma_auto_'))
          .toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      for (final old in autos.skip(5)) {
        try {
          await old.delete();
        } catch (_) {}
      }
      autoBackupError = null;
      settings['last_auto_backup_at'] = DateTime.now().toIso8601String();
      await _db.setSetting(
          'last_auto_backup_at', settings['last_auto_backup_at']!);
      await markBackupDone();
    } catch (e) {
      autoBackupError = '$e';
      notifyListeners();
    }
  }

  // ---------------- التهيئة ----------------

  Future<void> init() async {
    try {
      settings = await _db.allSettings();
      cohorts = await _db.cohorts();
      if (cohorts.isEmpty) {
        await _db.addCohort('الدفعة الأولى');
        cohorts = await _db.cohorts();
      }
      final saved = int.tryParse(settings['cohort_id'] ?? '');
      cohortId = cohorts.any((c) => c.id == saved) ? saved : cohorts.first.id;
      await _loadCohortData();
      loadError = null;
      _sessionUnlocked = !pinEnabled;
      unawaited(maybeAutoBackup());
    } catch (e) {
      loadError = 'تعذّر فتح قاعدة البيانات: $e';
    }
    loading = false;
    notifyListeners();
  }

  Future<void> _loadCohortData() async {
    final id = cohortId;
    if (id == null) {
      students = <Student>[];
      courses = <Course>[];
      return;
    }
    students = await _db.students(id);
    courses = await _loadCourses(id);
  }

  // ---------------- الإعدادات ----------------

  String get instituteName => settings['institute'] ?? 'معهد سمارت سكلز للتدريب والتأهيل';
  String? get instituteLogoPath => settings['institute_logo_path'];

  ThemeMode get themeMode {
    switch (settings['theme']) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  Future<void> setThemeMode(ThemeMode m) async {
    final v = m == ThemeMode.light
        ? 'light'
        : m == ThemeMode.dark
            ? 'dark'
            : 'system';
    settings['theme'] = v;
    await _db.setSetting('theme', v);
    notifyListeners();
  }

  Future<void> setSettingValue(String key, String value) async {
    settings[key] = value;
    await _db.setSetting(key, value);
    notifyListeners();
  }

  String get currency => (settings['currency'] ?? '').trim().isEmpty
      ? 'ريال يمني'
      : settings['currency']!.trim();

  double get cohortFee =>
      double.tryParse(settings['cohort_fee_${cohortId ?? 0}'] ?? '') ?? 0;

  Future<void> setCohortFee(double v) async {
    final id = cohortId;
    if (id == null) return;
    final old = cohortFee;
    await setSettingValue('cohort_fee_$id', v.toString());
    await _db.logCohortFeeChange(id, old, v);
  }

  Future<void> setInstituteName(String name) async {
    settings['institute'] = name;
    await _db.setSetting('institute', name);
    notifyListeners();
  }

  // ---------------- الدفعات ----------------

  Cohort? get currentCohort {
    for (final c in cohorts) {
      if (c.id == cohortId) return c;
    }
    return null;
  }

  Future<void> selectCohort(int id) async {
    cohortId = id;
    settings['cohort_id'] = '$id';
    await _db.setSetting('cohort_id', '$id');
    await _loadCohortData();
    notifyListeners();
  }

  Future<void> addCohort(String name, [ProgramTemplate? tpl]) async {
    final id = await _db.addCohort(name, tpl);
    cohorts = await _db.cohorts();
    await selectCohort(id);
  }

  double get hoursPerDay {
    final v = double.tryParse(
        toWesternDigits((settings['hours_per_day'] ?? '').trim()));
    return (v == null || v <= 0) ? 2 : v;
  }

  Future<List<Course>> _loadCourses(int cohortId) async =>
      (await _db.courses(cohortId)).map((c) => c.withAuto(hoursPerDay)).toList();

  Future<void> setHoursPerDay(double v) async {
    settings['hours_per_day'] = v.toString();
    await _db.setSetting('hours_per_day', v.toString());
    if (cohortId != null) courses = await _loadCourses(cohortId!);
    notifyListeners();
  }

  List<ProgramTemplate> get templates {
    final out = List<ProgramTemplate>.of(ProgramTemplate.builtIn);
    try {
      final raw = settings['templates'];
      if (raw != null && raw.isNotEmpty) {
        for (final e in jsonDecode(raw) as List) {
          out.add(ProgramTemplate.fromJson(e as Map<String, dynamic>));
        }
      }
    } catch (_) {}
    return out;
  }

  Future<void> saveTemplate(String label) async {
    final c = currentCohort;
    if (c == null) return;
    final mine = templates.where((t) => !t.builtin).toList()
      ..removeWhere((t) => t.label == label)
      ..add(ProgramTemplate(
        label: label,
        kind: c.kind,
        programAr: c.programAr,
        programEn: c.programEn,
        department: c.department,
        signTitle: c.signTitle,
        courses: courses.map((e) => TplCourse(e.name, e.hours)).toList(),
      ));
    final txt = jsonEncode(mine.map((t) => t.toJson()).toList());
    settings['templates'] = txt;
    await _db.setSetting('templates', txt);
    notifyListeners();
  }

  Future<void> deleteTemplate(String label) async {
    final mine = templates.where((t) => !t.builtin && t.label != label).toList();
    final txt = jsonEncode(mine.map((t) => t.toJson()).toList());
    settings['templates'] = txt;
    await _db.setSetting('templates', txt);
    notifyListeners();
  }

  Future<void> updateProgram({
    required String kind,
    required String programAr,
    required String programEn,
    required String department,
    required String signTitle,
    required String trainer,
  }) async {
    final id = cohortId;
    if (id == null) return;
    await _db.updateCohortProgram(id, <String, Object?>{
      'kind': kind,
      'program_ar': programAr,
      'program_en': programEn,
      'department': department,
      'sign_title': signTitle,
      'trainer': trainer,
    });
    cohorts = await _db.cohorts();
    notifyListeners();
  }

  Future<void> addCourse(String name, int hours) async {
    final id = cohortId;
    if (id == null) return;
    await _db.addCourse(id, name, hours);
    courses = await _loadCourses(id);
    notifyListeners();
  }

  Future<void> deleteCourse(int courseId) async {
    final id = cohortId;
    if (id == null) return;
    await _db.deleteCourse(courseId, id);
    await _loadCohortData();
    notifyListeners();
  }

  Future<void> renameCohort(int id, String name) async {
    await _db.renameCohort(id, name);
    cohorts = await _db.cohorts();
    notifyListeners();
  }

  /// يرجع false إذا كانت الدفعة الأخيرة (لا يمكن حذفها).
  Future<bool> deleteCohort(int id) async {
    if (cohorts.length <= 1) return false;
    await _db.deleteCohort(id);
    cohorts = await _db.cohorts();
    if (cohortId == id) {
      await selectCohort(cohorts.first.id);
    } else {
      notifyListeners();
    }
    return true;
  }

  // ---------------- الطلاب ----------------

  int get nextStudentNumber =>
      students.fold<int>(0, (m, s) => s.number > m ? s.number : m) + 1;

  bool numberTaken(int number, {int? exceptId}) =>
      students.any((s) => s.number == number && s.id != exceptId);

  Future<void> saveStudent(Student s) async {
    if (s.id == null) {
      await _db.insertStudent(s);
    } else {
      await _db.updateStudent(s);
    }
    students = await _db.students(cohortId!);
    notifyListeners();
  }

  Future<void> deleteStudent(int id) async {
    await _db.deleteStudent(id);
    students = await _db.students(cohortId!);
    notifyListeners();
  }

  Future<List<MapEntry<Student, String>>> otherCohortStudents() =>
      _db.studentsOfOtherCohorts(cohortId ?? -1);

  /// تسجيل طلاب موجودين في دفعة أخرى ضمن الدفعة الحالية (نسخ بياناتهم الشخصية
  /// بدون درجاتهم). يتخطى من اسمه موجود أصلاً. يرجع عدد المضافين.
  Future<int> enrollStudents(List<Student> src) async {
    final cid = cohortId;
    if (cid == null) return 0;
    final have = students.map((s) => s.name.trim()).toSet();
    var n = nextStudentNumber;
    final list = <Student>[];
    for (final s in src) {
      if (!have.add(s.name.trim())) continue;
      list.add(Student(
        cohortId: cid,
        number: n++,
        name: s.name,
        phone: s.phone,
        photoPath: s.photoPath,
        nameEn: s.nameEn,
        birthPlace: s.birthPlace,
        birthPlaceEn: s.birthPlaceEn,
        birthDate: s.birthDate,
        nationality: s.nationality,
        gender: s.gender,
      ));
    }
    if (list.isEmpty) return 0;
    await _db.insertStudents(list);
    students = await _db.students(cid);
    notifyListeners();
    return list.length;
  }

  /// استيراد قائمة نصية: كل سطر "الاسم" أو "الاسم، رقم الهاتف". يرجع عدد المضافين.
  Future<int> importNames(String text) async {
    final cid = cohortId;
    if (cid == null) return 0;
    var n = nextStudentNumber;
    final list = <Student>[];
    final numbering = RegExp(r'^[0-9٠-٩]+\s*[\.\-\)]\s*');
    for (final raw in text.split(RegExp(r'[\r\n]+'))) {
      var line = raw.trim();
      if (line.isEmpty) continue;
      line = line.replaceFirst(numbering, '');
      final parts = line.split(RegExp(r'[,،;؛\t]'));
      final name = parts.first.trim();
      if (name.isEmpty) continue;
      final phone = parts.length > 1 ? parts[1].trim() : '';
      list.add(Student(cohortId: cid, number: n++, name: name, phone: phone));
    }
    if (list.isEmpty) return 0;
    await _db.insertStudents(list);
    students = await _db.students(cid);
    notifyListeners();
    return list.length;
  }

  // ---------------- الدورات ----------------

  /// الدورة الجارية الآن، وإلا أول دورة لم تنتهِ.
  Course? get currentCourse {
    final now = DateTime.now();
    for (final c in courses) {
      if (c.statusAt(now) == CourseStatus.running) return c;
    }
    for (final c in courses) {
      final s = c.statusAt(now);
      if (s == CourseStatus.upcoming || s == CourseStatus.unscheduled) {
        return c;
      }
    }
    return null;
  }

  Future<void> saveCourse({
    required int id,
    required String name,
    required String? startDate,
    required String? endDate,
    required int lectures,
    int? hours,
  }) async {
    if (hours != null) await _db.updateCourseHours(id, hours);
    await _db.updateCourse(
      id: id,
      name: name,
      startDate: startDate,
      endDate: endDate,
      lectures: lectures,
    );
    courses = await _loadCourses(cohortId!);
    notifyListeners();
  }

  // ---------------- النسخ الاحتياطي ----------------

  Future<String> exportBackup() async {
    final data = await _db.exportAll();
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  /// فحص ملف الاستعادة قبل لمس البيانات (للعرض في نافذة التأكيد).
  BackupInfo inspectBackupText(String text) =>
      inspectBackup(text, AppDb.tables);

  Future<void> importBackup(String text) async {
    // فحص كامل أولاً: ملف تالف لا يمس البيانات الحالية إطلاقاً.
    inspectBackupText(text);
    final data = jsonDecode(text) as Map<String, dynamic>;
    // لقطة أمان من البيانات الحالية قبل الاستبدال، للرجوع إن لزم.
    final dir = Directory(
        p.join((await getApplicationDocumentsDirectory()).path, 'backups'));
    await dir.create(recursive: true);
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(RegExp(r'[^0-9]'), '')
        .substring(0, 14);
    await File(p.join(dir.path, 'before_restore_$stamp.json'))
        .writeAsString(await exportBackup(), flush: true);
    studentMode = false;
    await _db.importAll(data);
    await init();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  /// للقراءة داخل build (يعيد البناء عند أي تغيير).
  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// للقراءة داخل initState أو الأحداث (لا يعيد البناء).
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
