import 'dart:io';

import 'package:flutter/material.dart';

import '../core/adaptive.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';
import 'cohort_sheet.dart';
import 'enroll_sheet.dart';
import 'id_card_template_screen.dart';
import 'student_cards_screen.dart';
import 'student_contact_sheet.dart';
import 'student_reviews_screen.dart';
import 'student_form.dart';

class StudentsScreen extends StatefulWidget {
  const StudentsScreen({super.key});

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  String _query = '';

  Future<void> _delete(Student s) async {
    final app = AppScope.read(context);
    final ok = await confirmDialog(
      context,
      title: 'حذف الطالب',
      message: 'هل تريد حذف «${s.name}»؟',
      confirmText: 'حذف',
      danger: true,
    );
    if (!ok) return;
    await app.deleteStudent(s.id!);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final q = toWesternDigits(_query.trim());
    final list = app.students.where((s) {
      if (q.isEmpty) return true;
      return s.name.contains(q) || s.phone.contains(q) || '${s.number}' == q;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('الطلاب'),
        actions: <Widget>[
          if (!app.studentMode)
          IconButton(
            tooltip: 'بطاقات الطلاب QR',
            icon: const Icon(Icons.badge_outlined),
            onPressed: () => Navigator.of(context).push(AppRoute<void>(
                builder: (_) => const StudentCardsScreen())),
          ),
          if (!app.studentMode)
          IconButton(
            tooltip: 'إضافة طلاب من دفعة سابقة',
            icon: const Icon(Icons.how_to_reg_outlined),
            onPressed: () => showEnrollSheet(context),
          ),
          if (!app.studentMode)
          IconButton(
            tooltip: 'استيراد قائمة أسماء',
            icon: const Icon(Icons.group_add_outlined),
            onPressed: () => showBulkImport(context),
          ),
          if (!app.studentMode) const CohortChip(),
          const SizedBox(width: 12),
        ],
      ),
      floatingActionButton: app.studentMode
          ? null
          : FloatingActionButton.extended(
        onPressed: () => showStudentForm(context),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('إضافة طالب'),
      ),
      body: app.students.isEmpty
          ? EmptyState(
              icon: Icons.groups_rounded,
              title: 'لا يوجد طلاب بعد',
              message: 'أضف طلاب هذه الدفعة واحداً واحداً، أو الصق قائمة الأسماء دفعة واحدة.',
              actionLabel: 'إضافة طلاب من دفعة سابقة',
              onAction: () => showEnrollSheet(context),
            )
          : Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    decoration: fieldDecoration('بحث بالاسم أو الرقم أو الهاتف',
                        icon: Icons.search),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'عدد الطلاب: ${app.students.length}',
                      style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ),
                ),
                Expanded(
                  child: list.isEmpty
                      ? const Center(child: Text('لا توجد نتائج مطابقة'))
                      : AdaptiveListView(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                          itemCount: list.length,
                          spacing: 10,
                          itemBuilder: (_, i) => _StudentTile(
                            studentMode: app.studentMode,
                            student: list[i],
                            onEdit: () =>
                                showStudentForm(context, student: list[i]),
                            onDelete: () => _delete(list[i]),
                          ),
                        ),
                ),
              ],
            ),
    );
  }
}

class _StudentTile extends StatelessWidget {
  final bool studentMode;
  final Student student;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _StudentTile({
    this.studentMode = false,
    required this.student,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AppCard(
      onTap: studentMode ? null : onEdit,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: <Widget>[
          CircleAvatar(
            radius: 25,
            backgroundColor: cs.primaryContainer,
            backgroundImage: student.photoPath != null &&
                    File(student.photoPath!).existsSync()
                ? FileImage(File(student.photoPath!))
                : null,
            child: student.photoPath == null ||
                    !File(student.photoPath!).existsSync()
                ? Text('${student.number}',
                    style: TextStyle(color: cs.onPrimaryContainer,
                        fontWeight: FontWeight.w700))
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  student.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
                if (!studentMode && student.phone.isNotEmpty)
                  Text(
                    student.phone,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          if (!studentMode)
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'edit':
                  onEdit();
                case 'result':
                  sendStudentResult(context, student);
                case 'reminder':
                  sendInstallmentReminder(context, student);
                case 'idcard':
                  Navigator.of(context).push(AppRoute<void>(
                      builder: (_) =>
                          IdCardTemplateScreen(student: student)));
                case 'card':
                  Navigator.of(context).push(AppRoute<void>(
                      builder: (_) => const StudentCardsScreen()));
                case 'reviews':
                  Navigator.of(context).push(AppRoute<void>(
                      builder: (_) =>
                          StudentReviewsScreen(student: student)));
                case 'transcript':
                  shareStudentTranscript(context, student);
                case 'certificate':
                  shareStudentCertificate(context, student);
                case 'receipt':
                  shareLastReceipt(context, student);
                case 'delete':
                  onDelete();
              }
            },
            itemBuilder: (_) => const <PopupMenuEntry<String>>[
              PopupMenuItem<String>(value: 'edit', child: Text('تعديل')),
              PopupMenuItem<String>(
                  value: 'result', child: Text('إرسال النتيجة واتساب')),
              PopupMenuItem<String>(
                  value: 'reminder', child: Text('تذكير قسط واتساب')),
              PopupMenuItem<String>(
                  value: 'idcard', child: Text('بطاقة هوية')),
              PopupMenuItem<String>(
                  value: 'card', child: Text('بطاقة QR للحضور')),
              PopupMenuItem<String>(
                  value: 'reviews',
                  child: Text('مراجعة أسئلة الطالب وإجاباته')),
              PopupMenuItem<String>(
                  value: 'transcript', child: Text('مشاركة كشف الدرجات PDF')),
              PopupMenuItem<String>(
                  value: 'certificate', child: Text('مشاركة الشهادة PDF')),
              PopupMenuItem<String>(
                  value: 'receipt', child: Text('مشاركة آخر إيصال PDF')),
              PopupMenuItem<String>(value: 'delete', child: Text('حذف')),
            ],
          ),
        ],
      ),
    );
  }
}
