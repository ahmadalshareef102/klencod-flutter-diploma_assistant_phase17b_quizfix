import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../core/export_utils.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';
import '../core/notify.dart' show defaultPayMessage;
import '../core/security.dart';
import '../core/adaptive.dart';
import 'cohort_sheet.dart';
import 'security_screen.dart';
import 'sync_screen.dart';
import 'courses_screen.dart' show fmtHpd;

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _editInstitute(BuildContext context) async {
    final app = AppScope.read(context);
    final name = await askText(
      context,
      title: 'اسم المعهد',
      label: 'اسم المعهد (يظهر في الترويسات)',
      initial: app.instituteName,
    );
    if (name == null) return;
    await app.setInstituteName(name);
  }


  Future<void> _editDocumentSetting(BuildContext context, String key, String title, String label, String fallback) async {
    final app = AppScope.read(context);
    final value = await askText(context, title: title, label: label, initial: app.settings[key] ?? fallback);
    if (value == null) return;
    await app.setSettingValue(key, value.trim());
  }

  Future<void> _pickInstituteLogo(BuildContext context) async {
    final app = AppScope.read(context);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image, allowMultiple: false);
      final source = result?.files.single.path;
      if (source == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final ext = p.extension(source).isEmpty ? '.png' : p.extension(source);
      final target = File(p.join(dir.path, 'institute_logo$ext'));
      await File(source).copy(target.path);
      await app.setSettingValue('institute_logo_path', target.path);
      if (context.mounted) showSnack(context, 'تم حفظ شعار المعهد');
    } catch (e) {
      if (context.mounted) showSnack(context, 'تعذّر حفظ الشعار: $e');
    }
  }

  Future<void> _removeInstituteLogo(BuildContext context) async {
    final app = AppScope.read(context);
    final path = app.instituteLogoPath;
    if (path != null) {
      try { final file = File(path); if (await file.exists()) await file.delete(); } catch (_) {}
    }
    await app.setSettingValue('institute_logo_path', '');
  }

  Future<void> _export(BuildContext context) async {
    final app = AppScope.read(context);
    try {
      final json = await app.exportBackup();
      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path, 'diploma_backup_${fileStamp()}.json'));
      await file.writeAsString(json);
      await app.markBackupDone();
      await shareFilePath(file.path, text: 'نسخة احتياطية - مساعد المدرب');
    } catch (e) {
      if (context.mounted) showSnack(context, 'تعذّر إنشاء النسخة: $e');
    }
  }

  Future<void> _import(BuildContext context) async {
    final app = AppScope.read(context);
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.any);
      final path = res?.files.single.path;
      if (path == null) return;
      if (!context.mounted) return;
      final text = await File(path).readAsString();
      // فحص ومعاينة قبل لمس البيانات: ملف تالف يُرفض هنا.
      final info = app.inspectBackupText(text);
      if (!context.mounted) return;
      final ok = await confirmDialog(
        context,
        title: 'استعادة نسخة احتياطية',
        message: 'نسخة بتاريخ ${info.exportedAt.isEmpty ? 'غير معروف' : info.exportedAt}\n'
            'الدفعات: ${info.counts['cohorts'] ?? 0}، الطلاب: ${info.counts['students'] ?? 0}، '
            'الدرجات: ${info.counts['grade_records'] ?? 0}، الدفعات المالية: ${info.counts['payments'] ?? 0}\n\n'
            'ستُستبدل كل البيانات الحالية ببيانات الملف، وستُحفظ لقطة أمان من بياناتك الحالية قبل الاستبدال. متابعة؟',
        confirmText: 'استعادة',
        danger: true,
      );
      if (!ok) return;
      await app.importBackup(text);
      if (context.mounted) showSnack(context, 'تمت استعادة النسخة الاحتياطية');
    } on FormatException catch (e) {
      if (context.mounted) showSnack(context, e.message);
    } catch (e) {
      if (context.mounted) showSnack(context, 'تعذّرت الاستعادة: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: <Widget>[
          const SectionTitle('عام'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: const Icon(Icons.apartment_rounded,
                      color: AppColors.primary),
                  title: const Text('اسم المعهد'),
                  subtitle: Text(app.instituteName),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => _editInstitute(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: app.instituteLogoPath != null &&
                          app.instituteLogoPath!.isNotEmpty &&
                          File(app.instituteLogoPath!).existsSync()
                      ? Image.file(File(app.instituteLogoPath!), width: 42, height: 42, fit: BoxFit.contain)
                      : const Icon(Icons.image_outlined, color: AppColors.primary),
                  title: const Text('شعار المعهد'),
                  subtitle: Text(app.instituteLogoPath == null || app.instituteLogoPath!.isEmpty
                      ? 'لم تتم إضافة شعار بعد' : 'تم حفظ الشعار على الجهاز'),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) => v == 'remove'
                        ? _removeInstituteLogo(context)
                        : _pickInstituteLogo(context),
                    itemBuilder: (_) => <PopupMenuEntry<String>>[
                      const PopupMenuItem(value: 'change', child: Text('إضافة / تغيير الشعار')),
                      if (app.instituteLogoPath != null && app.instituteLogoPath!.isNotEmpty)
                        const PopupMenuItem(value: 'remove', child: Text('حذف الشعار')),
                    ],
                  ),
                  onTap: () => _pickInstituteLogo(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading:
                      const Icon(Icons.layers_outlined, color: AppColors.violet),
                  title: const Text('الدفعات'),
                  subtitle: Text(app.currentCohort?.name ?? ''),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => showCohortSheet(context),
                ),
              ],
            ),
          ),
          const SectionTitle('بيانات المستندات والشهادات'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              ListTile(leading: const Icon(Icons.workspace_premium_outlined), title: const Text('اسم الدبلوم'), subtitle: Text(app.settings['diploma_name'] ?? 'Computer Diploma - Application Programs'), onTap: () => _editDocumentSetting(context, 'diploma_name', 'اسم الدبلوم', 'اسم الدبلوم في الشهادة', 'Computer Diploma - Application Programs')),
              const Divider(height: 1),
              ListTile(leading: const Icon(Icons.translate), title: const Text('اسم الدبلوم بالعربية'), subtitle: Text(app.settings['diploma_name_ar'] ?? 'دبلوم حاسوب - برامج تطبيقية'), onTap: () => _editDocumentSetting(context, 'diploma_name_ar', 'اسم الدبلوم بالعربية', 'يظهر في سطر «قد أكمل بنجاح» بالشهادة', 'دبلوم حاسوب - برامج تطبيقية')),
              const Divider(height: 1),
              ListTile(leading: const Icon(Icons.language), title: const Text('اسم المعهد بالإنجليزية'), subtitle: Text(app.settings['institute_en'] ?? 'Smart Skills Institute For Trining and Qualification'), onTap: () => _editDocumentSetting(context, 'institute_en', 'اسم المعهد بالإنجليزية', 'يظهر في ترويسة الشهادة', 'Smart Skills Institute For Trining and Qualification')),
              const Divider(height: 1),
              ListTile(leading: const Icon(Icons.verified_outlined), title: const Text('سطر الترخيص'), subtitle: Text(app.settings['license_text'] ?? 'مرخص من وزارة التربية والتعليم والبحث العلمي برقم ( غ غ .. 47 - 22 - 0 )'), onTap: () => _editDocumentSetting(context, 'license_text', 'سطر الترخيص', 'يظهر أسفل الشهادة', 'مرخص من وزارة التربية والتعليم والبحث العلمي برقم ( غ غ .. 47 - 22 - 0 )')),
              ListTile(leading: const Icon(Icons.schedule_outlined), title: const Text('ساعات الدراسة اليومية'), subtitle: Text('${fmtHpd(app.hoursPerDay)} يومياً — الجمعة عطلة (يُحسب منها عدد المحاضرات وتاريخ النهاية)'), onTap: () async { final v = await askText(context, title: 'ساعات الدراسة اليومية', label: 'عدد الساعات في اليوم', initial: app.hoursPerDay.toString().replaceAll(RegExp(r'\.0$'), '')); if (v == null) return; final n = double.tryParse(toWesternDigits(v.trim())); if (n == null || n <= 0 || n > 12) { if (context.mounted) showSnack(context, 'أدخل رقماً صحيحاً (مثل 2 أو 1.5)'); return; } await app.setHoursPerDay(n); }),
              ListTile(leading: const Icon(Icons.message_outlined), title: const Text('قالب رسالة الدفع للطالب'), subtitle: Text(app.settings['pay_message'] ?? defaultPayMessage, maxLines: 3, overflow: TextOverflow.ellipsis), onTap: () => _editDocumentSetting(context, 'pay_message', 'قالب رسالة الدفع', 'المتغيرات: {الاسم} {المبلغ} {العملة} {البيان} {السند} {التاريخ} {المدفوع} {المستحق} {المتبقي} {الحالة} {المعهد} — واكتب \\n لسطر جديد', defaultPayMessage)),
              ListTile(leading: const Icon(Icons.payments_outlined), title: const Text('عملة الرسوم'), subtitle: Text(app.settings['currency'] ?? 'ريال يمني'), onTap: () => _editDocumentSetting(context, 'currency', 'عملة الرسوم', 'مثال: ريال يمني', 'ريال يمني')),
              const Divider(height: 1),
              ListTile(leading: const Icon(Icons.badge_outlined), title: const Text('اسم المسجل'), subtitle: Text(app.settings['registrar_name'] ?? 'أ/ متعبة محمد فارع'), onTap: () => _editDocumentSetting(context, 'registrar_name', 'اسم المسجل', 'الاسم الذي يظهر في الشهادة والكشف', 'أ/ متعبة محمد فارع')),
              const Divider(height: 1),
              ListTile(leading: const Icon(Icons.computer_outlined), title: const Text('اسم المدرب'), subtitle: Text(app.settings['trainer_name'] ?? 'م/ أسامة محمد رامي'), onTap: () => _editDocumentSetting(context, 'trainer_name', 'اسم المدرب', 'الاسم الذي يظهر في الشهادة والكشف', 'م/ أسامة محمد رامي')),
              const Divider(height: 1),
              ListTile(leading: const Icon(Icons.apartment_outlined), title: const Text('اسم مدير المعهد'), subtitle: Text(app.settings['director_name'] ?? 'أ/ نبيل عبدالرزاق القنبولي'), onTap: () => _editDocumentSetting(context, 'director_name', 'اسم مدير المعهد', 'الاسم الذي يظهر في الشهادة والكشف', 'أ/ نبيل عبدالرزاق القنبولي')),
              const Divider(height: 1),
              ListTile(leading: const Icon(Icons.confirmation_number_outlined), title: const Text('بادئة أرقام الشهادات'), subtitle: Text(app.settings['certificate_prefix'] ?? 'تُنشأ تلقائياً من الدفعة ورقم الطالب'), onTap: () => _editDocumentSetting(context, 'certificate_prefix', 'بادئة أرقام الشهادات', 'بادئة رقم الشهادة', '')),
            ]),
          ),
          const SectionTitle('ترويسة ورقة الاختبار'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              ListTile(leading: const Icon(Icons.account_balance_outlined), title: const Text('الجهة في الترويسة'), subtitle: Text((app.settings['exam_entity'] ?? '').isEmpty ? app.instituteName : app.settings['exam_entity']!), onTap: () => _editDocumentSetting(context, 'exam_entity', 'الجهة في الترويسة', 'مثال: مركز تنمية المجتمع والتعليم (فارغ = اسم المعهد)', '')),
              const Divider(height: 1),
              ListTile(leading: const Icon(Icons.location_city_outlined), title: const Text('المدينة'), subtitle: Text(app.settings['exam_city'] ?? 'زبيد'), onTap: () => _editDocumentSetting(context, 'exam_city', 'المدينة', 'تظهر تحت الجهة في الترويسة', 'زبيد')),
              const Divider(height: 1),
              ListTile(leading: const Icon(Icons.school_outlined), title: const Text('القسم الافتراضي'), subtitle: Text((app.settings['exam_department'] ?? '').isEmpty ? 'من بيانات الدفعة' : app.settings['exam_department']!), onTap: () => _editDocumentSetting(context, 'exam_department', 'القسم الافتراضي', 'يُستخدم إن لم يكن للدفعة قسم (مثال: التمريض)', '')),
              const Divider(height: 1),
              ListTile(leading: const Icon(Icons.stairs_outlined), title: const Text('المستوى'), subtitle: Text((app.settings['exam_level'] ?? '').isEmpty ? 'يُترك فارغاً في الورقة' : app.settings['exam_level']!), onTap: () => _editDocumentSetting(context, 'exam_level', 'المستوى', 'مثال: الثاني', '')),
              const Divider(height: 1),
              ListTile(leading: const Icon(Icons.event_note_outlined), title: const Text('الفصل الدراسي'), subtitle: Text(app.settings['exam_term'] ?? 'الفصل الدراسي الأول ١٤٤٨هـ'), onTap: () => _editDocumentSetting(context, 'exam_term', 'الفصل الدراسي', 'يظهر في عنوان «امتحان نهائي لل...» (فارغ = عنوان الاختبار فقط)', 'الفصل الدراسي الأول ١٤٤٨هـ')),
            ]),
          ),
          const SectionTitle('المظهر'),
          AppCard(
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const <ButtonSegment<ThemeMode>>[
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.system,
                    icon: Icon(Icons.brightness_auto_outlined),
                    label: Text('تلقائي'),
                  ),
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode_outlined),
                    label: Text('فاتح'),
                  ),
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode_outlined),
                    label: Text('داكن'),
                  ),
                ],
                selected: <ThemeMode>{app.themeMode},
                onSelectionChanged: (s) => app.setThemeMode(s.first),
              ),
            ),
          ),
          const SectionTitle('الحماية'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: const Icon(Icons.lock_rounded,
                      color: AppColors.primary),
                  title: const Text('قفل التطبيق برقم سري'),
                  subtitle: Text(app.pinEnabled
                      ? 'مفعّل — يُطلب عند فتح التطبيق وبعد إخفائه'
                      : 'غير مفعّل — عيّن رقماً سرياً من 4 إلى 6 أرقام'),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) => v == 'remove'
                        ? removePinFlow(context)
                        : setupOrChangePin(context),
                    itemBuilder: (_) => <PopupMenuEntry<String>>[
                      PopupMenuItem(
                          value: 'set',
                          child: Text(app.pinEnabled
                              ? 'تغيير الرقم السري'
                              : 'تعيين رقم سري')),
                      if (app.pinEnabled)
                        const PopupMenuItem(
                            value: 'remove', child: Text('إزالة الرقم السري')),
                    ],
                  ),
                  onTap: () => setupOrChangePin(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.visibility_rounded,
                      color: AppColors.cyan),
                  title: const Text('وضع عرض الطالب'),
                  subtitle: const Text(
                      'يخفي الرسوم والدرجات والاختبارات والإعدادات، والخروج منه بالرقم السري'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () async {
                    if (!app.pinEnabled) {
                      showSnack(context,
                          'عيّن رقماً سرياً أولاً حتى لا يخرج الطالب من الوضع بنفسه');
                      return;
                    }
                    final ok = await confirmDialog(context,
                        title: 'وضع عرض الطالب',
                        message:
                            'ستُخفى الرسوم والدرجات والاختبارات والإعدادات حتى تخرج بالرقم السري. متابعة؟',
                        confirmText: 'تفعيل');
                    if (!ok || !context.mounted) return;
                    app.enterStudentMode();
                    Navigator.of(context).popUntil((r) => r.isFirst);
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.history_rounded,
                      color: AppColors.violet),
                  title: const Text('سجل التعديلات'),
                  subtitle:
                      const Text('تعديلات الدرجات والرسوم والدفعات: قبل وبعد والتاريخ'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.of(context).push(AppRoute<void>(
                      builder: (_) => const AuditLogScreen())),
                ),
              ],
            ),
          ),
          const SectionTitle('النسخ الاحتياطي'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  secondary: const Icon(Icons.backup_rounded,
                      color: AppColors.green),
                  title: const Text('نسخ احتياطي تلقائي دوري'),
                  subtitle: Text(
                      'كل ${backupIntervalDays(app.settings)} أيام داخل التطبيق (آخر 5 نسخ)${app.lastBackup == null ? ' — لا نسخة بعد' : ' — آخر نسخة: ${fmtDate(app.lastBackup!.toIso8601String())}'}${app.autoBackupError == null ? '' : '\nتعذّر النسخ التلقائي الأخير: ${app.autoBackupError}'}'),
                  value: autoBackupEnabled(app.settings),
                  onChanged: (v) async {
                    await app.setSettingValue(
                        'backup_auto_enabled', v ? '1' : '0');
                    if (v) await app.maybeAutoBackup();
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.schedule_rounded,
                      color: AppColors.green),
                  title: const Text('فترة النسخ التلقائي'),
                  subtitle:
                      Text('كل ${backupIntervalDays(app.settings)} أيام، مع تذكير عند التأخر'),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () async {
                    final v = await askText(context,
                        title: 'فترة النسخ التلقائي',
                        label: 'كل كم يوم؟ (1–90)',
                        initial: '${backupIntervalDays(app.settings)}');
                    if (v == null) return;
                    final n = int.tryParse(toWesternDigits(v.trim()));
                    if (n == null || n < 1 || n > 90) {
                      if (context.mounted) {
                        showSnack(context, 'أدخل عدداً بين 1 و90');
                      }
                      return;
                    }
                    await app.setSettingValue('backup_interval_days', '$n');
                    await app.maybeAutoBackup();
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.sync_alt_rounded,
                      color: AppColors.green),
                  title: const Text('مزامنة بين الجوال والكمبيوتر'),
                  subtitle: const Text('بباركود عبر الواي فاي — بدون إنترنت'),
                  onTap: () => Navigator.of(context).push(AppRoute<void>(
                      builder: (_) => const SyncScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.upload_file_outlined,
                      color: AppColors.green),
                  title: const Text('تصدير نسخة احتياطية'),
                  subtitle: const Text('ملف JSON يحوي كل بياناتك، أرسله لنفسك أو احفظه'),
                  onTap: () => _export(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.download_outlined,
                      color: AppColors.amber),
                  title: const Text('استعادة نسخة احتياطية'),
                  subtitle: const Text('يستبدل البيانات الحالية بمحتوى الملف'),
                  onTap: () => _import(context),
                ),
              ],
            ),
          ),
          const SectionTitle('المبرمج'),
          AppCard(
            child: Column(
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset('assets/dev/dev_logo.jpg',
                      height: 150, fit: BoxFit.contain),
                ),
                const SizedBox(height: 8),
                const Text('أحمد داود طه شريف',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                ListTile(
                  leading: const Icon(Icons.email_outlined),
                  title: const Text('ahmadalshareef102@gmail.com',
                      textDirection: TextDirection.ltr),
                  subtitle: const Text('اضغط للنسخ'),
                  onTap: () async {
                    await Clipboard.setData(const ClipboardData(
                        text: 'ahmadalshareef102@gmail.com'));
                    if (context.mounted) showSnack(context, 'تم نسخ البريد');
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.phone_outlined),
                  title: const Text('771274134',
                      textDirection: TextDirection.ltr),
                  subtitle: const Text('اضغط للنسخ'),
                  onTap: () async {
                    await Clipboard.setData(
                        const ClipboardData(text: '771274134'));
                    if (context.mounted) showSnack(context, 'تم نسخ الرقم');
                  },
                ),
              ],
            ),
          ),
          const SectionTitle('حول التطبيق'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('مساعد مدرس الدورات والدبلومات',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                  'الإصدار 1.7.0 — المرحلة 12: حماية البيانات (قفل برقم سري، نسخ تلقائي، سجل تعديلات) وكشوفات PDF من اليمين لليسار.\nالبيانات محفوظة على جوالك فقط ولا تحتاج إنترنت.',
                  style: TextStyle(color: cs.onSurfaceVariant, height: 1.6),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
