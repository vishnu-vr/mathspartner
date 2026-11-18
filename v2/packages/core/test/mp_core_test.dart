import 'package:flutter_test/flutter_test.dart';
import 'package:mp_core/mp_core.dart';

QuizBundle bundle({bool withAnswers = true, bool showAnswers = true, int? duration = 600}) => QuizBundle(
  quizId: 'quiz',
  title: 'Sample',
  durationSeconds: duration,
  showAnswers: showAnswers,
  questions: [
    for (var n = 1; n <= 4; n++)
      QuizQuestion(
        id: 'q$n',
        sectionLabel: n <= 2 ? 'A' : 'B',
        body: 'Question $n',
        correctOptionId: withAnswers ? 'q$n-o1' : null,
        explanation: 'Because',
        options: [for (var o = 1; o <= 4; o++) QuizOption(id: 'q$n-o$o', body: 'Option $o')],
      ),
  ],
);

void main() {
  group('gradeOnDevice', () {
    AttemptResult grade(Map<String, String?> answers, {QuizBundle? b, int seconds = 300}) => gradeOnDevice(
      bundle: b ?? bundle(),
      answers: answers,
      clientAttemptId: 'c1',
      startedAt: DateTime.utc(2026, 1, 1),
      durationSeconds: seconds,
    );

    test('matches the server: 2 correct, 1 wrong, 1 skipped is 1.67', () {
      final r = grade({'q1': 'q1-o1', 'q2': 'q2-o1', 'q3': 'q3-o2', 'unknown': 'x'});
      expect(r.score, 1.67);
      expect([r.correctCount, r.wrongCount, r.skippedCount, r.totalCount], [2, 1, 1, 4]);
      expect(r.gradedOnDevice, isTrue);
      expect(r.mode, AttemptMode.practice);
    });

    test('an option from another question counts as skipped', () {
      final r = grade({'q1': 'q2-o1'});
      expect([r.correctCount, r.wrongCount, r.skippedCount], [0, 0, 4]);
      expect(r.answers!.first.selectedOptionId, isNull);
    });

    test('breaks the score down by section', () {
      final r = grade({'q1': 'q1-o1', 'q2': 'q2-o3', 'q3': 'q3-o1', 'q4': 'q4-o1'});
      expect(r.sections.map((s) => s.sectionLabel), ['A', 'B']);
      expect(r.sections[0].score, 0.67);
      expect(r.sections[1].score, 2);
    });

    test('all wrong gives a negative score', () {
      final r = grade({for (var n = 1; n <= 4; n++) 'q$n': 'q$n-o2'});
      expect(r.score, -1.32);
    });

    test('caps the time at the quiz duration', () {
      expect(grade({}, seconds: 9999).durationSeconds, 600);
      expect(grade({}, seconds: 9999, b: bundle(duration: null)).durationSeconds, 9999);
      expect(grade({}, seconds: -5).durationSeconds, 0);
    });

    test('hides the review when the quiz hides answers', () {
      expect(grade({}, b: bundle(showAnswers: false)).answers, isNull);
    });

    test('refuses a bundle without answers', () {
      expect(() => grade({}, b: bundle(withAnswers: false)), throwsStateError);
    });
  });

  test('scoreFor rounds like the database', () {
    expect(scoreFor(2, 1, 0.33), 1.67);
    expect(scoreFor(0, 3, 0.33), -0.99);
    expect(scoreFor(10, 0, 0.33), 10);
    expect(scoreFor(1, 1, 0.25), 0.75);
  });

  test('formatting', () {
    expect(formatDuration(0), '0:00');
    expect(formatDuration(65), '1:05');
    expect(formatDuration(3725), '1:02:05');
    expect(formatScore(4), '4');
    expect(formatScore(1.67), '1.67');
    expect(formatScore(-0.5), '-0.5');
    expect(formatScore(null), '-');
  });

  group('models', () {
    test('QuizBundle survives a round trip through JSON (offline storage)', () {
      final copy = QuizBundle.fromJson(bundle().toJson());
      expect(copy.questions.length, 4);
      expect(copy.questions[2].correctOptionId, 'q3-o1');
      expect(copy.questions[2].options[3].body, 'Option 4');
      expect(copy.negativeMark, 0.33);
      expect(copy.hasAnswers, isTrue);
    });

    test('QuizBundle reads the database function output', () {
      final b = QuizBundle.fromJson({
        'quiz_id': 'z',
        'title': 'Ranked',
        'duration_seconds': null,
        'negative_mark': 0.33,
        'ranked': true,
        'allow_offline': false,
        'show_answers': false,
        'description': '',
        'solution_pdf_path': null,
        'updated_at': '2026-11-19T10:00:00+00:00',
        'questions': [
          {
            'id': 'q',
            'section_label': '',
            'body': 'ശരിയായത്?',
            'image_path': null,
            'correct_option_id': null,
            'explanation': null,
            'options': [
              {'id': 'a', 'body': 'ഒന്ന്'},
              {'id': 'b', 'body': 'രണ്ട്'},
            ],
          },
        ],
      });
      expect(b.ranked, isTrue);
      expect(b.hasAnswers, isFalse);
      expect(b.questions.single.body, 'ശരിയായത്?');
    });

    test('AttemptResult reads both the function output and a table row', () {
      final fromFunction = AttemptResult.fromJson({
        'attempt_id': 'a1',
        'client_attempt_id': 'c1',
        'quiz_id': 'z',
        'mode': 'ranked',
        'started_at': '2026-11-19T10:00:00+00:00',
        'submitted_at': '2026-11-19T10:05:00+00:00',
        'duration_seconds': 300,
        'score': 4,
        'correct_count': 4,
        'wrong_count': 0,
        'skipped_count': 0,
        'total_count': 4,
        'counts_for_rank': true,
        'sections': [
          {'section_label': 'A', 'correct_count': 2, 'wrong_count': 0, 'skipped_count': 0, 'score': 2},
        ],
      });
      expect(fromFunction.attemptId, 'a1');
      expect(fromFunction.score, 4.0);
      expect(fromFunction.answers, isNull);
      expect(fromFunction.sections.single.score, 2.0);

      final fromRow = AttemptResult.fromJson({
        'id': 'a2',
        'client_attempt_id': 'c2',
        'quiz_id': 'z',
        'mode': 'practice',
        'started_at': '2026-11-19T10:00:00+00:00',
        'score': 1.67,
        'quiz': {
          'lesson': {'title': 'Articles 1'},
        },
      });
      expect(fromRow.attemptId, 'a2');
      expect(fromRow.quizTitle, 'Articles 1');
    });

    test('StartedAttempt works out the time left from the server clock', () {
      final s = StartedAttempt.fromJson({
        'attempt_id': 'a',
        'client_attempt_id': 'c',
        'started_at': '2026-11-19T10:00:00+00:00',
        'server_now': '2026-11-19T10:04:00+00:00',
        'duration_seconds': 600,
      });
      expect(s.secondsLeft, 360);
    });

    test('CourseOutline walks the tree', () {
      final outline = CourseOutline(
        sections: const [
          Section(id: 's1', courseId: 'c', title: 'English', position: 2),
          Section(id: 's2', courseId: 'c', title: 'Articles', parentId: 's1'),
          Section(id: 's3', courseId: 'c', title: 'Maths', position: 1),
        ],
        lessons: const [
          Lesson(id: 'l1', courseId: 'c', sectionId: 's2', kind: LessonKind.quiz, title: 'B quiz', position: 1),
          Lesson(id: 'l2', courseId: 'c', sectionId: 's2', kind: LessonKind.quiz, title: 'A quiz', position: 1),
          Lesson(id: 'l3', courseId: 'c', kind: LessonKind.youtube, title: 'Intro'),
        ],
      );
      expect(outline.sectionsIn(null).map((s) => s.title), ['Maths', 'English']);
      expect(outline.lessonsIn('s2').map((l) => l.title), ['A quiz', 'B quiz']);
      expect(outline.lessonsIn(null).single.id, 'l3');
      expect(outline.subtreeOf('s1'), {'s1', 's2'});
      expect(outline.lessonCountUnder('s1'), 2);
    });
  });

  group('question import', () {
    test('reads rows pasted from a spreadsheet (tabs)', () {
      final r = parseQuestions(
        'Question\tA\tB\tC\tD\tCorrect\tSection\tExplanation\n'
        'Pick one\ta\tan\tthe\tnone\t2\tGrammar\tBecause of the vowel\n'
        'ശരിയായത്?\tഒന്ന്\tരണ്ട്\tമൂന്ന്\tനാല്\tC\n',
      );
      expect(r.errors, isEmpty);
      expect(r.questions.length, 2);
      expect(r.questions[0].options.indexWhere((o) => o.isCorrect), 1);
      expect(r.questions[0].sectionLabel, 'Grammar');
      expect(r.questions[0].explanation, 'Because of the vowel');
      expect(r.questions[1].options.indexWhere((o) => o.isCorrect), 2);
      expect(r.questions.every((q) => q.problem == null), isTrue);
    });

    test('reads CSV with quoted commas, quotes and line breaks', () {
      final r = parseQuestions('"Which, of these?","say ""hi""","two\nlines",c,d,say "hi"\n');
      expect(r.errors, isEmpty);
      final q = r.questions.single;
      expect(q.body, 'Which, of these?');
      expect(q.options[0].body, 'say "hi"');
      expect(q.options[1].body, 'two\nlines');
      expect(q.options[0].isCorrect, isTrue);
    });

    test('the correct column accepts number, letter or text, text first', () {
      int correct(String row) => parseQuestions(row).questions.single.options.indexWhere((o) => o.isCorrect);
      expect(correct('Q\t1\t2\t3\t4\t3'), 2);
      expect(correct('Q\t5\t6\t7\t8\t3'), 2);
      expect(correct('Q\t5\t6\t7\t8\t6'), 1); // the option whose text is "6", not a sixth option
      expect(correct('Q\tw\tx\ty\tz\tB'), 1);
      expect(correct('Q\tw\tx\ty\tz\t(d)'), 3);
      expect(correct('Q\tw\tx\ty\tz\tX'), 1);
    });

    test('reports bad rows with their row number and keeps the good ones', () {
      final r = parseQuestions(
        'Good\ta\tb\tc\td\t1\n'
        'Too short\ta\tb\n'
        'No such answer\ta\tb\tc\td\t9\n'
        '\ta\tb\tc\td\t1\n'
        'Empty option\ta\t\tc\td\t1\n',
      );
      expect(r.questions.length, 1);
      expect(r.errors.length, 4);
      expect(r.errors[0], startsWith('Row 2:'));
      expect(r.errors[1], contains('"9"'));
    });

    test('DraftQuestion validation and JSON shape', () {
      final q = DraftQuestion(body: ' Q ', options: [DraftOption(body: ' a ', isCorrect: true), DraftOption(body: 'b')]);
      expect(q.problem, isNull);
      expect(q.toJson(), {
        'body': 'Q',
        'section_label': '',
        'explanation': '',
        'image_path': null,
        'options': [
          {'body': 'a', 'is_correct': true},
          {'body': 'b', 'is_correct': false},
        ],
      });
      expect(DraftQuestion(body: 'Q').problem, 'An option is empty.');
      q.options[1].isCorrect = true;
      expect(q.problem, 'Only one option can be correct.');
    });
  });

  test('parseYoutubeId', () {
    expect(parseYoutubeId('dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
    expect(parseYoutubeId('https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PL1'), 'dQw4w9WgXcQ');
    expect(parseYoutubeId('https://www.youtube.com/watch?list=PL1&v=dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
    expect(parseYoutubeId('https://youtu.be/dQw4w9WgXcQ?t=10'), 'dQw4w9WgXcQ');
    expect(parseYoutubeId('<iframe width="560" src="https://www.youtube.com/embed/dQw4w9WgXcQ?si=x" ></iframe>'), 'dQw4w9WgXcQ');
    expect(parseYoutubeId('https://example.com/video'), isNull);
  });
}
