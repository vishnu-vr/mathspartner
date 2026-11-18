// Exercises the repositories against a real local Supabase (`npx supabase start`).
// Skipped unless SUPABASE_SERVICE_KEY is set:
//   SUPABASE_SERVICE_KEY=$(npx supabase status -o json | jq -r .SERVICE_ROLE_KEY) flutter test test/integration
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mp_core/mp_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final env = Platform.environment;
  final serviceKey = env['SUPABASE_SERVICE_KEY'];
  final url = env['SUPABASE_URL'] ?? 'http://127.0.0.1:54321';
  final publicKey = env['SUPABASE_KEY'] ?? 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH';

  if (serviceKey == null) {
    test('local Supabase', () {}, skip: 'set SUPABASE_SERVICE_KEY to run');
    return;
  }

  final run = DateTime.now().microsecondsSinceEpoch;
  const password = 'correct-horse-battery';
  late SupabaseClient service, adminClient, ashaClient, binuClient;
  late AdminRepository admin;
  late Course course;
  late Lesson practice, ranked, video, pdf;

  SupabaseClient client(String key) => SupabaseClient(url, key, authOptions: const AuthClientOptions(autoRefreshToken: false, authFlowType: AuthFlowType.implicit));

  Future<SupabaseClient> signUp(String name) async {
    final c = client(publicKey);
    final response = await c.auth.signUp(email: '$name-$run@test.local', password: password, data: {'full_name': name});
    expect(response.session, isNotNull, reason: 'local Supabase should not require email confirmation');
    return c;
  }

  List<DraftQuestion> questions(int count) => [
    for (var n = 1; n <= count; n++)
      DraftQuestion(
        body: 'ചോദ്യം $n',
        sectionLabel: n <= count ~/ 2 ? 'A' : 'B',
        explanation: 'Because $n',
        options: [for (var o = 1; o <= 4; o++) DraftOption(body: 'Option $o', isCorrect: o == 1)],
      ),
  ];

  /// Answers by option position (1-4, or null to skip), in question order.
  Map<String, String?> answer(QuizBundle b, List<int?> picks) => {
    for (final (i, q) in b.questions.indexed)
      q.id: picks[i] == null ? null : q.options[picks[i]! - 1].id,
  };

  setUpAll(() async {
    service = client(serviceKey);
    adminClient = await signUp('Admin');
    await service.from('profiles').update({'role': 'admin'}).eq('id', adminClient.auth.currentUser!.id);
    ashaClient = await signUp('Asha');
    binuClient = await signUp('Binu');
    admin = AdminRepository(adminClient);
  });

  tearDownAll(() async {
    await service.from('courses').delete().eq('id', course.id);
    for (final c in [adminClient, ashaClient, binuClient]) {
      await service.auth.admin.deleteUser(c.auth.currentUser!.id);
      await c.dispose();
    }
    await service.dispose();
  });

  test('admin builds a course', () async {
    course = await admin.saveCourse(title: 'LDC $run', description: 'Test course', published: true);
    final english = await admin.addSection(courseId: course.id, title: 'English', position: 1);
    final grammar = await admin.addSection(courseId: course.id, parentId: english.id, title: 'Grammar');
    final maths = await admin.addSection(courseId: course.id, title: 'Maths', position: 2);

    practice = await admin.saveLesson(courseId: course.id, sectionId: grammar.id, kind: LessonKind.quiz, title: 'Practice quiz');
    ranked = await admin.saveLesson(courseId: course.id, sectionId: grammar.id, kind: LessonKind.quiz, title: 'Ranked test');
    video = await admin.saveLesson(
      courseId: course.id,
      kind: LessonKind.youtube,
      title: 'Intro video',
      youtubeVideoId: parseYoutubeId('https://youtu.be/dQw4w9WgXcQ'),
    );
    pdf = await admin.saveLesson(courseId: course.id, kind: LessonKind.pdf, title: 'Notes');
    final path = FileStore.pathFor(pdf.id, 'my notes (1).pdf');
    expect(path, 'lessons/${pdf.id}/my_notes_1_.pdf');
    await FileStore(adminClient).upload(path, Uint8List.fromList('%PDF-1.4 test'.codeUnits), contentType: 'application/pdf');
    pdf = await admin.saveLesson(id: pdf.id, courseId: course.id, kind: LessonKind.pdf, title: 'Notes', filePath: path);

    final saved = await admin.saveQuiz(
      lessonId: practice.id,
      settings: {'duration_seconds': 600, 'description': 'Practice', 'ranked': false, 'allow_offline': true},
      questions: questions(4),
    );
    expect(saved.questions.length, 4);
    expect(saved.hasAnswers, isTrue);
    expect(saved.questions.first.body, 'ചോദ്യം 1');

    await admin.saveQuiz(
      lessonId: ranked.id,
      settings: {'duration_seconds': 300, 'ranked': true, 'allow_offline': false, 'show_answers': false},
      questions: questions(4),
    );

    // Editing: keep question 1 (changed), drop the rest, add one.
    final edit = [
      DraftQuestion(
        id: saved.questions.first.id,
        body: 'Edited',
        options: [
          for (final o in saved.questions.first.options)
            DraftOption(id: o.id, body: o.body, isCorrect: o.id == saved.questions.first.correctOptionId),
        ],
      ),
      ...questions(3),
    ];
    final edited = await admin.saveQuiz(lessonId: practice.id, settings: {}, questions: edit);
    expect(edited.questions.length, 4);
    expect(edited.questions.first.id, saved.questions.first.id);
    expect(edited.questions.first.body, 'Edited');
    expect(edited.durationSeconds, 600, reason: 'settings not sent keep their value');

    // Moving a folder with children to another parent keeps everything attached.
    await admin.moveSection(grammar.id, courseId: course.id, parentId: maths.id);
    final outline = await ContentRepository(adminClient).outline(course.id);
    expect(outline.sectionsIn(maths.id).single.title, 'Grammar');
    expect(outline.lessonCountUnder(maths.id), 2);
    expect(outline.sectionsIn(null).map((s) => s.title), ['English', 'Maths']);

    await admin.reorder('sections', [maths.id, english.id]);
    expect((await ContentRepository(adminClient).outline(course.id)).sectionsIn(null).map((s) => s.title), ['Maths', 'English']);

    await admin.addAnnouncement(title: 'New test $run', body: 'Ranked test is open', courseId: course.id);
  });

  test('student reads content, with answers only for practice', () async {
    final content = ContentRepository(ashaClient);
    expect((await content.myProfile())!.fullName, 'Asha');
    expect((await content.courses()).any((c) => c.id == course.id), isTrue);

    final outline = await content.outline(course.id);
    expect(outline.lessons.length, 4);
    expect(outline.lessonsIn(null).map((l) => l.title).toSet(), {'Intro video', 'Notes'});
    expect((await content.lesson(video.id))!.youtubeVideoId, 'dQw4w9WgXcQ');

    final p = await content.quizBundle(practice.id);
    expect(p.title, 'Practice quiz');
    expect(p.hasAnswers, isTrue);
    expect(p.questions.last.explanation, isNotEmpty);
    final r = await content.quizBundle(ranked.id);
    expect(r.ranked, isTrue);
    expect(r.questions.length, 4);
    expect(r.questions.every((q) => q.correctOptionId == null && q.explanation == null), isTrue);

    expect(String.fromCharCodes(await FileStore(ashaClient).download(pdf.filePath!)), '%PDF-1.4 test');
    expect(await FileStore(ashaClient).signedUrl(pdf.filePath!), contains('token='));
    expect((await content.announcements()).any((a) => a.title == 'New test $run'), isTrue);
  });

  test('student cannot change content or upload files', () async {
    final intruder = AdminRepository(ashaClient);
    await expectLater(intruder.saveCourse(title: 'Hacked'), throwsA(isA<PostgrestException>()));
    await expectLater(
      intruder.saveQuiz(lessonId: practice.id, settings: {}, questions: questions(1)),
      throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '42501')),
    );
    await expectLater(
      FileStore(ashaClient).upload('lessons/${pdf.id}/x.pdf', Uint8List(1), contentType: 'application/pdf'),
      throwsA(isA<StorageException>()),
    );
    await admin.setLessonPublished(video.id, false);
    expect(await ContentRepository(ashaClient).lesson(video.id), isNull);
    await admin.setLessonPublished(video.id, true);
  });

  test('practice attempt: server score matches the phone, repeat upload is harmless', () async {
    final content = ContentRepository(ashaClient);
    final attempts = AttemptRepository(ashaClient);
    final bundle = await content.quizBundle(practice.id);
    final answers = answer(bundle, [1, 1, 2, null]);
    final started = DateTime.now().subtract(const Duration(minutes: 3));

    final onPhone = gradeOnDevice(bundle: bundle, answers: answers, clientAttemptId: 'x', startedAt: started, durationSeconds: 180);
    const clientId = '11111111-1111-4111-8111-111111111111';
    final fromServer = await attempts.submit(
      quizId: practice.id, clientAttemptId: clientId, answers: answers, startedAt: started, durationSeconds: 180,
    );
    expect(fromServer.score, 1.67);
    expect(fromServer.score, onPhone.score);
    expect(
      [fromServer.correctCount, fromServer.wrongCount, fromServer.skippedCount, fromServer.durationSeconds],
      [onPhone.correctCount, onPhone.wrongCount, onPhone.skippedCount, 180],
    );
    expect(fromServer.sections.map((s) => s.score), onPhone.sections.map((s) => s.score));
    expect(fromServer.answers!.map((a) => a.isCorrect), onPhone.answers!.map((a) => a.isCorrect));
    expect(fromServer.answers!.last.explanation, isNotEmpty);

    final again = await attempts.submit(quizId: practice.id, clientAttemptId: clientId, answers: {}, durationSeconds: 1);
    expect(again.attemptId, fromServer.attemptId);
    expect(again.score, 1.67);

    final history = await attempts.history();
    expect(history.length, 1);
    expect(history.single.quizTitle, 'Practice quiz');
    expect((await attempts.result(history.single.attemptId!)).answers!.length, 4);
  });

  test('progress follows quiz submissions and manual marks', () async {
    final content = ContentRepository(ashaClient);
    expect(await content.completedLessonIds(course.id), {practice.id});
    await content.markLesson(video.id, completed: true);
    await content.enroll(course.id);
    await content.enroll(course.id);
    expect(await content.completedLessonIds(course.id), {practice.id, video.id});
    final progress = (await content.courseProgress())[course.id]!;
    expect([progress.totalLessons, progress.completedLessons], [4, 2]);
    await content.markLesson(video.id, completed: false);
    expect(await content.completedLessonIds(course.id), {practice.id});
    expect(await ContentRepository(binuClient).completedLessonIds(course.id), isEmpty);
  });

  test('ranked test: server clock, hidden answers, leaderboard', () async {
    final bundle = await ContentRepository(ashaClient).quizBundle(ranked.id);

    Future<AttemptResult> take(SupabaseClient c, String clientId, List<int?> picks) async {
      final attempts = AttemptRepository(c);
      final started = await attempts.start(quizId: ranked.id, clientAttemptId: clientId);
      expect(started.clientAttemptId, clientId);
      expect(started.secondsLeft, inInclusiveRange(295, 300));
      // Asking again resumes the same attempt.
      final resumed = await attempts.start(quizId: ranked.id, clientAttemptId: '99999999-9999-4999-8999-999999999999');
      expect(resumed.attemptId, started.attemptId);
      return attempts.submit(quizId: ranked.id, clientAttemptId: clientId, answers: answer(bundle, picks));
    }

    await expectLater(
      AttemptRepository(ashaClient).submit(quizId: ranked.id, clientAttemptId: '22222222-2222-4222-8222-222222222222', answers: {}),
      throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '22023')),
    );

    final asha = await take(ashaClient, '22222222-2222-4222-8222-222222222222', [1, 1, 1, 2]);
    expect(asha.mode, AttemptMode.ranked);
    expect(asha.score, 2.67);
    expect(asha.countsForRank, isTrue);
    expect(asha.answers, isNull, reason: 'this test hides answers');

    final binu = await take(binuClient, '33333333-3333-4333-8333-333333333333', [1, 1, 1, 1]);
    expect(binu.score, 4);

    final retake = await take(ashaClient, '44444444-4444-4444-8444-444444444444', [1, 1, 1, 1]);
    expect(retake.countsForRank, isFalse);

    final board = await AttemptRepository(ashaClient).leaderboard(ranked.id);
    expect(board.map((e) => (e.rank, e.fullName, e.score, e.isMe)), [(1, 'Binu', 4.0, false), (2, 'Asha', 2.67, true)]);

    expect((await AttemptRepository(binuClient).history()).length, 1, reason: 'students see only their own attempts');
    final report = await admin.attemptsForQuiz(ranked.id);
    expect(report.length, 3);
    expect((report.first['profile'] as Map)['full_name'], anyOf('Binu', 'Asha'));
  });
}
