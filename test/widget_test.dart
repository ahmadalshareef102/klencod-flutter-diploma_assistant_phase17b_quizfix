import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:diploma_assistant/core/attendance_utils.dart';
import 'package:diploma_assistant/core/dashboard.dart';
import 'package:diploma_assistant/core/fees.dart';
import 'package:diploma_assistant/core/exam_logic.dart';
import 'package:diploma_assistant/core/exam_models.dart';
import 'package:diploma_assistant/core/models.dart';
import 'package:diploma_assistant/core/notify.dart';
import 'package:diploma_assistant/core/question_import.dart';
import 'package:diploma_assistant/core/exam_models.dart';
import 'package:diploma_assistant/core/exam_review.dart';
import 'package:diploma_assistant/core/global_search.dart';
import 'package:diploma_assistant/core/home_shortcuts.dart';
import 'package:diploma_assistant/core/id_card.dart';
import 'dart:typed_data';
import 'package:diploma_assistant/core/lecture_plan.dart';
import 'package:diploma_assistant/core/quiz_omr.dart';
import 'package:diploma_assistant/core/student_card.dart';
import 'package:diploma_assistant/core/models.dart';
import 'package:diploma_assistant/core/pdf_rtl.dart';
import 'package:diploma_assistant/core/question_intelligence.dart';
import 'package:diploma_assistant/core/security.dart';
import 'package:diploma_assistant/core/utils.dart';

void main() {
  test('الدورات الست بالترتيب وساعاتها 100', () {
    expect(defaultCourseNames.length, 6);
    expect(defaultCourseNames.first, 'مقدمة في الحاسوب مع الويندوز');
    expect(defaultCourseNames.last, 'الإنترنت');
    expect(defaultCourseHours.length, 6);
    expect(defaultCourseHours.reduce((a, b) => a + b), 100);
  });

  test('حالة الدورة حسب التاريخ', () {
    const c = Course(
      id: 1,
      cohortId: 1,
      idx: 1,
      name: 'x',
      startDate: '2026-01-01',
      endDate: '2026-01-10',
    );
    expect(c.statusAt(DateTime(2025, 12, 31)), CourseStatus.upcoming);
    expect(c.statusAt(DateTime(2026, 1, 5)), CourseStatus.running);
    expect(c.statusAt(DateTime(2026, 1, 11)), CourseStatus.finished);
    const u = Course(id: 2, cohortId: 1, idx: 2, name: 'y');
    expect(u.statusAt(DateTime(2026, 1, 5)), CourseStatus.unscheduled);
  });

  test('تحويل الأرقام العربية', () {
    expect(toWesternDigits('٠١٢٣٤٥٦٧٨٩'), '0123456789');
    expect(toWesternDigits('77٧١٢'), '77712');
  });

  test('نسبة الحضور: بعذر لا يُحتسب غياباً', () {
    final c = AttCounts()
      ..add(AttStatus.present)
      ..add(AttStatus.late)
      ..add(AttStatus.absent)
      ..add(AttStatus.excused);
    expect(c.rate, closeTo(66.67, 0.01));
    expect(AttCounts().rate, isNull);
  });

  test('تلخيص سجلات الحضور حسب الطالب', () {
    final m = summarizeAttendance(<Map<String, Object?>>[
      <String, Object?>{'student_id': 1, 'date': '2026-01-01', 'status': 'present'},
      <String, Object?>{'student_id': 1, 'date': '2026-01-02', 'status': 'absent'},
      <String, Object?>{'student_id': 2, 'date': '2026-01-01', 'status': 'present'},
    ]);
    expect(m[1]!.rate, 50);
    expect(m[2]!.rate, 100);
  });

  test('استيراد الأسئلة بالجملة (المثال المضمّن)', () {
    final r = parseQuestions(questionImportExample, 7);
    expect(r.errors, isEmpty);
    expect(r.questions.length, 4);
    expect(r.questions[0].type, QType.mcq);
    expect(r.questions[0].options.length, 4);
    expect(r.questions[0].answer, '1');
    expect(r.questions[0].points, 2);
    expect(r.questions[0].difficulty, 1);
    expect(r.questions[1].type, QType.tf);
    expect(r.questions[1].answer, 'true');
    expect(r.questions[2].type, QType.fill);
    expect(r.questions[2].answer, 'docx');
    expect(r.questions[3].type, QType.essay);
    expect(r.questions[3].points, 5);
    expect(r.questions.every((q) => q.courseId == 7), isTrue);
  });

  test('أخطاء الاستيراد لا توقف باقي الأسئلة', () {
    final r = parseQuestions(
      'س: سؤال بلا إجابة\nأ) one\nب) two\n\nس: سليم\nالإجابة: خطأ',
      1,
    );
    expect(r.questions.length, 1);
    expect(r.errors.length, 1);
    expect(r.questions.first.type, QType.tf);
  });

  Exam sampleExam() => Exam(
        courseId: 1,
        title: 't',
        date: '2026-12-11',
        duration: 0,
        total: 10,
        code: 'AB12CD',
        shuffleB: true,
        createdAt: '',
        items: const <Question>[
          Question(id: 1, courseId: 1, type: QType.mcq, text: 'a', options: <String>['x', 'y', 'z'], answer: '2', points: 4),
          Question(id: 2, courseId: 1, type: QType.tf, text: 'b', answer: 'true', points: 2),
          Question(id: 3, courseId: 1, type: QType.fill, text: 'c', answer: 'docx|Docx', points: 2),
          Question(id: 4, courseId: 1, type: QType.essay, text: 'd', points: 2),
        ],
      );

  test('التصحيح الآلي', () {
    final g = gradeSubmission(sampleExam(), <String, String>{'1': '2', '2': 'f', '3': 'DOCX', '4': 'نص'});
    expect(g.score, 6);
    expect(g.essayPending, isTrue);
    expect(g.wrong, 1);
  });

  test('توزيع الدرجات يطابق المجموع', () {
    final q = scalePoints(sampleExam().items, 20);
    expect(q.fold<double>(0, (a, b) => a + b.points), closeTo(20, 0.001));
  });

  test('فك رمز QR من ملف HTML', () {
    final f = ScanAssembler().feed('DX1.AB12CD.abcd.1/1.z.q1ZKVrJSUHJ0MjRydlHSUVAqA3GdQKw8EOvG4htrb7beWK8AJMAMkEwiUKZayRAkbwTiG4FYJSCWMYiVkp9coVQL5BUDeZYGtQA');
    expect(f.status, ScanStatus.complete);
    expect(f.submission!.name, 'أحمد محمد');
    expect(f.submission!.answers['3'], 'docx');
    expect(f.submission!.variant, 'B');
  });

  test('رمز تالف', () {
    expect(ScanAssembler().feed('hello').status, ScanStatus.invalid);
  });

  // ---------- المرحلة 9: لوحة المتابعة والتنبيهات ----------
  DashboardData sampleDashboard({Map<String, String> settings = const {}}) {
    final students = <Student>[
      const Student(id: 1, cohortId: 1, number: 1, name: 'أحمد'),
      const Student(id: 2, cohortId: 1, number: 2, name: 'سارة'),
    ];
    final courses = <Course>[
      const Course(id: 10, cohortId: 1, idx: 1, name: 'الوورد',
          startDate: '2026-12-01', endDate: '2026-12-20'),
      const Course(id: 11, cohortId: 1, idx: 2, name: 'الإكسل',
          startDate: '2026-11-01', endDate: '2026-12-10'),
    ];
    return computeDashboard(
      students: students,
      courses: courses,
      attendanceByCourse: <int, List<Map<String, Object?>>>{
        10: <Map<String, Object?>>[
          for (var i = 1; i <= 3; i++)
            <String, Object?>{'student_id': 1, 'date': '2026-12-0$i', 'status': 'absent'},
          <String, Object?>{'student_id': 2, 'date': '2026-12-01', 'status': 'present'},
        ],
      },
      exams: <Exam>[
        Exam(courseId: 10, title: 'اختبار الوورد', date: '2026-12-21',
            duration: 30, total: 100, code: 'X1', shuffleB: true,
            items: const <Question>[], createdAt: ''),
      ],
      feeSummaries: <int, FeeSummary>{
        1: const FeeSummary(ownFee: null, cohortFee: 10000, discount: 0, paid: 4000),
        2: const FeeSummary(ownFee: null, cohortFee: 10000, discount: 0, paid: 10000),
      },
      payments: <Map<String, Object?>>[
        <String, Object?>{'date': '2026-12-05', 'amount': 4000},
        <String, Object?>{'date': '2026-11-05', 'amount': 10000},
      ],
      gradeRows: <Map<String, Object?>>[
        <String, Object?>{'course_id': 11, 'student_id': 2, 'score': 95},
      ],
      settings: settings,
      currency: 'ريال يمني',
      now: DateTime(2026, 12, 18), // جمعة
    );
  }

  test('مهام اليوم: الجمعة عطلة والاختبار القادم والأقساط', () {
    final d = sampleDashboard();
    expect(d.todayLecture, contains('الجمعة'));
    expect(d.nextExam, 'اختبار الوورد');
    expect(d.nextExamDetail, contains('بعد 3'));
    expect(d.dueCount, 1);
    expect(d.dueTotal, 6000);
  });

  test('التنبيهات: غياب ورسوم وانتهاء دورة ودرجات ناقصة', () {
    final d = sampleDashboard();
    final kinds = d.alerts.map((a) => a.kind).toSet();
    expect(kinds, containsAll(<DashAlertKind>[
      DashAlertKind.absence,
      DashAlertKind.fees,
      DashAlertKind.courseEnding,
      DashAlertKind.gradesMissing,
    ]));
    // حد غياب أعلى يلغي تنبيه الغياب
    final d2 = sampleDashboard(settings: const {'dash_absence_limit': '4'});
    expect(d2.alerts.any((a) => a.kind == DashAlertKind.absence), isFalse);
  });

  test('تجاهل وتأجيل التنبيه', () {
    final now = DateTime(2026, 12, 18);
    expect(alertHidden('a', const {'a': 'forever'}, now), isTrue);
    expect(alertHidden('a', const {'a': '2026-12-21'}, now), isTrue);
    expect(alertHidden('a', const {'a': '2026-12-17'}, now), isFalse);
    expect(alertHidden('b', const {'a': 'forever'}, now), isFalse);
    expect(parseAlertState('{"x":"forever"}')['x'], 'forever');
    expect(parseAlertState('تالف'), isEmpty);
  });

  test('الرسوم: حضور وتحصيل شهري', () {
    final d = sampleDashboard();
    expect(d.attendanceChart.length, 1);
    expect(d.attendanceChart.first.value, 25); // حاضر 1 من 4 محسوب
    expect(d.feesChart.length, 6);
    expect(d.feesChart.last.value, 4000); // ديسمبر
    expect(d.feesChart[4].value, 10000); // نوفمبر
    expect(d.gradeChart.length, 5);
  });

  test('رسالة النتيجة: معدل عند الاكتمال وتنبيه عند النقص', () {
    String rating(double v) => v >= 90 ? 'ممتاز' : v >= 80 ? 'جيد جداً' : 'مقبول';
    final full = buildResultMessage(
      studentName: 'طالب',
      institute: 'المعهد',
      courseNames: const ['وورد', 'إكسل'],
      scores: const [95, 85],
      rating: rating,
    );
    expect(full, contains('المعدل العام: 90.00%'));
    expect(full, contains('ممتاز'));
    final partial = buildResultMessage(
      studentName: 'طالب',
      institute: 'المعهد',
      courseNames: const ['وورد', 'إكسل'],
      scores: const [95, null],
      rating: rating,
    );
    expect(partial, contains('لم تُرصد بعد'));
    expect(partial, isNot(contains('المعدل العام:')));
  });

  // ---------- المرحلة 11: بنك أسئلة أذكى ----------
  Question bankQ(int id, String text,
          {String topic = '', int difficulty = 2, QType type = QType.mcq}) =>
      Question(
          id: id,
          courseId: 1,
          type: type,
          text: text,
          options: const <String>['أ', 'ب'],
          answer: '0',
          topic: topic,
          difficulty: difficulty);

  test('كشف المكرر تماماً والمتشابه عند الاستيراد', () {
    final bank = <Question>[
      bankQ(1, 'ما هو نظام التشغيل في الحاسوب؟'),
      bankQ(2, 'كيف تحفظ ملفاً في برنامج الوورد؟'),
    ];
    final imported = <Question>[
      bankQ(0, 'ما هو نظام التشغيل في الحاسوب'), // مكرر (ترقيم مختلف)
      bankQ(0, 'كيف تحفظ ملفا في برنامج الوورد بسرعة؟'), // متشابه
      bankQ(0, 'ما وظيفة ذاكرة الوصول العشوائي؟'), // جديد
      bankQ(0, 'ما وظيفة ذاكرة الوصول العشوائي؟'), // مكرر داخل النص
    ];
    final dups = findImportDuplicates(imported, bank);
    expect(dups.map((d) => d.index), containsAll(<int>[0, 1, 3]));
    expect(dups.firstWhere((d) => d.index == 0).exact, isTrue);
    expect(dups.firstWhere((d) => d.index == 0).matchInBank, isTrue);
    expect(dups.firstWhere((d) => d.index == 1).exact, isFalse);
    expect(dups.firstWhere((d) => d.index == 3).matchInBank, isFalse);
    expect(questionSimilarity('سؤال واحد', 'موضوع آخر تماماً'), lessThan(0.5));
  });

  test('إحصاء الصعوبة الفعلية من نتائج الاختبارات', () {
    final exam = Exam(
      id: 9,
      courseId: 1,
      title: 't',
      date: '',
      duration: 0,
      total: 10,
      code: 'X',
      shuffleB: false,
      createdAt: '',
      items: const <Question>[
        Question(id: 1, courseId: 1, type: QType.mcq, text: 'a', points: 2),
        Question(id: 2, courseId: 1, type: QType.essay, text: 'b', points: 5),
      ],
    );
    ExamResult r(int sid, Map<String, double?> earned) => ExamResult(
        examId: 9, studentId: sid, earned: earned, score: 0, scannedAt: '');
    final stats = computeQuestionStats(<Exam>[exam], <ExamResult>[
      r(1, <String, double?>{'1': 2, '2': 5}),
      r(2, <String, double?>{'1': 0, '2': null}), // مقالي غير مصحح
      r(3, <String, double?>{'1': 2, '2': 2.5}),
      // نتيجة يدوية بلا درجات لكل سؤال لا تُحسب
      const ExamResult(
          examId: 9, studentId: 4, score: 7, manual: true, scannedAt: ''),
    ]);
    expect(stats[1]!.attempts, 3);
    expect(stats[1]!.correctPercent, closeTo(66.67, 0.01));
    expect(stats[1]!.actualDifficulty, 2);
    expect(stats[2]!.attempts, 2);
    expect(stats[2]!.correctPercent, 50);
    expect(stats[2]!.averagePercent, 75);
  });

  test('التوليد المتوازن يوزع على الموضوعات والصعوبة', () {
    final pool = <Question>[
      for (var i = 0; i < 6; i++)
        bankQ(i + 1, 'وورد $i', topic: 'الوورد', difficulty: 1),
      for (var i = 0; i < 6; i++)
        bankQ(i + 11, 'إكسل $i', topic: 'الإكسل', difficulty: 3),
      for (var i = 0; i < 6; i++)
        bankQ(i + 21, 'إنترنت $i', topic: 'الإنترنت', difficulty: 2),
    ];
    final picked = pickBalanced(pool, 6, Random(42));
    expect(picked.length, 6);
    expect(topicDistribution(picked).values, everyElement(2));
    expect(difficultyDistribution(picked).values, everyElement(2));
    expect(pickBalanced(pool, 0, Random(1)), isEmpty);
    expect(pickBalanced(pool, 99, Random(1)).length, pool.length);
  });

  test('أقسام طباعة الاختبار بأسلوب النموذج الورقي', () {
    Question q(int id, QType t, String text) =>
        Question(id: id, courseId: 1, type: t, text: text, points: 2);
    final vq = <VQuestion>[
      VQuestion(q(1, QType.mcq, 'اختر'), const <int>[0, 1]),
      VQuestion(q(2, QType.essay, 'اذكر خطوات إنشاء مستند'), const <int>[]),
      VQuestion(q(3, QType.tf, 'عبارة'), const <int>[]),
      VQuestion(q(4, QType.essay, 'عرّف الحاسوب'), const <int>[]),
      VQuestion(q(5, QType.fill, 'أكمل ....'), const <int>[]),
      VQuestion(q(6, QType.essay, 'ما المقصود بالإنترنت؟'), const <int>[]),
    ];
    final sections = buildPrintSections(vq);
    expect(sections.map((s) => s.instruction).toList(), <String>[
      'عرّف ما يلي',
      'ضع علامة (√) أمام العبارة الصحيحة وعلامة (×) أمام العبارة الخاطئة',
      'اختر الإجابة الصحيحة',
      'أكمل الفراغات التالية',
      'أجب عن الأسئلة المباشرة التالية',
    ]);
    // التعريفات أولاً وبترتيبها، والمباشر أخيراً، ولا سؤال يضيع أو يتكرر
    expect(sections.first.items.map((v) => v.q.id).toList(), <int>[4, 6]);
    expect(sections.last.items.map((v) => v.q.id).toList(), <int>[2]);
    expect(
        sections.expand((s) => s.items).map((v) => v.q.id).toSet().length, 6);
    expect(isDefinitionQuestion('عرّف محرك البحث'), isTrue);
    expect(isDefinitionQuestion('اشرح وظيفة محرك البحث'), isFalse);
  });

  // ---------- المرحلة 12: حماية البيانات ----------
  test('SHA-256 والرقم السري بملح', () {
    // متجه اختبار معروف: SHA-256("abc")
    expect(sha256Hex('abc'.codeUnits),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    expect(isValidPin('1234'), isTrue);
    expect(isValidPin('123456'), isTrue);
    expect(isValidPin('123'), isFalse);
    expect(isValidPin('12أ4'), isFalse);
    final stored = hashPin('2468', saltHex: '00' * 16);
    expect(stored, startsWith('v1\$'));
    expect(stored.contains('2468'), isFalse);
    expect(verifyPin('2468', stored), isTrue);
    expect(verifyPin('2469', stored), isFalse);
    expect(verifyPin('2468', null), isFalse);
    expect(verifyPin('2468', 'تالف'), isFalse);
  });

  test('استحقاق النسخ الاحتياطي والتذكير', () {
    final now = DateTime(2026, 12, 18);
    expect(backupDue(const {}, now), isTrue); // لا نسخة بعد
    expect(backupReminderDue(const {}, now), isTrue);
    const recent = {'last_backup_at': '2026-12-15T10:00:00'};
    expect(backupDue(recent, now), isFalse);
    const old = {'last_backup_at': '2026-12-01T10:00:00'};
    expect(backupDue(old, now), isTrue);
    expect(backupReminderDue(
        {...old, 'backup_reminder_snooze': '2026-12-19T00:00:00'}, now),
        isFalse);
    expect(backupIntervalDays(const {'backup_interval_days': '3'}), 3);
    expect(backupIntervalDays(const {'backup_interval_days': '999'}), 90);
    expect(autoBackupEnabled(const {}), isTrue);
    expect(autoBackupEnabled(const {'backup_auto_enabled': '0'}), isFalse);
  });

  test('فحص ملف الاستعادة قبل لمس البيانات', () {
    const tables = ['cohorts', 'students', 'grade_records', 'audit_log'];
    final info = inspectBackup(
        '{"app":"diploma_assistant","exported_at":"2026-12-18",'
        '"tables":{"cohorts":[{"id":1}],"students":[{"id":1},{"id":2}]}}',
        tables);
    expect(info.counts['students'], 2);
    expect(info.counts['audit_log'], 0); // نسخة أقدم بلا سجل تعديلات مقبولة
    expect(() => inspectBackup('ليس json', tables), throwsFormatException);
    expect(
        () => inspectBackup(
            '{"app":"other","tables":{"cohorts":[{"id":1}]}}', tables),
        throwsFormatException);
    expect(
        () => inspectBackup(
            '{"app":"diploma_assistant","tables":{"cohorts":[],"students":[]}}',
            tables),
        throwsFormatException);
    expect(
        () => inspectBackup(
            '{"app":"diploma_assistant","tables":{"cohorts":[1]}}', tables),
        throwsFormatException);
  });

  test('أعمدة كشوفات PDF من اليمين إلى اليسار', () {
    // منطقياً: م، اسم الطالب، الدرجة — فيزيائياً تُرسم معكوسة
    // حتى يكون «م» أقصى اليمين والاسم بجانبه.
    expect(rtlPhysical(<String>['م', 'اسم الطالب', 'الدرجة']),
        <String>['الدرجة', 'اسم الطالب', 'م']);
    // عرض الاسم العريض يبقى تحت عموده بعد الانعكاس
    final widths = rtlFlexWidths(const <double>[0.8, 4.2, 1.2]);
    expect(widths[2], 0.8); // م أقصى اليمين (آخر مفتاح فيزيائي)
    expect(widths[1], 4.2); // الاسم
    expect(widths[0], 1.2); // الدرجة أقصى اليسار
  });

  test('نص مراجعة أسئلة الطالب المحفوظة', () {
    final exam = Exam(
      id: 1,
      courseId: 1,
      title: 'اختبار تجريبي',
      code: 'ABC123',
      date: '',
      duration: 0,
      shuffleB: false,
      createdAt: '',
      total: 10,
      items: <Question>[
        Question(
            id: 1,
            courseId: 1,
            type: QType.mcq,
            text: 'ما عاصمة اليمن؟',
            options: const <String>['صنعاء', 'عدن'],
            answer: '0',
            points: 5),
        Question(
            id: 2,
            courseId: 1,
            type: QType.tf,
            text: 'الشمس تشرق من الغرب',
            answer: 'false',
            points: 5),
      ],
    );
    final text = buildReviewText(
      exam: exam,
      studentName: 'طالب',
      result: const ExamResult(
        examId: 1,
        studentId: 1,
        answers: <String, String>{'1': '1', '2': 'f'},
        earned: <String, double?>{'1': 0, '2': 5},
        score: 5,
        scannedAt: '2026-12-18',
      ),
    );
    expect(text, contains('إجابتك: عدن'));
    expect(text, contains('الإجابة الصحيحة: صنعاء'));
    expect(text, contains('إجابتك: خطأ'));
    expect(text, isNot(contains('الإجابة الصحيحة: خطأ')));
  });

  test('البحث الشامل: توحيد عربي ووضع الطالب يخفي الاختبارات والهاتف', () {
    final students = <Student>[
      const Student(
          id: 1, cohortId: 1, number: 7, name: 'أحمد الشريف', phone: '777123456'),
      const Student(id: 2, cohortId: 1, number: 8, name: 'سارة محمد'),
    ];
    final courses = <Course>[
      const Course(id: 1, cohortId: 1, idx: 1, name: 'الإنترنت', hours: 6),
    ];
    final exams = <Exam>[
      const Exam(
        id: 1,
        courseId: 1,
        title: 'اختبار الإنترنت النهائي',
        code: 'NET01',
        date: '2026-12-20',
        duration: 45,
        total: 100,
        shuffleB: false,
        items: <Question>[],
        createdAt: '',
      ),
    ];
    final questions = <Question>[
      const Question(
          id: 1,
          courseId: 1,
          type: QType.mcq,
          text: 'ما وظيفة محرك البحث؟',
          topic: 'البحث'),
    ];
    final idx = GlobalSearchIndex.build(
      students: students,
      courses: courses,
      exams: exams,
      questions: questions,
      studentMode: false,
    );
    // همزة مختلفة ورقم عربي يطابقان
    expect(idx.search('احمد').first.kind, SearchKind.student);
    expect(idx.search('٧٧٧').first.id, 1);
    expect(idx.search('محرك البحث').first.kind, SearchKind.question);
    expect(idx.search('الانترنت').map((h) => h.kind),
        containsAll(<SearchKind>[SearchKind.course, SearchKind.exam]));

    final studentIdx = GlobalSearchIndex.build(
      students: students,
      courses: courses,
      exams: exams,
      questions: questions,
      studentMode: true,
    );
    // لا اختبارات ولا هاتف في وضع عرض الطالب
    expect(studentIdx.search('الانترنت').map((h) => h.kind),
        isNot(contains(SearchKind.exam)));
    expect(studentIdx.search('777'), isEmpty);
    expect(studentIdx.search('احمد').first.subtitle, isNot(contains('777')));
  });

  test('بطاقة طالب QR: فك الرمز ورفض العبث ورمز الاختبار', () {
    const s = Student(id: 42, cohortId: 3, number: 7, name: 'طالب');
    final payload = studentCardPayload(s);
    final ref = parseStudentCardPayload(payload);
    expect(ref?.cohortId, 3);
    expect(ref?.studentId, 42);
    expect(ref?.number, 7);
    // تغيير رقم الطالب يكسر رقم التحقق
    expect(parseStudentCardPayload(payload.replaceFirst(':42:', ':43:')),
        isNull);
    // رمز اختبار إلكتروني ليس بطاقة طالب
    expect(parseStudentCardPayload('DIP1|ABC123|A|1|t,f'), isNull);
    expect(parseStudentCardPayload(''), isNull);
  });

  test('ترتيب الاختصارات: قراءة آمنة ونقل بالسحب', () {
    expect(parseShortcutOrder(null), defaultShortcutOrder);
    expect(parseShortcutOrder('fees,search,fees,unknown').take(2),
        <String>['fees', 'search']);
    expect(parseShortcutOrder('fees').length, defaultShortcutOrder.length);
    // سحب الأول إلى موضع الثالث بمعنى ReorderableListView
    final moved = moveShortcut(
        const <String>['a', 'b', 'c', 'd'], 0, 3);
    expect(moved, <String>['b', 'c', 'a', 'd']);
    expect(serializeShortcutOrder(moved), 'b,c,a,d');
    // الحساسة معروفة حتى تُخفى في وضع الطالب مهما كان الترتيب
    expect(sensitiveShortcuts, containsAll(<String>['fees', 'exams', 'backup']));
  });

  test('المرحلة 14: قوالب الهوية واتجاهاتها وQR الحضور نفسه', () {
    expect(<int>[1, 2, 3].map(idTemplateIsPortrait), everyElement(isFalse));
    expect(<int>[4, 5, 6].map(idTemplateIsPortrait), everyElement(isTrue));
    expect(idCardW, greaterThan(idCardH));
    const s = Student(cohortId: 2, number: 7, name: 'طالب تجريبي');
    // البطاقة تحمل رمز الحضور نفسه فيُمسح كما في المرحلة 13.
    expect(parseStudentCardPayload(studentCardPayload(s))?.number, 7);
  });

  test('المرحلة 15: ورقة الكوز حتمية ومتوازنة ومفتاحها صحيح', () {
    final items = <Question>[
      for (var i = 0; i < 8; i++)
        Question(
          id: i + 1,
          courseId: 1,
          type: QType.mcq,
          text: 'سؤال اختيار $i',
          options: const <String>['أ', 'ب', 'ج', 'د'],
          answer: '${i % 4}',
          topic: 'موضوع ${i % 2}',
        ),
      for (var i = 0; i < 2; i++)
        Question(
          id: 20 + i,
          courseId: 1,
          type: QType.tf,
          text: 'سؤال صح خطأ $i',
          answer: i == 0 ? 'true' : 'false',
        ),
    ];
    final exam = Exam(
      id: 5,
      courseId: 1,
      title: 'كوز',
      date: '2026-12-18',
      duration: 10,
      total: 10,
      code: 'QZTEST',
      shuffleB: false,
      items: items,
      createdAt: '',
    );
    final a = buildPaper(exam, 42);
    final b = buildPaper(exam, 42);
    // حتمية: إعادة الطباعة تطابق الأصل سؤالاً وخياراً
    expect(a.map((p) => p.question.id).toList(),
        b.map((p) => p.question.id).toList());
    expect(a.map((p) => p.displayOrder.join()).toList(),
        b.map((p) => p.displayOrder.join()).toList());
    // فقاعة الإجابة الصحيحة تحوَّل لإجابة التصحيح الأصلية
    for (final p in a) {
      expect(p.answerForBubble(p.correctBubble), p.question.answer);
    }
    // توازن مواضع الصحيحة في الاختيار: 8 أسئلة على 4 مواضع
    final mcq = a.where((p) => p.question.type == QType.mcq).toList();
    for (var slot = 0; slot < 4; slot++) {
      expect(mcq.where((p) => p.correctBubble == slot).length, 2);
    }
    // طالب آخر ترتيبه مختلف غالباً
    final c = buildPaper(exam, 43);
    expect(
        c.map((p) => p.question.id).join() ==
            a.map((p) => p.question.id).join(),
        isFalse);
    // باركود الورقة يفك ويرفض العبث
    final ref = parseQuizPayload(quizPayload(5, 42));
    expect(ref?.examId, 5);
    expect(ref?.studentId, 42);
    expect(parseQuizPayload('DIPQUIZ1:5:42:00'), isNull);
    expect(parseQuizPayload('DIPSTU1:1:2:3:04'), isNull);
  });

  test('المرحلة 15: اختيار الكوز ونقاط الضعف وتقدم الخطة', () {
    final pool = <Question>[
      for (var i = 0; i < 6; i++)
        Question(
            id: i + 1,
            courseId: 1,
            type: QType.mcq,
            text: 'س$i',
            options: const <String>['أ', 'ب'],
            answer: '0',
            topic: i.isEven ? 'الشبكات' : 'الويندوز'),
      const Question(
          id: 99, courseId: 1, type: QType.essay, text: 'مقالي', answer: ''),
    ];
    expect(pool.where(isQuizEligible).length, 6);
    expect(
        pool.where((q) => questionMatchesTopics(q, <String>['الشبكات'])).length,
        3);
    final picked = pickQuizQuestions(pool, 4, random: Random(7));
    expect(picked.length, 4);
    expect(picked.map((q) => q.id).toSet().length, 4);
    // تناوب المواضيع: موضوعان ممثلان
    expect(picked.map((q) => q.topic).toSet().length, 2);

    const topics = <CourseTopic>[
      CourseTopic(id: 1, courseId: 1, title: 'أ', status: TopicStatus.done),
      CourseTopic(
          id: 2, courseId: 1, title: 'ب', status: TopicStatus.inProgress),
      CourseTopic(id: 3, courseId: 1, title: 'ج'),
      CourseTopic(id: 4, courseId: 1, title: 'د'),
    ];
    expect(planProgress(topics), 0.375);
    const log = LectureLog(
        courseId: 1, date: '2026-12-18', fromTopicId: 2, toTopicId: 3);
    expect(log.topicsIn(topics).map((t) => t.id).toList(), <int>[2, 3]);
  });

  test('المرحلة 15: قرار قراءة الفقاعات والتحويل المنظوري', () {
    expect(decideRow(<double>[80, 5, 3, 2]).chosen, 0);
    expect(decideRow(<double>[80, 5, 3, 2]).ambiguous, isFalse);
    expect(decideRow(<double>[4, 6, 3, 2]).chosen, isNull);
    expect(decideRow(<double>[70, 65, 3, 2]).ambiguous, isTrue);
    expect(decideRow(<double>[35, 5, 3, 2]).ambiguous, isTrue);
    final hom = Homography.fromPoints(
      quizMarkCenters(),
      const <(double, double)>[(50, 40), (550, 60), (530, 760), (70, 740)],
    );
    expect(hom, isNotNull);
    final (x, y) = hom!.map(quizMarkCenters().first.$1,
        quizMarkCenters().first.$2);
    expect(x, closeTo(50, 0.01));
    expect(y, closeTo(40, 0.01));
  });

  test('المرحلة 15: قراءة تظليل من صورة صناعية بعلامات زوايا', () {
    // ورقة صناعية 600×848: علامات زوايا وفقاعات مظللة معروفة
    const w = 600;
    const h = 848;
    final gray = Uint8List(w * h)..fillRange(0, w * h, 255);
    void fillRect(int x0, int y0, int x1, int y1) {
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          gray[y * w + x] = 0;
        }
      }
    }

    void disc(double cx, double cy, double r, int v) {
      for (var y = (cy - r).floor(); y <= (cy + r).ceil(); y++) {
        for (var x = (cx - r).floor(); x <= (cx + r).ceil(); x++) {
          final dx = x - cx;
          final dy = y - cy;
          if (dx * dx + dy * dy <= r * r &&
              x >= 0 && x < w && y >= 0 && y < h) {
            gray[y * w + x] = v;
          }
        }
      }
    }

    void ring(double cx, double cy, double r) {
      for (var y = (cy - r - 2).floor(); y <= (cy + r + 2).ceil(); y++) {
        for (var x = (cx - r - 2).floor(); x <= (cx + r + 2).ceil(); x++) {
          final d = sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy));
          if ((d - r).abs() < 1.2 && x >= 0 && x < w && y >= 0 && y < h) {
            gray[y * w + x] = 0;
          }
        }
      }
    }

    for (final (nx, ny) in quizMarkCenters()) {
      final cx = (nx * w).round();
      final cy = (ny * h).round();
      fillRect(cx - 13, cy - 13, cx + 13, cy + 13);
    }
    const counts = <int>[4, 4, 2, 4];
    const answers = <int>[2, 0, 1, -1]; // الأخير بلا إجابة
    for (var row = 0; row < counts.length; row++) {
      for (var opt = 0; opt < counts[row]; opt++) {
        final (nx, ny) = quizBubbleCenter(counts.length, row, opt,
            bubbleCount: counts[row]);
        ring(nx * w, ny * h, 14);
        if (answers[row] == opt) disc(nx * w, ny * h, 13, 30);
      }
    }
    final result = readQuizBubbles(gray, w, h, counts);
    expect(result.markersFound, isTrue, reason: result.error ?? '');
    expect(result.rows.map((r) => r.chosen).toList(),
        <int?>[2, 0, 1, null]);
  });

  test('المرحلة 17: علامات الزوايا بهامش آمن من القص والفقاعات', () {
    // حافة المربع لا تقل عن 22 نقطة (7.8مم) من خط القص حتى لا
    // تُقصّ العلامة عند قص الربع (صورة ورقة فعلية).
    expect(quizMarkInset - quizMarkSize / 2, greaterThanOrEqualTo(22));
    expect(quizMaxQuestions, 8);
    // فقاعة الخيار الأول في آخر سؤال (10 أسئلة) لا تلامس مربع
    // الزاوية السفلى اليمنى أفقياً ولا عمودياً.
    final (nx, ny) = quizBubbleCenter(10, 9, 0);
    final bubbleRight = nx * quizSlipW + quizBubbleRadius;
    final markLeft = quizSlipW - quizMarkInset - quizMarkSize / 2;
    expect(bubbleRight, lessThan(markLeft));
    final bubbleBottom = ny * quizSlipH + quizBubbleRadius;
    final markTop = quizSlipH - quizMarkInset - quizMarkSize / 2;
    expect(bubbleBottom, lessThan(markTop));
    // اختصار خطة المحاضرات حساس ومخفي في وضع عرض الطالب.
    expect(sensitiveShortcuts.contains('lectures'), isTrue);
    expect(defaultShortcutOrder.where((id) => id == 'lectures').length, 1);
  });

  test('المرحلة 17: علامة سفلية مندمجة مع حدود تُوجد بكثافة الزاوية', () {
    // محاكاة الصورة الفعلية: العلامتان السفليتان متصلتان بخطوط
    // حدود أفقية وعمودية فليستا مكوّنين معزولين.
    const w = 600;
    const h = 848;
    final gray = Uint8List(w * h)..fillRange(0, w * h, 255);
    void fillRect(int x0, int y0, int x1, int y1) {
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          gray[y * w + x] = 0;
        }
      }
    }

    final centers = quizMarkCenters();
    for (final (nx, ny) in centers) {
      final cx = (nx * w).round();
      final cy = (ny * h).round();
      fillRect(cx - 16, cy - 16, cx + 16, cy + 16);
    }
    final bl = centers[3];
    final br = centers[2];
    final blx = (bl.$1 * w).round(), bly = (bl.$2 * h).round();
    final brx = (br.$1 * w).round(), bry = (br.$2 * h).round();
    // خط حد أفقي يصل العلامتين وخطوط عمودية تصعد منهما.
    fillRect(blx, bly - 40, brx, bly - 37);
    fillRect(blx - 2, bly - 120, blx + 1, bly);
    fillRect(brx - 1, bry - 120, brx + 2, bry);
    final found = findCornerMarkers(gray, w, h);
    expect(found, isNotNull);
    expect(found![3].$1, closeTo(blx, 6));
    expect(found[3].$2, closeTo(bly, 6));
    expect(found[2].$1, closeTo(brx, 6));
    expect(found[2].$2, closeTo(bry, 6));
  });

  test('المرحلة 16: فقاعات صح/خطأ تتوزع على العرض والاختيار كما كان', () {
    // اختيار من أربعة: المواضع نفسها كما في 15ب تماماً.
    final (mx, _) = quizBubbleCenter(10, 0, 0);
    expect(mx * quizSlipW, closeTo(quizOptionsRight - 11, 0.01));
    // صح/خطأ: الفقاعة الثانية في النصف الأيسر لا متكدسة يميناً،
    // والأولى في موضعها الأيمن نفسه، وكلتاهما داخل الورقة.
    final (tx0, _) = quizBubbleCenter(10, 0, 0, bubbleCount: 2);
    final (tx1, _) = quizBubbleCenter(10, 0, 1, bubbleCount: 2);
    expect(tx0, closeTo(mx, 0.0001));
    expect(tx1 * quizSlipW, lessThan(quizSlipW / 2));
    expect(tx1 * quizSlipW - quizBubbleRadius, greaterThan(quizMarkInset));
  });
}
