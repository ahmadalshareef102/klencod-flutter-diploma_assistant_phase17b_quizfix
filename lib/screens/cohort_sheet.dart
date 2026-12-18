import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'program_sheet.dart';

/// شريحة اختيار الدفعة الحالية.
class CohortChip extends StatelessWidget {
  const CohortChip({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ActionChip(
      avatar: const Icon(Icons.layers_outlined, size: 18),
      label: Text(app.currentCohort?.name ?? 'الدفعة'),
      onPressed: () => showCohortSheet(context),
    );
  }
}

Future<void> showCohortSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _CohortSheet(),
  );
}

class _CohortSheet extends StatelessWidget {
  const _CohortSheet();

  Future<void> _add(BuildContext context) async {
    await showNewCohortFlow(context);
    if (context.mounted) Navigator.pop(context);
  }

  Future<void> _rename(BuildContext context, int id, String current) async {
    final app = AppScope.read(context);
    final name = await askText(
      context,
      title: 'تعديل اسم الدفعة',
      label: 'اسم الدفعة',
      initial: current,
    );
    if (name == null) return;
    await app.renameCohort(id, name);
  }

  Future<void> _delete(BuildContext context, int id, String name) async {
    final app = AppScope.read(context);
    if (app.cohorts.length <= 1) {
      showSnack(context, 'لا يمكن حذف الدفعة الوحيدة');
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'حذف الدفعة',
      message: 'سيتم حذف الدفعة «$name» مع طلابها ودوراتها وكل بياناتها. لا يمكن التراجع.',
      confirmText: 'حذف',
      danger: true,
    );
    if (!ok) return;
    await app.deleteCohort(id);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  'الدفعات',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: <Widget>[
                  for (final c in app.cohorts)
                    ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      leading: Icon(
                        c.id == app.cohortId
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        color: c.id == app.cohortId ? AppColors.primary : null,
                      ),
                      title: Text(c.name),
                      onTap: () async {
                        await app.selectCohort(c.id);
                        if (context.mounted) Navigator.pop(context);
                      },
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          IconButton(
                            tooltip: 'تعديل الاسم',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => _rename(context, c.id, c.name),
                          ),
                          IconButton(
                            tooltip: 'حذف',
                            icon: const Icon(Icons.delete_outline,
                                color: AppColors.red),
                            onPressed: () => _delete(context, c.id, c.name),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: () => _add(context),
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة دفعة جديدة'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => showProgramEditor(context),
                    icon: const Icon(Icons.tune),
                    label: const Text('بيانات برنامج الدفعة الحالية'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
