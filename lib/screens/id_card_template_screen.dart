import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/app_state.dart';
import '../core/export_utils.dart';
import '../core/id_card.dart';
import '../core/models.dart';
import '../core/student_card.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';

/// المرحلة 14: اختيار قالب بطاقة هوية الطالب (6 قوالب).
/// الضغط مرة للاختيار، والضغط مرة أخرى أو المطول للمعاينة،
/// ثم موافق للطباعة/المشاركة وإلغاء للرجوع. مخفية في وضع عرض الطالب.
class IdCardTemplateScreen extends StatefulWidget {
  /// طالب واحد، أو null لبطاقات الدفعة كلها.
  final Student? student;
  const IdCardTemplateScreen({super.key, this.student});

  @override
  State<IdCardTemplateScreen> createState() => _IdCardTemplateScreenState();
}

class _IdCardTemplateScreenState extends State<IdCardTemplateScreen> {
  int _selected = 1;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final saved =
        int.tryParse(AppScope.read(context).settings['id_card_template'] ?? '');
    if (saved != null && saved >= 1 && saved <= 6) _selected = saved;
  }

  Student get _previewStudent =>
      widget.student ??
      (AppScope.read(context).students.isNotEmpty
          ? AppScope.read(context).students.first
          : const Student(cohortId: 0, number: 1, name: 'اسم الطالب'));

  Future<Uint8List?> _bytesOf(String? path) async {
    if (path == null || path.isEmpty) return null;
    final f = File(path);
    if (!await f.exists()) return null;
    try {
      return await f.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  Future<IdCardData> _data(AppState app, Student s, Uint8List? logo) async =>
      IdCardData(
        institute: app.instituteName,
        logoBytes: logo,
        cohortName: app.currentCohort?.name ?? 'الدفعة',
        department: app.currentCohort?.department ?? '',
        student: s,
        photoBytes: await _bytesOf(s.photoPath),
      );

  Future<void> _confirm({required bool print}) async {
    final app = AppScope.read(context);
    if (app.studentMode || _busy) return;
    setState(() => _busy = true);
    try {
      await app.setSettingValue('id_card_template', '$_selected');
      final logo = await _bytesOf(app.instituteLogoPath);
      final single = widget.student;
      final Uint8List bytes;
      final String name;
      if (single != null) {
        bytes = await buildSingleIdCardPdf(
            _selected, await _data(app, single, logo));
        name = 'id_card_${single.number}_${fileStamp()}.pdf';
      } else {
        if (app.students.isEmpty) {
          if (mounted) showSnack(context, 'لا يوجد طلاب لعمل بطاقات لهم');
          return;
        }
        final cards = <IdCardData>[
          for (final s in app.students) await _data(app, s, logo),
        ];
        bytes = await buildCohortIdCardsPdf(
            _selected, cards, app.currentCohort?.name ?? 'الدفعة');
        name = 'id_cards_${fileStamp()}.pdf';
      }
      if (print) {
        await printPdfBytes(bytes, name);
      } else {
        await shareBytes(bytes, name, 'application/pdf',
            text: single != null
                ? 'بطاقة هوية ${single.name}'
                : 'بطاقات هوية ${app.currentCohort?.name ?? ''}');
      }
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر إنشاء البطاقة: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _preview(int template) {
    final app = AppScope.read(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('معاينة القالب $template', textAlign: TextAlign.center),
        content: IdCardPreview(
          template: template,
          institute: app.instituteName,
          cohortName: app.currentCohort?.name ?? 'الدفعة',
          department: app.currentCohort?.department ?? '',
          student: _previewStudent,
          logoPath: app.instituteLogoPath,
        ),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (app.studentMode) {
      return Scaffold(
        appBar: AppBar(title: const Text('بطاقة الهوية')),
        body: const EmptyState(
          icon: Icons.lock_rounded,
          title: 'مخفية في وضع عرض الطالب',
          message: 'اخرج من وضع عرض الطالب بالرقم السري لعرض البطاقات.',
        ),
      );
    }
    final single = widget.student;
    return Scaffold(
      appBar: AppBar(
          title: Text(single != null
              ? 'بطاقة هوية ${single.name}'
              : 'بطاقات هوية الدفعة')),
      body: Column(
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                'اختر قالب بطاقة الهوية\nاضغط مرة واحدة لاختيار قالب، واضغط مرة أخرى أو مطولاً للمعاينة.',
                style: TextStyle(fontSize: 13, height: 1.6),
              ),
            ),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 0.92,
              ),
              itemCount: 6,
              itemBuilder: (_, i) {
                final template = i + 1;
                final chosen = template == _selected;
                return GestureDetector(
                  onTap: () {
                    if (chosen) {
                      _preview(template);
                    } else {
                      setState(() => _selected = template);
                    }
                  },
                  onLongPress: () => _preview(template),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: chosen
                            ? AppColors.primary
                            : Theme.of(context).colorScheme.outlineVariant,
                        width: chosen ? 2.4 : 1,
                      ),
                    ),
                    child: Column(
                      children: <Widget>[
                        Expanded(
                          child: Center(
                            child: IdCardPreview(
                              template: template,
                              institute: app.instituteName,
                              cohortName:
                                  app.currentCohort?.name ?? 'الدفعة',
                              department:
                                  app.currentCohort?.department ?? '',
                              student: _previewStudent,
                              logoPath: app.instituteLogoPath,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            if (chosen)
                              const Icon(Icons.check_circle_rounded,
                                  size: 16, color: AppColors.primary),
                            if (chosen) const SizedBox(width: 4),
                            Text('قالب $template',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          _busy ? null : () => Navigator.pop(context),
                      child: const Text('إلغاء'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : () => _confirm(print: false),
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: const Text('مشاركة'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : () => _confirm(print: true),
                      icon: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.print_rounded, size: 18),
                      label: const Text('موافق — طباعة'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// معاينة بطاقة على الشاشة بأسلوب القالب نفسه في PDF.
class IdCardPreview extends StatelessWidget {
  final int template;
  final String institute;
  final String cohortName;
  final String department;
  final Student student;
  final String? logoPath;

  const IdCardPreview({
    super.key,
    required this.template,
    required this.institute,
    required this.cohortName,
    required this.department,
    required this.student,
    this.logoPath,
  });

  static const Color _navy = Color(0xFF1E3A5F);
  static const Color _blue = Color(0xFF2F5496);
  static const Color _red = Color(0xFFC00000);
  static const Color _orange = Color(0xFFF59E0B);
  static const Color _gold = Color(0xFFC99A2C);

  Widget _photo(double w, double h, {bool circle = false}) {
    final has = student.photoPath != null &&
        File(student.photoPath!).existsSync();
    final radius = circle ? w / 2 : 8.0;
    if (has) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.file(File(student.photoPath!),
            width: w, height: h, fit: BoxFit.cover),
      );
    }
    final initial = student.name.trim().isEmpty
        ? '؟'
        : String.fromCharCode(student.name.trim().runes.first);
    return Container(
      width: w,
      height: h,
      alignment: Alignment.center,
      decoration: BoxDecoration(
          color: const Color(0xFFE0E7FF),
          borderRadius: BorderRadius.circular(radius)),
      child: Text(initial,
          style: TextStyle(height: 1.25,
              fontSize: w * 0.42,
              fontWeight: FontWeight.w800,
              color: _blue)),
    );
  }

  Widget _qr(double size) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(6)),
        child: QrImageView(
            data: studentCardPayload(student),
            size: size,
            backgroundColor: Colors.white),
      );

  Widget _logo(double size) {
    final has = logoPath != null && File(logoPath!).existsSync();
    return has
        ? Image.file(File(logoPath!),
            width: size, height: size, fit: BoxFit.contain)
        : SizedBox(width: size, height: size);
  }

  List<Widget> _fields({double size = 12, Color color = Colors.black87}) =>
      <Widget>[
        Text('الرقم: ${student.number}', style: TextStyle(height: 1.25, fontSize: size, color: color)),
        Text('الدفعة: $cohortName',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(height: 1.25, fontSize: size, color: color)),
        if (department.trim().isNotEmpty)
          Text('القسم: $department',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(height: 1.25, fontSize: size, color: color)),
        if (student.phone.trim().isNotEmpty)
          Text('الهاتف: ${student.phone}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(height: 1.25, fontSize: size, color: color)),
      ];

  @override
  Widget build(BuildContext context) {
    final portrait = idTemplateIsPortrait(template);
    return AspectRatio(
      aspectRatio: portrait ? 53.98 / 85.6 : 85.6 / 53.98,
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: portrait ? 270 : 428,
          height: portrait ? 428 : 270,
          child: _card(),
        ),
      ),
    );
  }

  Widget _card() {
    switch (template) {
      case 2:
        return Container(
          decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: _gold, width: 2),
              borderRadius: BorderRadius.circular(16)),
          child: Row(children: <Widget>[
            Container(width: 10, color: _gold),
            Padding(
                padding: const EdgeInsets.all(14), child: _photo(104, 132)),
            Expanded(
                child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(institute,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(height: 1.25,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: _blue)),
                    const SizedBox(height: 6),
                    Text(student.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(height: 1.25,
                            fontSize: 21, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    ..._fields(size: 13),
                  ]),
            )),
            Padding(padding: const EdgeInsets.all(14), child: _qr(96)),
          ]),
        );
      case 3:
        return Container(
          decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: _red, width: 2),
              borderRadius: BorderRadius.circular(16)),
          child: Stack(children: <Widget>[
            Positioned(
                left: 0,
                bottom: 0,
                child: Container(
                    width: 120,
                    height: 64,
                    decoration: const BoxDecoration(
                        color: _red,
                        borderRadius: BorderRadius.only(
                            topRight: Radius.circular(60),
                            bottomLeft: Radius.circular(16))))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(children: <Widget>[
                      _logo(36),
                      const SizedBox(width: 8),
                      const Expanded(
                          child: Text('STUDENT CARD',
                              textDirection: TextDirection.ltr,
                              style: TextStyle(height: 1.25,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: _red))),
                      Flexible(
                          child: Text(institute,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(height: 1.25,
                                  fontSize: 12, color: Colors.grey))),
                    ]),
                    const SizedBox(height: 8),
                    Container(
                        color: _red,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 3),
                        child: Text(student.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(height: 1.25,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Colors.white))),
                    const SizedBox(height: 10),
                    Row(children: <Widget>[
                      _photo(86, 104),
                      const SizedBox(width: 14),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: _fields(size: 14))),
                      _qr(86),
                    ]),
                  ]),
            ),
          ]),
        );
      case 4:
        return Container(
          decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: _blue, width: 2),
              borderRadius: BorderRadius.circular(18)),
          child: Column(children: <Widget>[
            Container(
                height: 40,
                color: _navy,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(institute,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(height: 1.25,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Colors.white))),
            const SizedBox(height: 10),
            _photo(96, 96, circle: true),
            const SizedBox(height: 8),
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(student.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(height: 1.25,
                        fontSize: 20, fontWeight: FontWeight.w800))),
            const SizedBox(height: 8),
            Container(
                color: _blue,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 3),
                child: Text(cohortName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(height: 1.25,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Colors.white))),
            const SizedBox(height: 10),
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 26),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _fields(size: 13))),
            const Spacer(),
            _qr(80),
            const SizedBox(height: 10),
          ]),
        );
      case 5:
        return Container(
          decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: _navy, width: 2),
              borderRadius: BorderRadius.circular(18)),
          child: Stack(children: <Widget>[
            Positioned(
                right: 0,
                top: 0,
                child: Container(
                    width: 140,
                    height: 84,
                    decoration: const BoxDecoration(
                        color: _navy,
                        borderRadius: BorderRadius.only(
                            bottomLeft: Radius.circular(84),
                            topRight: Radius.circular(18))))),
            Positioned(
                left: 0,
                bottom: 0,
                child: Container(
                    width: 140,
                    height: 84,
                    decoration: const BoxDecoration(
                        color: _blue,
                        borderRadius: BorderRadius.only(
                            topRight: Radius.circular(84),
                            bottomLeft: Radius.circular(18))))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(children: <Widget>[
                const SizedBox(height: 12),
                Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: _navy, width: 3)),
                    child: _photo(110, 110, circle: true)),
                const SizedBox(height: 8),
                Text(student.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(height: 1.25,
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: _navy)),
                const SizedBox(height: 8),
                Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _fields(size: 14)),
                const Spacer(),
                Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[_logo(42), _qr(72)]),
                const SizedBox(height: 6),
                Text(institute,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style:
                        const TextStyle(height: 1.25, fontSize: 12, color: Colors.grey)),
              ]),
            ),
          ]),
        );
      case 6:
        return Container(
          decoration: BoxDecoration(
              color: const Color(0xFFFFF8E7),
              border: Border.all(color: Colors.black87, width: 2),
              borderRadius: BorderRadius.circular(18)),
          child: Column(children: <Widget>[
            Container(height: 16, color: Colors.black87),
            const SizedBox(height: 8),
            Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  _logo(38),
                  const SizedBox(width: 8),
                  Flexible(
                      child: Text(institute,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(height: 1.25,
                              fontSize: 14, fontWeight: FontWeight.w700))),
                ]),
            const SizedBox(height: 8),
            Container(
                decoration: BoxDecoration(
                    color: _orange,
                    borderRadius: BorderRadius.circular(18)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
                child: const Text('STUDENT ID CARD',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(height: 1.25,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Colors.white))),
            const SizedBox(height: 8),
            Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  _photo(96, 112),
                  const SizedBox(width: 16),
                  _qr(84),
                ]),
            const SizedBox(height: 8),
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text('الاسم: ${student.name}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(height: 1.25,
                              fontSize: 16, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      ..._fields(size: 13),
                    ])),
            const Spacer(),
            Container(
                height: 42,
                color: Colors.black87,
                alignment: Alignment.center,
                child: Container(height: 11, color: _orange)),
          ]),
        );
      default:
        return Container(
          decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: _navy, width: 2),
              borderRadius: BorderRadius.circular(16)),
          child: Column(children: <Widget>[
            Container(
                height: 56,
                color: _navy,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: <Widget>[
                  _logo(38),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text(institute,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(height: 1.25,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Colors.white))),
                  const Text('بطاقة هوية طالب',
                      style: TextStyle(height: 1.25,
                          fontSize: 13, color: Color(0xFFF6D47C))),
                ])),
            Container(height: 5, color: _gold),
            Expanded(
                child: Row(children: <Widget>[
              Padding(
                  padding: const EdgeInsets.all(14),
                  child: _photo(100, 126)),
              Expanded(
                  child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(student.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(height: 1.25,
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              color: _navy)),
                      const SizedBox(height: 8),
                      ..._fields(size: 13),
                    ]),
              )),
              Padding(padding: const EdgeInsets.all(14), child: _qr(92)),
            ])),
            Container(height: 10, color: _navy),
          ]),
        );
    }
  }
}
