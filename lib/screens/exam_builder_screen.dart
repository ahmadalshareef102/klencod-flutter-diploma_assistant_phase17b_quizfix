import 'dart:math';

import 'package:flutter/material.dart';

import '../core/adaptive.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/exam_logic.dart';
import '../core/exam_models.dart';
import '../core/models.dart';
import '../core/question_intelligence.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';
import 'course_picker.dart';
import 'exam_detail_screen.dart';
import 'questions_screen.dart' show qTypeColor;
import 'result_page.dart' show parseNumber;

/// طريقة اختيار أسئلة الاختبار.
enum _PickMode { random, balanced, manual }

/// شاشة توليد اختبار جديد من بنك أسئلة دورة.
class ExamBuilderScreen extends StatefulWidget {
  const ExamBuilderScreen({super.key});

  @override
  State<ExamBuilderScreen> createState() => _ExamBuilderScreenState();
}

class _ExamBuilderScreenState extends State<ExamBuilderScreen> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _duration = TextEditingController(text: '30');
  final TextEditingController _total = TextEditingController(text: '20');

  int? _courseId;
  DateTime _date = DateTime.now();
  List<Question> _bank = <Question>[];
  bool _loadingBank = false;
  bool _titleEdited = false;
  _PickMode _mode = _PickMode.random;
  bool get _manual => _mode == _PickMode.manual;
  bool _shuffleB = true;
  bool _saving = false;
  final Set<int> _picked = <int>{};
  final Map<QType, int> _counts = <QType, int>{
    QType.mcq: 0,
    QType.tf: 0,
    QType.fill: 0,
    QType.essay: 0,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final app = AppScope.read(context);
      final c = app.currentCourse ??
          (app.courses.isEmpty ? null : app.courses.first);
      if (c != null) _selectCourse(c);
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _duration.dispose();
    _total.dispose();
    super.dispose();
  }

  int _available(QType t) => _bank.where((q) => q.type == t).length;

  Future<void> _selectCourse(Course c) async {
    setState(() {
      _courseId = c.id;
      _loadingBank = true;
      _picked.clear();
    });
    if (!_titleEdited) _title.text = 'اختبار ${c.name}';
    try {
      final list = await AppDb.instance.questions(c.id);
      if (!mounted) return;
      setState(() {
        _bank = list.reversed.toList(); // الأقدم أولاً
        _loadingBank = false;
        const defaults = <QType, int>{
          QType.mcq: 5,
          QType.tf: 3,
          QType.fill: 2,
          QType.essay: 1,
        };
        for (final t in QType.values) {
          _counts[t] = min(defaults[t] ?? 0, _available(t));
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingBank = false);
      showSnack(context, 'تعذّر تحميل الأسئلة: $e');
    }
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2045),
    );
    if (d != null) setState(() => _date = d);
  }

  int get _selectedCount => _manual
      ? _picked.length
      : _counts.values.fold<int>(0, (a, b) => a + b);

  Future<void> _create({List<Question>? preset}) async {
    final app = AppScope.read(context);
    final cid = _courseId;
    if (cid == null) return;
    final title = _title.text.trim();
    final total = parseNumber(_total.text);
    final dur = int.tryParse(toWesternDigits(_duration.text.trim())) ?? 0;
    if (title.isEmpty) {
      showSnack(context, 'اكتب عنوان الاختبار');
      return;
    }
    if (total == null || total <= 0) {
      showSnack(context, 'الدرجة الكلية يجب أن تكون رقماً أكبر من صفر');
      return;
    }
    if (dur < 0) {
      showSnack(context, 'زمن الاختبار غير صحيح');
      return;
    }
    final rnd = Random();
    var picked = <Question>[];
    if (preset != null) {
      picked = List<Question>.of(preset);
    } else if (_manual) {
      picked = _bank.where((q) => _picked.contains(q.id)).toList();
    } else if (_mode == _PickMode.balanced) {
      // معاينة قبل الاعتماد: لا يُنشأ الاختبار إلا بعد موافقة المستخدم.
      final preview = _balancedPick(rnd);
      if (preview.isEmpty) {
        showSnack(context, 'اختر سؤالاً واحداً على الأقل');
        return;
      }
      final approved = await _showPreview(preview);
      if (approved == null || !mounted) return;
      await _create(preset: approved);
      return;
    } else {
      for (final t in examTypeOrder) {
        final pool = _bank.where((q) => q.type == t).toList();
        picked.addAll(pickRandom(pool, _counts[t] ?? 0, rnd));
      }
    }
    if (picked.isEmpty) {
      showSnack(context, 'اختر سؤالاً واحداً على الأقل');
      return;
    }
    setState(() => _saving = true);
    try {
      picked = orderByType(picked);
      final scaled = scalePoints(picked, total);
      var code = generateExamCode();
      var guard = 0;
      while (await AppDb.instance.examCodeExists(code) && guard++ < 20) {
        code = generateExamCode();
      }
      final exam = Exam(
        courseId: cid,
        title: title,
        date: isoDate(_date),
        duration: dur,
        total: total,
        code: code,
        shuffleB: _shuffleB,
        items: scaled,
        createdAt: DateTime.now().toIso8601String(),
      );
      final id = await AppDb.instance.insertExam(exam);
      app.bump();
      if (!mounted) return;
      await Navigator.pushReplacement<void, void>(
        context,
        AppRoute<void>(builder: (_) => ExamDetailScreen(examId: id)),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showSnack(context, 'تعذّر إنشاء الاختبار: $e');
      }
    }
  }

  /// توليد متوازن بحسب الموضوعات والصعوبة داخل كل نوع.
  List<Question> _balancedPick(Random rnd) {
    final out = <Question>[];
    for (final t in examTypeOrder) {
      final pool = _bank.where((q) => q.type == t).toList();
      out.addAll(pickBalanced(pool, _counts[t] ?? 0, rnd));
    }
    return orderByType(out);
  }

  /// معاينة الأسئلة المتوازنة وتوزيعها، مع إعادة توليد أو اعتماد.
  Future<List<Question>?> _showPreview(List<Question> initial) {
    var current = initial;
    return showModalBottomSheet<List<Question>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final topics = topicDistribution(current);
          final diffs = difficultyDistribution(current);
          return ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.85),
            child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('معاينة الاختبار المتوازن (${current.length} سؤال)',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    for (final e in topics.entries)
                      Pill('${e.key}: ${e.value}', color: AppColors.primary),
                    for (final d in <int>[1, 2, 3])
                      if ((diffs[d] ?? 0) > 0)
                        Pill('${difficultyLabel(d)}: ${diffs[d]}',
                            color: Colors.blueGrey),
                  ],
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: current.length,
                    itemBuilder: (_, i) {
                      final q = current[i];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          radius: 14,
                          child: Text('${i + 1}',
                              style: const TextStyle(fontSize: 12)),
                        ),
                        title: Text(q.text,
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                            '${q.type.shortLabel} • ${difficultyLabel(q.difficulty)}'
                            '${q.topic.trim().isEmpty ? '' : ' • ${q.topic.trim()}'}'),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () =>
                            setSheet(() => current = _balancedPick(Random())),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('إعادة توليد'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => Navigator.pop(ctx, current),
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('اعتماد وإنشاء'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            ),
          );
        },
      ),
    );
  }

  Widget _stepper(QType t) {
    final avail = _available(t);
    final n = _counts[t] ?? 0;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          Container(
            width: 10,
            height: 36,
            decoration: BoxDecoration(
              color: qTypeColor(t),
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(t.label,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('المتاح في البنك: $avail',
                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
          IconButton.filledTonal(
            onPressed: n > 0 ? () => setState(() => _counts[t] = n - 1) : null,
            icon: const Icon(Icons.remove_rounded),
          ),
          SizedBox(
            width: 36,
            child: Text('$n',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w700)),
          ),
          IconButton.filledTonal(
            onPressed:
                n < avail ? () => setState(() => _counts[t] = n + 1) : null,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
    );
  }

  Widget _manualList() {
    if (_bank.isEmpty) return const SizedBox();
    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text('المحدَّد: ${_picked.length} من ${_bank.length}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            TextButton(
              onPressed: () => setState(() {
                if (_picked.length == _bank.length) {
                  _picked.clear();
                } else {
                  _picked
                    ..clear()
                    ..addAll(_bank.map((q) => q.id ?? 0));
                }
              }),
              child: Text(
                  _picked.length == _bank.length ? 'إلغاء التحديد' : 'تحديد الكل'),
            ),
          ],
        ),
        for (final q in _bank)
          CheckboxListTile(
            value: _picked.contains(q.id),
            onChanged: (v) => setState(() {
              if (v == true) {
                _picked.add(q.id ?? 0);
              } else {
                _picked.remove(q.id);
              }
            }),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(q.text, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(
                '${q.type.shortLabel} • ${difficultyLabel(q.difficulty)} • ${fmtNum(q.points)} درجة'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('اختبار جديد')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: (_saving || _courseId == null || _bank.isEmpty)
                ? null
                : _create,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome_rounded),
            label: Text(_mode == _PickMode.balanced
                  ? 'معاينة الاختبار المتوازن ($_selectedCount سؤال)'
                  : 'إنشاء الاختبار ($_selectedCount سؤال)'),
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52)),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: <Widget>[
          CoursePicker(
            courses: app.courses,
            selectedId: _courseId,
            onChanged: _selectCourse,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            onChanged: (_) => _titleEdited = true,
            decoration: fieldDecoration('عنوان الاختبار', icon: Icons.title_rounded),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                flex: 3,
                child: AppCard(
                  onTap: _pickDate,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.event_rounded, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(fmtDate(isoDate(_date)))),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _duration,
                  keyboardType: TextInputType.number,
                  decoration: fieldDecoration('الزمن (دقيقة)'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _total,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: fieldDecoration('الدرجة الكلية'),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Text(
              'زمن 0 = بدون مؤقت. تُوزَّع الدرجة الكلية على الأسئلة بنسبة درجة كل سؤال في البنك.',
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ),
          const SectionTitle('طريقة اختيار الأسئلة'),
          SegmentedButton<_PickMode>(
            segments: const <ButtonSegment<_PickMode>>[
              ButtonSegment<_PickMode>(
                value: _PickMode.random,
                icon: Icon(Icons.casino_rounded),
                label: Text('عشوائي'),
              ),
              ButtonSegment<_PickMode>(
                value: _PickMode.balanced,
                icon: Icon(Icons.balance_rounded),
                label: Text('متوازن'),
              ),
              ButtonSegment<_PickMode>(
                value: _PickMode.manual,
                icon: Icon(Icons.checklist_rounded),
                label: Text('يدوي'),
              ),
            ],
            selected: <_PickMode>{_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          if (_mode == _PickMode.balanced)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'يوزّع الأسئلة على الموضوعات ومستويات الصعوبة، '
                'وستظهر معاينة للأسئلة وتوزيعها قبل إنشاء الاختبار.',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ),
          const SizedBox(height: 10),
          if (_loadingBank)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_bank.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: EmptyState(
                icon: Icons.quiz_outlined,
                title: 'بنك هذه الدورة فارغ',
                message: 'أضف أسئلة من تبويب «الأسئلة» ثم عُد لتوليد الاختبار.',
              ),
            )
          else
            AppCard(
              child: _manual
                  ? _manualList()
                  : Column(
                      children: <Widget>[
                        for (final t in examTypeOrder) _stepper(t),
                      ],
                    ),
            ),
          const SectionTitle('النماذج'),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              value: _shuffleB,
              onChanged: (v) => setState(() => _shuffleB = v),
              title: const Text('إنشاء النموذج B',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text(
                  'ترتيب مخلوط للأسئلة وخيارات الاختيار من متعدد، لتقليل الغش بين الطلاب'),
            ),
          ),
        ],
      ),
    );
  }
}
