import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/utils.dart';
import '../core/widgets.dart';

/// صفحة إضافة/تعديل سؤال. ترجع true عند الحفظ.
class QuestionFormPage extends StatefulWidget {
  final int courseId;
  final Question? question;
  const QuestionFormPage({super.key, required this.courseId, this.question});

  @override
  State<QuestionFormPage> createState() => _QuestionFormPageState();
}

class _QuestionFormPageState extends State<QuestionFormPage> {
  late QType _type;
  late final TextEditingController _text;
  late final TextEditingController _topic;
  late final TextEditingController _points;
  late final TextEditingController _fill;
  late final TextEditingController _essay;
  final List<TextEditingController> _opts = <TextEditingController>[];
  int _correct = 0;
  bool _tf = true;
  int _difficulty = 2;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final q = widget.question;
    _type = q?.type ?? QType.mcq;
    _text = TextEditingController(text: q?.text ?? '');
    _topic = TextEditingController(text: q?.topic ?? '');
    final pts = q?.points ?? 1;
    _points = TextEditingController(
        text: pts == pts.roundToDouble() ? '${pts.round()}' : '$pts');
    _fill = TextEditingController(text: q?.type == QType.fill ? q!.answer : '');
    _essay =
        TextEditingController(text: q?.type == QType.essay ? q!.answer : '');
    _difficulty = q?.difficulty ?? 2;
    if (q != null && q.type == QType.mcq) {
      for (final o in q.options) {
        _opts.add(TextEditingController(text: o));
      }
      _correct = int.tryParse(q.answer) ?? 0;
    }
    if (q != null && q.type == QType.tf) _tf = q.answer == 'true';
    while (_opts.length < 4) {
      _opts.add(TextEditingController());
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _topic.dispose();
    _points.dispose();
    _fill.dispose();
    _essay.dispose();
    for (final c in _opts) {
      c.dispose();
    }
    super.dispose();
  }

  void _fail(String m) => setState(() => _error = m);

  Future<void> _save() async {
    final app = AppScope.read(context);
    final text = _text.text.trim();
    if (text.isEmpty) return _fail('اكتب نص السؤال');

    final pts = double.tryParse(
        toWesternDigits(_points.text.trim()).replaceAll('،', '.').replaceAll(',', '.'));
    if (pts == null || pts <= 0) return _fail('الدرجة غير صحيحة');

    var options = <String>[];
    var answer = '';
    switch (_type) {
      case QType.mcq:
        final kept = <String>[];
        var newCorrect = -1;
        for (var i = 0; i < _opts.length; i++) {
          final t = _opts[i].text.trim();
          if (t.isEmpty) continue;
          if (i == _correct) newCorrect = kept.length;
          kept.add(t);
        }
        if (kept.length < 2) return _fail('أضف خيارين على الأقل');
        if (newCorrect < 0) return _fail('حدّد الخيار الصحيح (يجب ألا يكون فارغاً)');
        options = kept;
        answer = '$newCorrect';
      case QType.tf:
        answer = _tf ? 'true' : 'false';
      case QType.fill:
        answer = _fill.text.trim();
        if (answer.isEmpty) return _fail('اكتب الإجابة الصحيحة للفراغ');
      case QType.essay:
        answer = _essay.text.trim();
    }

    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await AppDb.instance.saveQuestion(Question(
        id: widget.question?.id,
        courseId: widget.courseId,
        type: _type,
        text: text,
        options: options,
        answer: answer,
        points: pts,
        difficulty: _difficulty,
        topic: _topic.text.trim(),
      ));
      app.bump();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'تعذّر الحفظ: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final editing = widget.question != null;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'تعديل سؤال' : 'سؤال جديد')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: <Widget>[
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<QType>(
              showSelectedIcon: false,
              segments: <ButtonSegment<QType>>[
                for (final t in QType.values)
                  ButtonSegment<QType>(
                    value: t,
                    label: Text(t.shortLabel,
                        style: const TextStyle(fontSize: 12)),
                  ),
              ],
              selected: <QType>{_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _text,
            minLines: 3,
            maxLines: 8,
            textInputAction: TextInputAction.newline,
            decoration: fieldDecoration('نص السؤال'),
          ),
          const SizedBox(height: 14),
          if (_type == QType.mcq) ..._mcqFields(cs),
          if (_type == QType.tf)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text('الإجابة الصحيحة',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const <ButtonSegment<bool>>[
                      ButtonSegment<bool>(value: true, label: Text('صح')),
                      ButtonSegment<bool>(value: false, label: Text('خطأ')),
                    ],
                    selected: <bool>{_tf},
                    onSelectionChanged: (s) => setState(() => _tf = s.first),
                  ),
                ],
              ),
            ),
          if (_type == QType.fill) ...<Widget>[
            TextField(
              controller: _fill,
              decoration: fieldDecoration('الإجابة الصحيحة',
                  icon: Icons.edit_note_rounded,
                  hint: 'لعدة إجابات مقبولة افصل بينها بـ |'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
              child: Text(
                'اكتب في نص السؤال مكان الفراغ بخط ____ . التصحيح لا يفرّق بين الأحرف الكبيرة والصغيرة.',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ),
          ],
          if (_type == QType.essay)
            TextField(
              controller: _essay,
              minLines: 2,
              maxLines: 6,
              decoration: fieldDecoration('إجابة نموذجية (اختياري)'),
            ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _points,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: fieldDecoration('الدرجة', icon: Icons.star_rounded),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _topic,
                  decoration:
                      fieldDecoration('الفصل / الموضوع', icon: Icons.bookmark_rounded),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text('مستوى الصعوبة',
              style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const <ButtonSegment<int>>[
                ButtonSegment<int>(value: 1, label: Text('سهل')),
                ButtonSegment<int>(value: 2, label: Text('متوسط')),
                ButtonSegment<int>(value: 3, label: Text('صعب')),
              ],
              selected: <int>{_difficulty},
              onSelectionChanged: (s) => setState(() => _difficulty = s.first),
            ),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: AppColors.red)),
          ],
          const SizedBox(height: 18),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_rounded),
            label: Text(editing ? 'حفظ التعديلات' : 'حفظ السؤال'),
          ),
        ],
      ),
    );
  }

  List<Widget> _mcqFields(ColorScheme cs) {
    return <Widget>[
      const Text('الخيارات (اضغط الدائرة لتحديد الصحيح)',
          style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      for (var i = 0; i < _opts.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: 'الإجابة الصحيحة',
                onPressed: () => setState(() => _correct = i),
                icon: Icon(
                  _correct == i
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: _correct == i ? AppColors.green : cs.outline,
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _opts[i],
                  decoration: fieldDecoration('الخيار ${i + 1}'),
                ),
              ),
              if (_opts.length > 2)
                IconButton(
                  tooltip: 'حذف الخيار',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(() {
                    _opts.removeAt(i).dispose();
                    if (_correct == i) {
                      _correct = 0;
                    } else if (_correct > i) {
                      _correct--;
                    }
                  }),
                ),
            ],
          ),
        ),
      if (_opts.length < 6)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () =>
                setState(() => _opts.add(TextEditingController())),
            icon: const Icon(Icons.add),
            label: const Text('إضافة خيار'),
          ),
        ),
    ];
  }
}
