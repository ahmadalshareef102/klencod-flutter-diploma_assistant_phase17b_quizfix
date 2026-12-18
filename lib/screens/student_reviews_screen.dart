import 'package:flutter/material.dart';

import '../core/adaptive.dart';
import '../core/db.dart';
import '../core/exam_models.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';
import 'result_page.dart';

/// اختبارات طالب واحد المحفوظة للمراجعة: الأسئلة والإجابات والدرجة
/// محفوظة أصلاً في exam_results، وهذه الشاشة تعرضها للرجوع إليها.
class StudentReviewsScreen extends StatefulWidget {
  final Student student;
  const StudentReviewsScreen({super.key, required this.student});

  @override
  State<StudentReviewsScreen> createState() => _StudentReviewsScreenState();
}

class _StudentReviewsScreenState extends State<StudentReviewsScreen> {
  List<(Exam, ExamResult)> _rows = const <(Exam, ExamResult)>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results =
        await AppDb.instance.studentResults(widget.student.id!);
    final rows = <(Exam, ExamResult)>[];
    for (final r in results) {
      final exam = await AppDb.instance.examById(r.examId);
      if (exam != null) rows.add((exam, r));
    }
    if (mounted) {
      setState(() {
        _rows = rows;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('مراجعة اختبارات ${widget.student.name}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _rows.isEmpty
              ? const EmptyState(
                  icon: Icons.fact_check_outlined,
                  title: 'لا اختبارات محفوظة',
                  message:
                      'عند تصحيح اختبار إلكتروني أو بالمسح لهذا الطالب ستظهر أسئلته وإجاباته هنا للمراجعة.',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                  children: <Widget>[
                    for (final (exam, r) in _rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AppCard(
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.fact_check_rounded,
                                color: AppColors.primary),
                            title: Text(exam.title,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                            subtitle: Text(
                              r.manual || r.answers.isEmpty
                                  ? 'درجة يدوية بلا إجابات محفوظة'
                                  : '${exam.items.length} سؤالاً محفوظاً بإجابات الطالب'
                                      '${r.essayPending ? ' — مقالي بانتظار التصحيح' : ''}'
                                      '${r.scannedAt.isEmpty ? '' : ' — ${fmtDate(r.scannedAt)}'}',
                            ),
                            trailing: Text(
                              '${fmtNum(r.score)} / ${fmtNum(exam.total)}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primary),
                            ),
                            onTap: () async {
                              await Navigator.of(context).push(AppRoute<bool>(
                                  builder: (_) => ExamResultPage(
                                      exam: exam, student: widget.student)));
                              _load();
                            },
                          ),
                        ),
                      ),
                  ],
                ),
    );
  }
}
