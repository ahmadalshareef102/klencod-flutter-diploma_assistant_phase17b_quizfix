import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/export_utils.dart';
import '../core/fees.dart';
import '../core/fees_pdf.dart';
import '../core/models.dart';
import '../core/notify.dart';
import '../core/platform.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';

double? _num(String s) =>
    double.tryParse(toWesternDigits(s.replaceAll(',', '').trim()));

/// حساب رسوم طالب واحد: الرسوم والخصم، الدفعات، وسندات القبض.
class StudentFeesScreen extends StatefulWidget {
  final Student student;
  const StudentFeesScreen({super.key, required this.student});

  @override
  State<StudentFeesScreen> createState() => _StudentFeesScreenState();
}

class _StudentFeesScreenState extends State<StudentFeesScreen> {
  FeeSummary? _fee;
  List<Payment> _payments = <Payment>[];
  bool _loading = true;
  bool _busy = false;

  Student get _s => widget.student;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final app = AppScope.read(context);
    final rows = await AppDb.instance.feeRows(app.cohortId!);
    final pays = await AppDb.instance.paymentsOf(_s.id!);
    if (!mounted) return;
    final sums = buildFeeSummaries(<Student>[_s], rows, app.cohortFee);
    setState(() {
      _fee = sums[_s.id!];
      _payments = pays.map(Payment.fromMap).toList();
      _loading = false;
    });
  }

  Future<void> _share(Uint8List bytes, String name, String title) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(title,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          ListTile(
            leading: const Icon(Icons.print_rounded),
            title: const Text('عرض وطباعة'),
            subtitle: const Text('معاينة ثم طباعة أو حفظ PDF'),
            onTap: () {
              Navigator.pop(ctx);
              printPdfBytes(bytes, name);
            },
          ),
          ListTile(
            leading: const Icon(Icons.share_rounded),
            title: const Text('مشاركة / حفظ الملف'),
            subtitle: const Text('واتساب أو أي تطبيق آخر'),
            onTap: () {
              Navigator.pop(ctx);
              shareBytes(bytes, name, 'application/pdf',
                  text: '$title — ${_s.name}');
            },
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  Future<void> _receipt(Payment p) async {
    final fee = _fee;
    setState(() => _busy = true);
    try {
      // المتبقي بعد هذه الدفعة = المستحق − مجموع الدفعات حتى هذا السند
      final upto = _payments
          .where((x) => x.id <= p.id)
          .fold<double>(0, (a, x) => a + x.amount);
      final bytes = await buildReceiptPdf(
        payment: p,
        studentName: _s.name,
        remainingAfter: fee == null || !fee.hasFee ? null : fee.due - upto,
      );
      if (!mounted) return;
      await _share(bytes, 'receipt_${p.receiptNo}.pdf', 'سند قبض رقم ${p.receiptNo}');
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر إنشاء السند: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  /// يرسل رسالة للطالب (واتساب أو نصية) بالمبلغ المدفوع/المتبقي.
  Future<void> _notify(Payment? p) async {
    final app = AppScope.read(context);
    final fee = _fee;
    if (fee == null) return;
    var phone = _s.phone.trim();
    if (phone.isEmpty) {
      final v = await askText(context,
          title: 'رقم هاتف ${_s.name}',
          label: 'رقم الواتساب أو الجوال (مثال: 777123456)');
      if (v == null) return;
      phone = v;
    }
    final msg = p == null
        ? buildReminderMessage(
            studentName: _s.name,
            institute: app.instituteName,
            currency: app.currency,
            fee: fee)
        : buildPaymentMessage(
            template: app.settings['pay_message'] ?? defaultPayMessage,
            studentName: _s.name,
            institute: app.instituteName,
            currency: app.currency,
            fee: fee,
            payment: p);
    if (!mounted) return;
    final ctrl = TextEditingController(text: msg);
    final how = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text('إرسال إشعار للطالب',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text('راجع النص وعدّله إن أردت، فلن يُرسل شيء إلا بضغطك.',
                  style: TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                maxLines: 8,
                minLines: 3,
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, 'wa'),
                icon: const Icon(Icons.chat_rounded),
                label: const Text('إرسال عبر واتساب'),
              ),
              if (!isDesktop)
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(ctx, 'sms'),
                  icon: const Icon(Icons.sms_outlined),
                  label: const Text('إرسال رسالة نصية'),
                ),
            ],
          ),
        ),
      ),
    );
    if (how == null) return;
    final text = ctrl.text.trim();
    if (text.isEmpty) return;
    final ok = how == 'wa' ? await openWhatsApp(phone, text) : await openSms(phone, text);
    if (!ok && mounted) showSnack(context, 'تعذّر فتح التطبيق');
  }

  Future<void> _statement() async {
    final app = AppScope.read(context);
    final fee = _fee;
    if (fee == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await buildStudentStatementPdf(
        institute: app.instituteName,
        studentName: _s.name,
        cohortName: app.currentCohort?.name ?? '',
        currency: app.currency,
        fee: fee,
        payments: _payments,
      );
      if (!mounted) return;
      await _share(bytes, 'statement_${_s.number}.pdf', 'كشف حساب ${_s.name}');
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر إنشاء الملف: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _editFee() async {
    final app = AppScope.read(context);
    final fee = _fee!;
    final feeC = TextEditingController(
        text: fee.ownFee == null ? '' : fmtMoney(fee.ownFee!).replaceAll(',', ''));
    final disC = TextEditingController(
        text: fee.discount > 0 ? fmtMoney(fee.discount).replaceAll(',', '') : '');
    final noteC = TextEditingController(text: fee.note);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('رسوم الطالب'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            TextField(
              controller: feeC,
              keyboardType: TextInputType.number,
              decoration: fieldDecoration(
                  'رسوم هذا الطالب (اتركه فارغاً = رسوم الدفعة ${fmtMoney(app.cohortFee)})'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: disC,
              keyboardType: TextInputType.number,
              decoration: fieldDecoration('خصم / منحة (${app.currency})'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: noteC,
              decoration: fieldDecoration('ملاحظة (سبب الخصم مثلاً)'),
            ),
          ]),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final f = feeC.text.trim().isEmpty ? null : _num(feeC.text);
    final d = disC.text.trim().isEmpty ? 0.0 : (_num(disC.text) ?? 0);
    await AppDb.instance.saveStudentFee(_s.id!, f, d < 0 ? 0 : d, noteC.text.trim());
    if (mounted) AppScope.read(context).bump(); // تحديث لوحة المتابعة
    await _load();
  }

  Future<void> _addPayment() async {
    final app = AppScope.read(context);
    final fee = _fee!;
    final amountC = TextEditingController(
        text: fee.hasFee && fee.remaining > 0
            ? fmtMoney(fee.remaining).replaceAll(',', '')
            : '');
    final fromC = TextEditingController(text: _s.name);
    final purposeC = TextEditingController(text: 'رسوم دراسية');
    var date = DateTime.now();
    var method = 'نقداً';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('تسجيل دفعة جديدة'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
              TextField(
                controller: amountC,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: fieldDecoration('المبلغ (${app.currency})'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (d != null) setD(() => date = d);
                },
                icon: const Icon(Icons.event),
                label: Text(fmtDate(isoDate(date))),
              ),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: const <ButtonSegment<String>>[
                  ButtonSegment(value: 'نقداً', label: Text('نقداً')),
                  ButtonSegment(value: 'شيك', label: Text('شيك')),
                  ButtonSegment(value: 'تحويل', label: Text('تحويل')),
                ],
                selected: <String>{method},
                onSelectionChanged: (v) => setD(() => method = v.first),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: fromC,
                decoration: fieldDecoration('استلمت من الأخ'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: purposeC,
                decoration: fieldDecoration('وذلك بمقابل'),
              ),
            ]),
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ وإصدار سند')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final amount = _num(amountC.text);
    if (amount == null || amount <= 0) {
      if (mounted) showSnack(context, 'أدخل مبلغاً صحيحاً');
      return;
    }
    await AppDb.instance.addPayment(
      studentId: _s.id!,
      amount: amount,
      currency: app.currency,
      date: isoDate(date),
      method: method,
      receivedFrom: fromC.text.trim(),
      purpose: purposeC.text.trim(),
    );
    if (mounted) AppScope.read(context).bump(); // تحديث لوحة المتابعة
    await _load();
    if (_payments.isNotEmpty && mounted) {
      // أحدث سند هو الأعلى رقماً
      final latest = _payments.reduce((a, b) => a.id > b.id ? a : b);
      await _receipt(latest);
      if (mounted) {
        final send = await confirmDialog(
          context,
          title: 'إشعار الطالب',
          message: 'هل تريد إرسال رسالة للطالب بالمبلغ المدفوع والمتبقي؟',
          confirmText: 'إرسال',
        );
        if (send) await _notify(latest);
      }
    }
  }

  Future<void> _paymentMenu(Payment p) async {
    final act = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          ListTile(
            leading: const Icon(Icons.receipt_long_rounded),
            title: const Text('طباعة / مشاركة سند القبض'),
            onTap: () => Navigator.pop(ctx, 'print'),
          ),
          ListTile(
            leading: const Icon(Icons.chat_rounded),
            title: const Text('إرسال رسالة للطالب (واتساب / نصية)'),
            onTap: () => Navigator.pop(ctx, 'notify'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: AppColors.red),
            title: const Text('حذف الدفعة', style: TextStyle(color: AppColors.red)),
            onTap: () => Navigator.pop(ctx, 'delete'),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (act == 'print') {
      await _receipt(p);
    } else if (act == 'notify') {
      await _notify(p);
    } else if (act == 'delete') {
      if (!mounted) return;
      final ok = await confirmDialog(
        context,
        title: 'حذف الدفعة',
        message: 'سيُحذف السند رقم ${p.receiptNo} (${fmtMoney(p.amount)}). لا يمكن التراجع.',
        confirmText: 'حذف',
        danger: true,
      );
      if (!ok) return;
      await AppDb.instance.deletePayment(p.id);
      if (mounted) AppScope.read(context).bump(); // تحديث لوحة المتابعة
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final fee = _fee;
    return Scaffold(
      appBar: AppBar(title: Text(_s.name, overflow: TextOverflow.ellipsis)),
      floatingActionButton: _loading
          ? null
          : FloatingActionButton.extended(
              onPressed: _addPayment,
              icon: const Icon(Icons.add),
              label: const Text('دفعة جديدة'),
            ),
      body: _loading || fee == null
          ? const Center(child: CircularProgressIndicator())
          : Stack(children: <Widget>[
              ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: <Widget>[
                  AppCard(
                    child: Column(children: <Widget>[
                      _line('إجمالي الرسوم', fmtMoney(fee.gross), app.currency),
                      if (fee.discount > 0)
                        _line('الخصم', '- ${fmtMoney(fee.discount)}', app.currency),
                      _line('المستحق', fmtMoney(fee.due), app.currency, bold: true),
                      _line('المدفوع', fmtMoney(fee.paid), app.currency,
                          color: AppColors.green),
                      const Divider(),
                      _line('المتبقي', fmtMoney(fee.remaining), app.currency,
                          bold: true,
                          color: fee.remaining > 0 ? AppColors.red : AppColors.green),
                      if (fee.note.isNotEmpty)
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text('ملاحظة: ${fee.note}',
                              style: const TextStyle(fontSize: 11)),
                        ),
                      if (!fee.hasFee)
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text(
                              'لم تُحدَّد رسوم لهذا الطالب أو للدفعة بعد. اضغط «تعديل الرسوم».',
                              style: TextStyle(fontSize: 12)),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  Row(children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _editFee,
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('تعديل الرسوم'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _statement,
                        icon: const Icon(Icons.picture_as_pdf_rounded),
                        label: const Text('كشف حساب'),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => _notify(null),
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: const Text('تذكير بالمتبقي (واتساب / نصية)'),
                  ),
                  const SectionTitle('الدفعات المستلمة'),
                  if (_payments.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('لا توجد دفعات بعد.'),
                    ),
                  for (final p in _payments)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AppCard(
                        onTap: () => _paymentMenu(p),
                        child: Row(children: <Widget>[
                          CircleAvatar(
                            radius: 18,
                            child: Text('${p.receiptNo}',
                                style: const TextStyle(fontSize: 11)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text('${fmtMoney(p.amount)} ${p.currency}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                Text(
                                    '${fmtDate(p.date)} · ${p.method}${p.purpose.isEmpty ? '' : ' · ${p.purpose}'}',
                                    style: const TextStyle(fontSize: 11)),
                              ],
                            ),
                          ),
                          const Icon(Icons.receipt_long_rounded),
                        ]),
                      ),
                    ),
                ],
              ),
              if (_busy)
                Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black26,
                    child: const Center(child: CircularProgressIndicator()),
                  ),
                ),
            ]),
    );
  }

  Widget _line(String label, String value, String cur,
      {bool bold = false, Color? color}) {
    final st = TextStyle(
        fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
        fontSize: bold ? 16 : 14,
        color: color);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: <Widget>[
        Text(label, style: st),
        const Spacer(),
        Text('$value $cur', style: st),
      ]),
    );
  }
}
