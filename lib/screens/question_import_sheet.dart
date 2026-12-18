import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/models.dart';
import '../core/question_import.dart';
import '../core/question_intelligence.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

Future<int?> showQuestionImport(BuildContext context, int courseId) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ImportSheet(courseId: courseId),
  );
}

class _ImportSheet extends StatefulWidget {
  final int courseId;
  const _ImportSheet({required this.courseId});

  @override
  State<_ImportSheet> createState() => _ImportSheetState();
}

class _ImportSheetState extends State<_ImportSheet> {
  final TextEditingController _c = TextEditingController();
  QuestionParseResult _res =
      const QuestionParseResult(<Question>[], <String>[]);
  bool _saving = false;
  List<Question> _bank = <Question>[];
  List<ImportDuplicate> _dups = <ImportDuplicate>[];

  /// مواضع الأسئلة المكررة/المتشابهة التي قرر المستخدم تخطيها.
  final Set<int> _skip = <int>{};

  @override
  void initState() {
    super.initState();
    _loadBank();
  }

  Future<void> _loadBank() async {
    try {
      final list = await AppDb.instance.questions(widget.courseId);
      if (!mounted) return;
      setState(() {
        _bank = list;
        _refreshDups();
      });
    } catch (_) {
      // إن تعذّر تحميل البنك يبقى كشف التكرار داخل النص نفسه عاملاً.
    }
  }

  /// يعيد كشف التكرار/التشابه: المكرر تماماً يُتخطى افتراضياً،
  /// والمتشابه يُحفظ افتراضياً، والمستخدم يغيّر قراره لكل سؤال.
  void _refreshDups() {
    _dups = findImportDuplicates(_res.questions, _bank);
    _skip
      ..clear()
      ..addAll(_dups.where((d) => d.exact).map((d) => d.index));
  }

  List<Question> get _toSave => <Question>[
        for (var i = 0; i < _res.questions.length; i++)
          if (!_skip.contains(i)) _res.questions[i],
      ];

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _parse() {
    setState(() {
      _res = parseQuestions(_c.text, widget.courseId);
      _refreshDups();
    });
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = d?.text;
    if (t == null || t.trim().isEmpty) {
      if (mounted) showSnack(context, 'الحافظة فارغة');
      return;
    }
    _c.text = t;
    _parse();
  }

  Future<void> _import() async {
    final app = AppScope.read(context);
    final toSave = _toSave;
    if (toSave.isEmpty) return;
    setState(() => _saving = true);
    try {
      await AppDb.instance.insertQuestions(toSave);
      app.bump();
      if (mounted) Navigator.pop(context, toSave.length);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showSnack(context, 'تعذّر الاستيراد: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final hasText = _c.text.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('استيراد أسئلة بالجملة',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
              'ابدأ كل سؤال بـ «س:» ثم الخيارات (أ) ب) ج) د)) ثم «الإجابة:». افصل بين الأسئلة بسطر فارغ أو ---. '
              'الدرجة والصعوبة والموضوع والنوع اختيارية.',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: () {
                    _c.text = questionImportExample;
                    _parse();
                  },
                  icon: const Icon(Icons.lightbulb_outline_rounded, size: 18),
                  label: const Text('مثال'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _paste,
                  icon: const Icon(Icons.content_paste_rounded, size: 18),
                  label: const Text('لصق'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _c,
              minLines: 8,
              maxLines: 12,
              onChanged: (_) => _parse(),
              decoration: fieldDecoration('نص الأسئلة'),
            ),
            const SizedBox(height: 10),
            if (hasText)
              Wrap(
                spacing: 8,
                children: <Widget>[
                  Pill('صالح ${_res.questions.length}', color: AppColors.green),
                  if (_res.errors.isNotEmpty)
                    Pill('أخطاء ${_res.errors.length}', color: AppColors.red),
                  if (_dups.isNotEmpty)
                    Pill('مكرر/متشابه ${_dups.length}',
                        color: AppColors.amber),
                ],
              ),
            for (final e in _res.errors)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('• $e',
                    style: const TextStyle(fontSize: 12, color: AppColors.red)),
              ),
            if (_dups.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                'أسئلة مكررة أو متشابهة — قرر لكل سؤال قبل الحفظ:',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface),
              ),
              for (final d in _dups)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '${d.exact ? 'مكرر تماماً' : 'متشابه ${(d.similarity * 100).round()}%'}'
                              ' ${d.matchInBank ? 'مع سؤال في البنك' : 'مع سؤال أسبق في النص'}: '
                              '${d.question.text}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                            Text(
                              'المشابه: ${d.match.text}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 11, color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SegmentedButton<bool>(
                        showSelectedIcon: false,
                        style: SegmentedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          textStyle: const TextStyle(fontSize: 11),
                        ),
                        segments: const <ButtonSegment<bool>>[
                          ButtonSegment<bool>(
                              value: true, label: Text('تخطي')),
                          ButtonSegment<bool>(
                              value: false, label: Text('حفظ')),
                        ],
                        selected: <bool>{_skip.contains(d.index)},
                        onSelectionChanged: (v) => setState(() {
                          if (v.first) {
                            _skip.add(d.index);
                          } else {
                            _skip.remove(d.index);
                          }
                        }),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              style:
                  FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: (_saving || _toSave.isEmpty) ? null : _import,
              icon: const Icon(Icons.download_done_rounded),
              label: Text(_res.questions.isEmpty
                  ? 'استيراد'
                  : 'استيراد ${_toSave.length} سؤال'
                      '${_skip.isEmpty ? '' : ' (تخطي ${_skip.length})'}'),
            ),
            if (_res.errors.isNotEmpty && _res.questions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('الأسئلة التي بها أخطاء لن تُستورد.',
                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
              ),
          ],
        ),
      ),
    );
  }
}
