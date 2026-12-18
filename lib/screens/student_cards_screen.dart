import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/adaptive.dart';
import '../core/app_state.dart';
import '../core/export_utils.dart';
import '../core/models.dart';
import '../core/student_card.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';
import 'id_card_template_screen.dart';

/// المرحلة 13: بطاقات طلاب QR للحضور.
/// طباعة كل البطاقات PDF للقص، أو عرض بطاقة طالب واحد مكبرة.
/// مخفية في وضع عرض الطالب.
class StudentCardsScreen extends StatelessWidget {
  const StudentCardsScreen({super.key});

  Future<void> _pdf(BuildContext context, {required bool print}) async {
    final app = AppScope.read(context);
    if (app.students.isEmpty) {
      showSnack(context, 'لا يوجد طلاب لعمل بطاقات لهم');
      return;
    }
    try {
      final bytes = await buildStudentCardsPdf(
        institute: app.instituteName,
        cohortName: app.currentCohort?.name ?? 'الدفعة',
        students: app.students,
      );
      final name = 'student_cards_${fileStamp()}.pdf';
      if (print) {
        await printPdfBytes(bytes, name);
      } else {
        await shareBytes(bytes, name, 'application/pdf',
            text: 'بطاقات طلاب ${app.currentCohort?.name ?? ''}');
      }
    } catch (e) {
      if (context.mounted) showSnack(context, 'تعذّر إنشاء البطاقات: $e');
    }
  }

  void _showOne(BuildContext context, Student s) {
    final app = AppScope.read(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.name, textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: QrImageView(
                data: studentCardPayload(s),
                size: 230,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'رقم الطالب: ${s.number} · ${app.currentCohort?.name ?? ''}',
              textAlign: TextAlign.center,
            ),
            const Text(
              'امسح هذا الرمز من شاشة الحضور لتسجيله حاضراً',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (app.studentMode) {
      return Scaffold(
        appBar: AppBar(title: const Text('بطاقات الطلاب')),
        body: const EmptyState(
          icon: Icons.lock_rounded,
          title: 'مخفية في وضع عرض الطالب',
          message: 'اخرج من وضع عرض الطالب بالرقم السري لعرض البطاقات.',
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('بطاقات الطلاب QR'),
        actions: <Widget>[
          IconButton(
            tooltip: 'بطاقات هوية بقوالب',
            icon: const Icon(Icons.style_rounded),
            onPressed: () => Navigator.of(context).push(AppRoute<void>(
                builder: (_) => const IdCardTemplateScreen())),
          ),
          IconButton(
            tooltip: 'طباعة كل البطاقات',
            icon: const Icon(Icons.print_rounded),
            onPressed: () => _pdf(context, print: true),
          ),
          IconButton(
            tooltip: 'مشاركة كل البطاقات PDF',
            icon: const Icon(Icons.ios_share_rounded),
            onPressed: () => _pdf(context, print: false),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: app.students.isEmpty
          ? const EmptyState(
              icon: Icons.badge_rounded,
              title: 'لا يوجد طلاب بعد',
              message: 'أضف طلاب الدفعة أولاً، ثم اطبع بطاقاتهم.',
            )
          : Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: AppCard(
                    child: Row(
                      children: <Widget>[
                        const Icon(Icons.qr_code_2_rounded,
                            color: AppColors.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'اطبع بطاقات ${app.students.length} طالب وقصّها، '
                            'ثم من الحضور اضغط «مسح بطاقات» وامسح بطاقة كل طالب عند دخوله فيُسجَّل حاضراً. '
                            'الرمز لا يحمل هاتفاً ولا بيانات حساسة.',
                            style: const TextStyle(fontSize: 13, height: 1.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: app.students.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final s = app.students[i];
                      return AppCard(
                        onTap: () => _showOne(context, s),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        child: Row(
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: QrImageView(
                                data: studentCardPayload(s),
                                size: 52,
                                backgroundColor: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    s.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700),
                                  ),
                                  Text('رقم ${s.number} · اضغط لتكبير البطاقة',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant)),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_left_rounded),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}
