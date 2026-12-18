import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/widgets.dart';

/// اختيار قالب ثم اسم لدفعة/برنامج جديد.
Future<void> showNewCohortFlow(BuildContext context) async {
  final app = AppScope.read(context);
  final tpl = await showModalBottomSheet<ProgramTemplate>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final list = app.templates;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('اختر قالب البرنامج',
                    style:
                        TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              ),
              for (final t in list)
                ListTile(
                  leading: Icon(t.kind == 'course'
                      ? Icons.workspace_premium_outlined
                      : Icons.school_outlined),
                  title: Text(t.label),
                  subtitle: Text(
                      '${t.kind == 'course' ? 'شهادة دورة' : 'شهادة دبلوم'} · ${t.courses.length} مادة'),
                  trailing: t.builtin
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            await app.deleteTemplate(t.label);
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                        ),
                  onTap: () => Navigator.pop(ctx, t),
                ),
            ],
          ),
        ),
      );
    },
  );
  if (tpl == null || !context.mounted) return;
  final name = await askText(
    context,
    title: 'دفعة جديدة',
    label: 'اسم الدفعة',
    confirmText: 'إضافة',
  );
  if (name == null) return;
  await app.addCohort(name, tpl);
}

/// تعديل بيانات برنامج الدفعة الحالية (النوع، الاسم، القسم، توقيع الشهادة).
Future<void> showProgramEditor(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _ProgramEditor(),
  );
}

class _ProgramEditor extends StatefulWidget {
  const _ProgramEditor();
  @override
  State<_ProgramEditor> createState() => _ProgramEditorState();
}

class _ProgramEditorState extends State<_ProgramEditor> {
  late String _kind;
  late final TextEditingController _ar, _en, _dep, _sign, _trainer;

  @override
  void initState() {
    super.initState();
    final c = AppScope.read(context).currentCohort;
    _kind = c?.kind ?? 'diploma';
    _ar = TextEditingController(text: c?.programAr ?? '');
    _en = TextEditingController(text: c?.programEn ?? '');
    _dep = TextEditingController(text: c?.department ?? '');
    _sign = TextEditingController(text: c?.signTitle ?? '');
    _trainer = TextEditingController(text: c?.trainer ?? '');
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[_ar, _en, _dep, _sign, _trainer]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final app = AppScope.read(context);
    await app.updateProgram(
      kind: _kind,
      programAr: _ar.text.trim(),
      programEn: _en.text.trim(),
      department: _dep.text.trim(),
      signTitle: _sign.text.trim(),
      trainer: _trainer.text.trim(),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.read(context);
    final isCourse = _kind == 'course';
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text('بيانات البرنامج',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const <ButtonSegment<String>>[
                  ButtonSegment(value: 'diploma', label: Text('شهادة دبلوم')),
                  ButtonSegment(value: 'course', label: Text('شهادة دورة')),
                ],
                selected: <String>{_kind},
                onSelectionChanged: (v) => setState(() => _kind = v.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _ar,
                decoration: fieldDecoration(isCourse
                    ? 'اسم الدورة بالعربي (اختياري)'
                    : 'اسم الدبلوم بالعربي (مثال: دبلوم الحاسوب)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _en,
                textDirection: TextDirection.ltr,
                decoration: fieldDecoration(isCourse
                    ? 'اسم الدورة بالإنجليزي (اختياري)'
                    : 'اسم الدبلوم بالإنجليزي (Computer Diploma)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _dep,
                decoration: fieldDecoration('القسم / المجال (مثال: الحاسوب)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _sign,
                decoration: fieldDecoration(
                    'مسمى التوقيع الأوسط في الشهادة (مثال: قسم الحاسوب)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _trainer,
                decoration:
                    fieldDecoration('اسم المدرب لهذه الدفعة (يتجاوز الإعدادات)'),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.check),
                label: const Text('حفظ'),
              ),
              TextButton.icon(
                onPressed: () async {
                  final name = await askText(context,
                      title: 'حفظ كقالب',
                      label: 'اسم القالب',
                      initial: _ar.text.trim());
                  if (name == null) return;
                  await app.updateProgram(
                    kind: _kind,
                    programAr: _ar.text.trim(),
                    programEn: _en.text.trim(),
                    department: _dep.text.trim(),
                    signTitle: _sign.text.trim(),
                    trainer: _trainer.text.trim(),
                  );
                  await app.saveTemplate(name);
                  if (context.mounted) {
                    showSnack(context, 'تم حفظ القالب');
                    Navigator.pop(context);
                  }
                },
                icon: const Icon(Icons.bookmark_add_outlined),
                label: const Text('حفظ كقالب (مع المواد)'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
