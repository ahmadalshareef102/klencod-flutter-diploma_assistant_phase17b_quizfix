import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/utils.dart';
import '../core/widgets.dart';

/// تسجيل طلاب موجودين في دفعات أخرى ضمن الدفعة الحالية بدون إعادة كتابة بياناتهم.
Future<void> showEnrollSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _EnrollSheet(),
  );
}

class _EnrollSheet extends StatefulWidget {
  const _EnrollSheet();

  @override
  State<_EnrollSheet> createState() => _EnrollSheetState();
}

class _EnrollSheetState extends State<_EnrollSheet> {
  List<MapEntry<Student, String>>? _all;
  final Set<int> _picked = <int>{};
  String _cohort = '';
  String _query = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final list = await AppScope.read(context).otherCohortStudents();
      if (mounted) setState(() => _all = list);
    });
  }

  List<MapEntry<Student, String>> get _visible {
    final q = toWesternDigits(_query.trim());
    return (_all ?? <MapEntry<Student, String>>[]).where((e) {
      if (_cohort.isNotEmpty && e.value != _cohort) return false;
      if (q.isEmpty) return true;
      return e.key.name.contains(q) || e.key.phone.contains(q);
    }).toList();
  }

  Future<void> _enroll() async {
    final app = AppScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    final chosen = (_all ?? <MapEntry<Student, String>>[])
        .where((e) => _picked.contains(e.key.id))
        .map((e) => e.key)
        .toList();
    setState(() => _busy = true);
    try {
      final n = await app.enrollStudents(chosen);
      if (!mounted) return;
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(
        content: Text(n == 0
            ? 'كلهم مسجّلون في هذه الدفعة مسبقاً'
            : 'تم تسجيل $n طالب في هذه الدفعة'),
        behavior: SnackBarBehavior.floating,
      ));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, 'تعذّر التسجيل: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    final vis = _visible;
    final names = <String>{
      for (final e in all ?? <MapEntry<Student, String>>[]) e.value
    }.toList();
    final allChecked =
        vis.isNotEmpty && vis.every((e) => _picked.contains(e.key.id));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.85,
          child: all == null
              ? const Center(child: CircularProgressIndicator())
              : all.isEmpty
                  ? const Center(child: Text('لا يوجد طلاب في دفعات أخرى بعد'))
                  : Column(
                      children: <Widget>[
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 20),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text('إضافة طلاب من دفعة سابقة',
                                style: TextStyle(
                                    fontSize: 18, fontWeight: FontWeight.w800)),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: DropdownButtonFormField<String>(
                            value: _cohort,
                            decoration: fieldDecoration('الدفعة'),
                            items: <DropdownMenuItem<String>>[
                              const DropdownMenuItem<String>(
                                  value: '', child: Text('كل الدفعات')),
                              for (final n in names)
                                DropdownMenuItem<String>(
                                    value: n, child: Text(n)),
                            ],
                            onChanged: (v) => setState(() => _cohort = v ?? ''),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: TextField(
                            onChanged: (v) => setState(() => _query = v),
                            decoration: fieldDecoration('بحث بالاسم أو الهاتف',
                                icon: Icons.search),
                          ),
                        ),
                        CheckboxListTile(
                          value: allChecked,
                          onChanged: (v) => setState(() {
                            for (final e in vis) {
                              if (v == true) {
                                _picked.add(e.key.id!);
                              } else {
                                _picked.remove(e.key.id);
                              }
                            }
                          }),
                          title: Text('تحديد الكل (${vis.length})'),
                          controlAffinity: ListTileControlAffinity.leading,
                        ),
                        const Divider(height: 1),
                        Expanded(
                          child: ListView.builder(
                            itemCount: vis.length,
                            itemBuilder: (_, i) {
                              final e = vis[i];
                              return CheckboxListTile(
                                value: _picked.contains(e.key.id),
                                onChanged: (v) => setState(() {
                                  if (v == true) {
                                    _picked.add(e.key.id!);
                                  } else {
                                    _picked.remove(e.key.id);
                                  }
                                }),
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                title: Text(e.key.name),
                                subtitle: Text(e.value),
                              );
                            },
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed:
                                  _busy || _picked.isEmpty ? null : _enroll,
                              icon: const Icon(Icons.how_to_reg),
                              label: Text('تسجيل ${_picked.length} طالب'),
                            ),
                          ),
                        ),
                      ],
                    ),
        ),
      ),
    );
  }
}
