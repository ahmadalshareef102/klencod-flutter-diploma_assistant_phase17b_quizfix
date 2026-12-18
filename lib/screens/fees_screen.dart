import 'package:flutter/material.dart';

import '../core/adaptive.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/export_utils.dart';
import '../core/fees.dart';
import '../core/fees_pdf.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';
import 'student_fees_screen.dart';

/// الرسوم الدراسية لجميع طلاب الدفعة الحالية.
class FeesScreen extends StatefulWidget {
  const FeesScreen({super.key});

  @override
  State<FeesScreen> createState() => _FeesScreenState();
}

class _FeesScreenState extends State<FeesScreen> {
  Map<int, FeeSummary> _fees = <int, FeeSummary>{};
  bool _loading = true;
  String _filter = 'all'; // all | debt | paid
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final app = AppScope.read(context);
    final id = app.cohortId;
    if (id == null) {
      setState(() => _loading = false);
      return;
    }
    final rows = await AppDb.instance.feeRows(id);
    if (!mounted) return;
    setState(() {
      _fees = buildFeeSummaries(app.students, rows, app.cohortFee);
      _loading = false;
    });
  }

  Future<void> _editCohortFee() async {
    final app = AppScope.read(context);
    final v = await askText(
      context,
      title: 'رسوم الدراسة للدفعة',
      label: 'المبلغ الافتراضي لكل طالب (${app.currency})',
      initial: app.cohortFee > 0 ? fmtMoney(app.cohortFee).replaceAll(',', '') : '',
    );
    if (v == null) return;
    final n = double.tryParse(toWesternDigits(v.replaceAll(',', '').trim()));
    if (n == null || n < 0) {
      if (mounted) showSnack(context, 'أدخل مبلغاً صحيحاً');
      return;
    }
    await app.setCohortFee(n);
    await _load();
  }

  List<FeeSheetRow> _sheetRows(AppState app) => <FeeSheetRow>[
        for (final s in app.students)
          if (_fees[s.id] != null) FeeSheetRow(s.number, s.name, _fees[s.id]!),
      ];

  Future<void> _report({required bool debtors}) async {
    final app = AppScope.read(context);
    setState(() => _busy = true);
    try {
      final bytes = await buildCohortFeesPdf(
        institute: app.instituteName,
        cohortName: app.currentCohort?.name ?? '',
        currency: app.currency,
        rows: _sheetRows(app),
        debtorsOnly: debtors,
      );
      if (!mounted) return;
      final name = debtors ? 'debtors.pdf' : 'fees.pdf';
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            ListTile(
              leading: const Icon(Icons.print_rounded),
              title: const Text('عرض وطباعة'),
              onTap: () {
                Navigator.pop(ctx);
                printPdfBytes(bytes, name);
              },
            ),
            ListTile(
              leading: const Icon(Icons.share_rounded),
              title: const Text('مشاركة / حفظ الملف'),
              onTap: () {
                Navigator.pop(ctx);
                shareBytes(bytes, name, 'application/pdf');
              },
            ),
            const SizedBox(height: 8),
          ]),
        ),
      );
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر إنشاء الملف: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (app.studentMode) {
      return const Scaffold(
          body: EmptyState(
              icon: Icons.visibility_off_rounded,
              title: 'الرسوم مخفية',
              message: 'اخرج من وضع عرض الطالب بالرقم السري لعرض الرسوم.'));
    }
    final students = app.students.where((s) {
      final f = _fees[s.id];
      if (f == null) return _filter == 'all';
      switch (_filter) {
        case 'debt':
          return f.hasFee && f.remaining > 0;
        case 'paid':
          return f.settled;
        default:
          return true;
      }
    }).toList();

    var due = 0.0, paid = 0.0, rest = 0.0;
    for (final f in _fees.values) {
      due += f.due;
      paid += f.paid;
      if (f.hasFee) rest += f.remaining;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('الرسوم والمحاسبة'),
        actions: <Widget>[
          PopupMenuButton<String>(
            icon: const Icon(Icons.picture_as_pdf_rounded),
            tooltip: 'كشوف PDF',
            onSelected: (v) => _report(debtors: v == 'debt'),
            itemBuilder: (_) => const <PopupMenuEntry<String>>[
              PopupMenuItem(value: 'all', child: Text('كشف رسوم الدفعة')),
              PopupMenuItem(value: 'debt', child: Text('كشف المتأخرين عن السداد')),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: <Widget>[
                ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: <Widget>[
                    AppCard(
                      onTap: _editCohortFee,
                      child: Row(children: <Widget>[
                        const Icon(Icons.edit_note_rounded),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            app.cohortFee > 0
                                ? 'رسوم الدفعة: ${fmtMoney(app.cohortFee)} ${app.currency} (اضغط للتعديل)'
                                : 'حدّد رسوم الدراسة للدفعة (اضغط هنا)',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 10),
                    Row(children: <Widget>[
                      Expanded(child: _sum('المستحق', due, AppColors.primary)),
                      const SizedBox(width: 8),
                      Expanded(child: _sum('المحصَّل', paid, AppColors.green)),
                      const SizedBox(width: 8),
                      Expanded(child: _sum('المتبقي', rest, AppColors.red)),
                    ]),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, children: <Widget>[
                      for (final e in const <(String, String)>[
                        ('all', 'الكل'),
                        ('debt', 'عليهم متبقٍ'),
                        ('paid', 'مسدّدون'),
                      ])
                        ChoiceChip(
                          label: Text(e.$2),
                          selected: _filter == e.$1,
                          onSelected: (_) => setState(() => _filter = e.$1),
                        ),
                    ]),
                    const SizedBox(height: 8),
                    if (app.students.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('لا يوجد طلاب في هذه الدفعة.'),
                      ),
                    for (final s in students) _row(app, s),
                  ],
                ),
                if (_busy)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black26,
                      child: const Center(child: CircularProgressIndicator()),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _sum(String label, double v, Color color) => AppCard(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Column(children: <Widget>[
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(fmtMoney(v),
                style: TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w800, color: color)),
          ),
          Text(label, style: const TextStyle(fontSize: 11)),
        ]),
      );

  Widget _row(AppState app, Student s) {
    final f = _fees[s.id];
    final Color c;
    final String tag;
    if (f == null || !f.hasFee) {
      c = Colors.grey;
      tag = 'بلا رسوم';
    } else if (f.settled) {
      c = AppColors.green;
      tag = 'مسدَّد';
    } else if (f.paid > 0) {
      c = AppColors.amber;
      tag = 'متبقي ${fmtMoney(f.remaining)}';
    } else {
      c = AppColors.red;
      tag = 'متبقي ${fmtMoney(f.remaining)}';
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        onTap: () async {
          await Navigator.push<void>(
            context,
            AppRoute<void>(
                builder: (_) => StudentFeesScreen(student: s)),
          );
          await _load();
        },
        child: Row(children: <Widget>[
          CircleAvatar(
            radius: 16,
            child: Text('${s.number}', style: const TextStyle(fontSize: 12)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(s.name,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                if (f != null && f.hasFee)
                  Text(
                      'المستحق ${fmtMoney(f.due)} · المدفوع ${fmtMoney(f.paid)}',
                      style: const TextStyle(fontSize: 11)),
              ],
            ),
          ),
          Pill(tag, color: c),
        ]),
      ),
    );
  }
}
