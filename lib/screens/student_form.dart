import '../core/platform.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/utils.dart';
import '../core/widgets.dart';

Future<void> showStudentForm(BuildContext context, {Student? student}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => StudentFormSheet(student: student),
  );
}

class StudentFormSheet extends StatefulWidget {
  final Student? student;
  const StudentFormSheet({super.key, this.student});

  @override
  State<StudentFormSheet> createState() => _StudentFormSheetState();
}

class _StudentFormSheetState extends State<StudentFormSheet> {
  late final TextEditingController _name;
  late final TextEditingController _number;
  late final TextEditingController _phone;
  late final TextEditingController _notes;
  late final TextEditingController _nameEn;
  late final TextEditingController _birthPlace;
  late final TextEditingController _birthPlaceEn;
  late final TextEditingController _birthDate;
  late final TextEditingController _nationality;
  String _gender = 'm';
  String? _error;
  bool _saving = false;
  String? _photoPath;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    final s = widget.student;
    _name = TextEditingController(text: s?.name ?? '');
    _number = TextEditingController(
        text: s == null ? '${app.nextStudentNumber}' : '${s.number}');
    _phone = TextEditingController(text: s?.phone ?? '');
    _notes = TextEditingController(text: s?.notes ?? '');
    _nameEn = TextEditingController(text: s?.nameEn ?? '');
    _birthPlace = TextEditingController(text: s?.birthPlace ?? '');
    _birthPlaceEn = TextEditingController(text: s?.birthPlaceEn ?? '');
    _birthDate = TextEditingController(text: s?.birthDate ?? '');
    _nationality = TextEditingController(text: s?.nationality ?? 'يمني');
    _gender = s?.gender ?? 'm';
    _photoPath = s?.photoPath;
  }

  @override
  void dispose() {
    _name.dispose();
    _number.dispose();
    _phone.dispose();
    _notes.dispose();
    _nameEn.dispose();
    _birthPlace.dispose();
    _birthPlaceEn.dispose();
    _birthDate.dispose();
    _nationality.dispose();
    super.dispose();
  }

  /// يوحّد صيغة تاريخ الميلاد إلى yyyy-MM-dd إن أمكن، وإلا يبقى النص كما كُتب.
  String _normBirth(String raw) {
    final t = toWesternDigits(raw.trim());
    final a = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$').firstMatch(t);
    if (a != null) {
      return '${a.group(1)}-${a.group(2)!.padLeft(2, '0')}-${a.group(3)!.padLeft(2, '0')}';
    }
    final b = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$').firstMatch(t);
    if (b != null) {
      return '${b.group(3)}-${b.group(2)!.padLeft(2, '0')}-${b.group(1)!.padLeft(2, '0')}';
    }
    return t;
  }


  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(
        source: source, imageQuality: 82, maxWidth: 1200, maxHeight: 1200);
      if (picked == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final photos = Directory(p.join(dir.path, 'student_photos'));
      if (!await photos.exists()) await photos.create(recursive: true);
      final ext = p.extension(picked.path).isEmpty ? '.jpg' : p.extension(picked.path);
      final target = p.join(photos.path,
          'student_${widget.student?.id ?? DateTime.now().microsecondsSinceEpoch}$ext');
      await File(picked.path).copy(target);
      if (mounted) setState(() => _photoPath = target);
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر اختيار الصورة: $e');
    }
  }

  Future<void> _photoMenu() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('اختيار من المعرض'), onTap: () => Navigator.pop(ctx, 'gallery')),
        if (!isDesktop) ListTile(leading: const Icon(Icons.camera_alt_outlined), title: const Text('التقاط صورة بالكاميرا'), onTap: () => Navigator.pop(ctx, 'camera')),
        if (_photoPath != null) ListTile(leading: const Icon(Icons.delete_outline, color: Colors.red), title: const Text('حذف الصورة'), onTap: () => Navigator.pop(ctx, 'remove')),
      ])),
    );
    if (choice == 'gallery') await _pickPhoto(ImageSource.gallery);
    if (choice == 'camera') await _pickPhoto(ImageSource.camera);
    if (choice == 'remove' && mounted) setState(() => _photoPath = null);
  }

  Future<void> _save() async {
    final app = AppScope.read(context);
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'اكتب اسم الطالب');
      return;
    }
    final number = int.tryParse(toWesternDigits(_number.text.trim()));
    if (number == null || number <= 0) {
      setState(() => _error = 'رقم الطالب يجب أن يكون رقماً صحيحاً أكبر من صفر');
      return;
    }
    if (app.numberTaken(number, exceptId: widget.student?.id)) {
      setState(() => _error = 'رقم الطالب مستخدم لطالب آخر في هذه الدفعة');
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await app.saveStudent(Student(
        id: widget.student?.id,
        cohortId: app.cohortId!,
        number: number,
        name: name,
        phone: toWesternDigits(_phone.text.trim()),
        notes: _notes.text.trim(),
        photoPath: _photoPath,
        nameEn: _nameEn.text.trim(),
        birthPlace: _birthPlace.text.trim(),
        birthPlaceEn: _birthPlaceEn.text.trim(),
        birthDate: _normBirth(_birthDate.text),
        nationality: _nationality.text.trim().isEmpty ? 'يمني' : _nationality.text.trim(),
        gender: _gender,
      ));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'تعذّر الحفظ: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.student != null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                isEdit ? 'تعديل بيانات الطالب' : 'إضافة طالب',
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              Center(
                child: Column(children: [
                  InkWell(
                    onTap: _photoMenu,
                    borderRadius: BorderRadius.circular(60),
                    child: CircleAvatar(
                      radius: 48,
                      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                      backgroundImage: _photoPath != null && File(_photoPath!).existsSync()
                          ? FileImage(File(_photoPath!)) : null,
                      child: _photoPath == null || !File(_photoPath!).existsSync()
                          ? const Icon(Icons.add_a_photo_outlined, size: 30) : null,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextButton.icon(onPressed: _photoMenu,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: Text(_photoPath == null ? 'إضافة صورة الطالب' : 'تغيير صورة الطالب')),
                ]),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _name,
                textInputAction: TextInputAction.next,
                decoration:
                    fieldDecoration('الاسم الكامل', icon: Icons.person_outline),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _number,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.next,
                      decoration:
                          fieldDecoration('رقم الطالب', icon: Icons.tag),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      decoration: fieldDecoration('رقم الهاتف',
                          icon: Icons.phone_outlined),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameEn,
                textDirection: TextDirection.ltr,
                textInputAction: TextInputAction.next,
                decoration: fieldDecoration('الاسم بالإنجليزية (للشهادة)',
                    icon: Icons.translate),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _birthPlace,
                      textInputAction: TextInputAction.next,
                      decoration: fieldDecoration('مكان الميلاد',
                          icon: Icons.place_outlined),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _birthPlaceEn,
                      textDirection: TextDirection.ltr,
                      textInputAction: TextInputAction.next,
                      decoration: fieldDecoration('Birthplace (EN)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _birthDate,
                      keyboardType: TextInputType.datetime,
                      textInputAction: TextInputAction.next,
                      decoration: fieldDecoration('تاريخ الميلاد',
                          hint: '2008-05-01', icon: Icons.cake_outlined),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _nationality,
                      textInputAction: TextInputAction.next,
                      decoration: fieldDecoration('الجنسية',
                          icon: Icons.flag_outlined),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const <ButtonSegment<String>>[
                  ButtonSegment(value: 'm', label: Text('طالب (ذكر)')),
                  ButtonSegment(value: 'f', label: Text('طالبة (أنثى)')),
                ],
                selected: <String>{_gender},
                onSelectionChanged: (v) => setState(() => _gender = v.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                maxLines: 2,
                decoration:
                    fieldDecoration('ملاحظات', icon: Icons.notes_outlined),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 10),
                Text(_error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.check),
                label: Text(isEdit ? 'حفظ التعديلات' : 'إضافة الطالب'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// استيراد قائمة أسماء بلصقها دفعة واحدة.
Future<void> showBulkImport(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _BulkImportSheet(),
  );
}

class _BulkImportSheet extends StatefulWidget {
  const _BulkImportSheet();

  @override
  State<_BulkImportSheet> createState() => _BulkImportSheetState();
}

class _BulkImportSheetState extends State<_BulkImportSheet> {
  final TextEditingController _c = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    final app = AppScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final n = await app.importNames(_c.text);
      if (!mounted) return;
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(
        content: Text(n == 0 ? 'لم يتم العثور على أسماء' : 'تمت إضافة $n طالب'),
        behavior: SnackBarBehavior.floating,
      ));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, 'تعذّر الاستيراد: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text(
                'استيراد قائمة طلاب',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                'الصق الأسماء، كل اسم في سطر. ويمكن كتابة رقم الهاتف بعد الاسم وبينهما فاصلة.',
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _c,
                minLines: 6,
                maxLines: 10,
                decoration: fieldDecoration('قائمة الأسماء',
                    hint: 'أحمد محمد، 777123456\nعلي حسن'),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _busy ? null : _import,
                icon: const Icon(Icons.group_add_outlined),
                label: const Text('استيراد الأسماء'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
