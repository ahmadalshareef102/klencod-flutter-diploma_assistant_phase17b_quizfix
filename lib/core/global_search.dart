import 'exam_logic.dart' show normalizeAnswer;
import 'exam_models.dart';
import 'models.dart';
import 'utils.dart';

/// المرحلة 13: بحث شامل واحد داخل الدفعة الحالية:
/// طالب، دورة، اختبار، سؤال. منطق نقي قابل للاختبار،
/// والمطابقة بعد توحيد عربي (الهمزات والتاء المربوطة والأرقام)
/// فتجد «احمد» و«أحمد» و«٧٧٧» و«777» النتيجة نفسها.

enum SearchKind { student, course, exam, question }

extension SearchKindX on SearchKind {
  String get label {
    switch (this) {
      case SearchKind.student:
        return 'الطلاب';
      case SearchKind.course:
        return 'الدورات';
      case SearchKind.exam:
        return 'الاختبارات';
      case SearchKind.question:
        return 'الأسئلة';
    }
  }
}

class SearchHit {
  final SearchKind kind;

  /// معرّف العنصر (طالب/دورة/اختبار/سؤال).
  final int id;

  /// دورة العنصر إن وجدت (للاختبار والسؤال).
  final int? courseId;
  final String title;
  final String subtitle;

  /// الأعلى أولاً: مطابقة بداية العنوان أعلى من مطابقة وسط النص.
  final int score;

  const SearchHit({
    required this.kind,
    required this.id,
    this.courseId,
    required this.title,
    required this.subtitle,
    required this.score,
  });
}

/// عنصر قابل للبحث مع نصه الموحّد محسوباً مرة واحدة عند التحميل،
/// حتى لا يُعاد التوحيد مع كل حرف يكتبه المستخدم (دفعات كبيرة).
class _Entry {
  final SearchKind kind;
  final int id;
  final int? courseId;
  final String title;
  final String subtitle;
  final String hayTitle;
  final String hayAll;

  _Entry(this.kind, this.id, this.courseId, this.title, this.subtitle,
      String extra)
      : hayTitle = normalizeAnswer(title),
        hayAll = normalizeAnswer('$title $extra');
}

class GlobalSearchIndex {
  final List<_Entry> _entries;

  GlobalSearchIndex._(this._entries);

  /// يبني الفهرس من بيانات الدفعة الحالية.
  /// [studentMode]: لا اختبارات إطلاقاً، ولا أرقام هواتف في النتائج،
  /// احتراماً لوضع عرض الطالب من المرحلة 12.
  factory GlobalSearchIndex.build({
    required List<Student> students,
    required List<Course> courses,
    required List<Exam> exams,
    required List<Question> questions,
    required bool studentMode,
  }) {
    final courseName = <int, String>{for (final c in courses) c.id: c.name};
    final entries = <_Entry>[
      for (final s in students)
        if (s.id != null)
          _Entry(
            SearchKind.student,
            s.id!,
            null,
            s.name,
            studentMode
                ? 'رقم ${s.number}'
                : 'رقم ${s.number}${s.phone.isEmpty ? '' : ' · ${s.phone}'}',
            '${s.number} ${studentMode ? '' : s.phone} ${s.nameEn}',
          ),
      for (final c in courses)
        _Entry(
          SearchKind.course,
          c.id,
          c.id,
          c.name,
          '${fmtDate(c.startDate)} ← ${fmtDate(c.endDate)}'
              '${c.hours > 0 ? ' · ${c.hours} ساعة' : ''}',
          '${c.idx}',
        ),
      if (!studentMode)
        for (final e in exams)
          if (e.id != null)
            _Entry(
              SearchKind.exam,
              e.id!,
              e.courseId,
              e.title,
              '${courseName[e.courseId] ?? 'دورة'} · ${fmtDate(e.date)}'
                  ' · ${e.items.length} سؤال',
              '${e.code} ${courseName[e.courseId] ?? ''}',
            ),
      for (final q in questions)
        if (q.id != null)
          _Entry(
            SearchKind.question,
            q.id!,
            q.courseId,
            q.text,
            '${q.type.label} · ${courseName[q.courseId] ?? 'دورة'}'
                '${q.topic.isEmpty ? '' : ' · ${q.topic}'}',
            '${q.topic} ${courseName[q.courseId] ?? ''} ${q.type.label}',
          ),
    ];
    return GlobalSearchIndex._(entries);
  }

  int get size => _entries.length;

  /// نتائج مرتبة: الأقرب مطابقة أولاً، وبحد أقصى [perKind] لكل نوع
  /// حتى لا تُبنى قائمة ضخمة عند حرف واحد شائع.
  List<SearchHit> search(String rawQuery, {int perKind = 20}) {
    final q = normalizeAnswer(rawQuery);
    if (q.isEmpty) return const <SearchHit>[];
    final tokens = q.split(' ').where((t) => t.isNotEmpty).toList();
    final byKind = <SearchKind, List<SearchHit>>{};
    for (final e in _entries) {
      // كل كلمات البحث يجب أن تظهر (بحث تضييقي بكتابة كلمات أكثر).
      if (!tokens.every((t) => e.hayAll.contains(t))) continue;
      var score = 0;
      if (e.hayTitle == q) {
        score = 100;
      } else if (e.hayTitle.startsWith(q)) {
        score = 80;
      } else if (e.hayTitle.contains(q)) {
        score = 60;
      } else {
        score = 40;
      }
      // كلمة تطابق بداية كلمة في العنوان ترفع النتيجة قليلاً.
      final words = e.hayTitle.split(' ');
      if (tokens.any((t) => words.any((w) => w.startsWith(t)))) score += 5;
      byKind.putIfAbsent(e.kind, () => <SearchHit>[]).add(SearchHit(
            kind: e.kind,
            id: e.id,
            courseId: e.courseId,
            title: e.title,
            subtitle: e.subtitle,
            score: score,
          ));
    }
    final out = <SearchHit>[];
    for (final kind in SearchKind.values) {
      final list = byKind[kind];
      if (list == null) continue;
      list.sort((a, b) {
        final s = b.score.compareTo(a.score);
        return s != 0 ? s : a.title.compareTo(b.title);
      });
      out.addAll(list.take(perKind));
    }
    return out;
  }
}
