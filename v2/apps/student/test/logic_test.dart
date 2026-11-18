import 'dart:math';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mathspartner/src/offline_store.dart';
import 'package:mathspartner/src/quiz_session.dart';
import 'package:mathspartner/src/sync.dart';
import 'package:mp_core/mp_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

QuizBundle bundle({int? duration = 600, int questions = 6}) => QuizBundle(
  quizId: 'quiz',
  title: 'Sample',
  durationSeconds: duration,
  updatedAt: DateTime.utc(2026, 11, 19),
  questions: [
    for (var n = 1; n <= questions; n++)
      QuizQuestion(
        id: 'q$n',
        sectionLabel: n <= questions ~/ 2 ? 'First' : 'Second',
        body: 'Question $n',
        correctOptionId: 'q$n-o1',
        options: [for (var o = 1; o <= 4; o++) QuizOption(id: 'q$n-o$o', body: 'Option $o')],
      ),
  ],
);

PendingAttempt pending(String id) => PendingAttempt(
  clientAttemptId: id,
  quizId: 'quiz',
  quizTitle: 'Sample',
  answers: {'q1': 'q1-o1', 'q2': null},
  startedAt: DateTime.utc(2026, 11, 19, 10),
  durationSeconds: 120,
);

void main() {
  group('QuizSession', () {
    test('shuffles inside sections but keeps the sections in order', () {
      final s = QuizSession.start(bundle: bundle(questions: 40), clientAttemptId: 'c', random: Random(7));
      final labels = [for (final q in s.questions) q.sectionLabel];
      expect(labels.sublist(0, 20), everyElement('First'));
      expect(labels.sublist(20), everyElement('Second'));
      expect({for (final q in s.questions) q.id}.length, 40);
      expect([for (final q in s.questions) q.id], isNot([for (var n = 1; n <= 40; n++) 'q$n']));
      // Options keep their ids and the question keeps its answer.
      final q = s.questions.first;
      expect({for (final o in q.options) o.id}.length, 4);
      expect(q.options.any((o) => o.id == q.correctOptionId), isTrue);
    });

    test('choosing, clearing and submitting answers', () {
      final s = QuizSession.start(bundle: bundle(), clientAttemptId: 'c');
      final first = s.current;
      s.choose(first.id, first.options[0].id);
      s.choose(first.id, first.options[1].id);
      expect(s.answers[first.id], first.options[1].id);
      expect(s.answeredCount, 1);
      s.choose(first.id, first.options[1].id); // tapping the chosen option clears it
      expect(s.answeredCount, 0);
      s.choose(first.id, first.options[2].id);
      final submitted = s.answersForSubmit;
      expect(submitted.length, 6);
      expect(submitted[first.id], first.options[2].id);
      expect(submitted.values.where((v) => v == null).length, 5);
    });

    test('counts the time down and stops at zero', () {
      final s = QuizSession.start(bundle: bundle(duration: 10), clientAttemptId: 'c');
      expect(s.secondsLeft, 10);
      s.tick(4);
      expect(s.secondsLeft, 6);
      expect(s.timeIsUp, isFalse);
      s.tick(30);
      expect(s.secondsLeft, 0);
      expect(s.timeIsUp, isTrue);
      expect(QuizSession.start(bundle: bundle(duration: null), clientAttemptId: 'c').secondsLeft, isNull);
    });

    test('can be saved and restored exactly', () {
      final s = QuizSession.start(bundle: bundle(), clientAttemptId: 'c', random: Random(3));
      s.choose(s.questions[2].id, s.questions[2].options[3].id);
      s.goTo(4);
      s.tick(42);
      final copy = QuizSession.restore(bundle(), s.toJson())!;
      expect(copy.clientAttemptId, 'c');
      expect([for (final q in copy.questions) q.id], [for (final q in s.questions) q.id]);
      expect(
        [for (final q in copy.questions) for (final o in q.options) o.id],
        [for (final q in s.questions) for (final o in q.options) o.id],
      );
      expect(copy.answers, s.answers);
      expect(copy.index, 4);
      expect(copy.secondsUsed, 42);
      expect(copy.startedAt.isAtSameMomentAs(s.startedAt), isTrue);
    });

    test('refuses to restore when the quiz changed', () {
      final saved = QuizSession.start(bundle: bundle(), clientAttemptId: 'c').toJson();
      expect(QuizSession.restore(bundle(questions: 8), saved), isNull);
      expect(QuizSession.restore(bundle(), {'garbage': true}), isNull);
    });
  });

  for (final entry in <String, EntryStore Function()>{
    'memory': MemoryEntryStore.new,
    'sqlite': () => DriftEntryStore(AppDatabase(NativeDatabase.memory())),
  }.entries) {
    group('OfflineStore (${entry.key})', () {
      late OfflineStore store;
      setUp(() => store = OfflineStore(entry.value()));

      test('downloaded quizzes', () async {
        expect(await store.bundle('quiz'), isNull);
        await store.saveBundle(bundle());
        await store.saveBundle(bundle()); // saving again replaces, no duplicate
        final copy = (await store.bundle('quiz'))!;
        expect(copy.questions.length, 6);
        expect(copy.updatedAt, DateTime.utc(2026, 11, 19));
        expect((await store.bundles()).length, 1);
        await store.removeBundle('quiz');
        expect(await store.bundles(), isEmpty);
      });

      test('a quiz in progress', () async {
        final session = QuizSession.start(bundle: bundle(), clientAttemptId: 'c');
        await store.saveSession('quiz', session.toJson());
        expect(QuizSession.restore(bundle(), (await store.session('quiz'))!)!.clientAttemptId, 'c');
        await store.clearSession('quiz');
        expect(await store.session('quiz'), isNull);
      });

      test('attempts waiting to upload, in the order they were taken', () async {
        await store.addPending(pending('a'));
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        await store.addPending(pending('b'));
        final list = await store.pending();
        expect([for (final p in list) p.clientAttemptId], ['a', 'b']);
        expect(list.first.answers, {'q1': 'q1-o1', 'q2': null});
        expect(list.first.durationSeconds, 120);
        await store.removePending('a');
        expect((await store.pending()).single.clientAttemptId, 'b');
      });

      test('files', () async {
        final bytes = Uint8List.fromList(List.generate(300, (i) => i % 256));
        await store.saveFile('lessons/x/solution.pdf', bytes);
        expect(await store.file('lessons/x/solution.pdf'), bytes);
        expect(await store.file('missing'), isNull);
      });
    });
  }

  group('SyncService', () {
    late OfflineStore store;
    late List<String> sent;
    Object? failWith;

    Future<AttemptResult> submit({
      required String quizId,
      required String clientAttemptId,
      required Map<String, String?> answers,
      DateTime? startedAt,
      int? durationSeconds,
    }) async {
      if (failWith != null) throw failWith!;
      sent.add(clientAttemptId);
      return AttemptResult(
        clientAttemptId: clientAttemptId,
        quizId: quizId,
        mode: AttemptMode.practice,
        startedAt: startedAt!,
      );
    }

    setUp(() async {
      store = OfflineStore(MemoryEntryStore());
      sent = [];
      failWith = null;
      await store.addPending(pending('a'));
      await store.addPending(pending('b'));
    });

    test('uploads everything and empties the queue', () async {
      final sync = SyncService(store: store, submit: submit);
      await sync.refreshCount();
      expect(sync.pendingCount.value, 2);
      expect(await sync.syncNow(), 2);
      expect(sent, ['a', 'b']);
      expect(await store.pending(), isEmpty);
      expect(sync.pendingCount.value, 0);
    });

    test('keeps attempts when there is no connection', () async {
      failWith = Exception('ClientException: Failed host lookup');
      final sync = SyncService(store: store, submit: submit);
      expect(await sync.syncNow(), 0);
      expect((await store.pending()).length, 2);
      expect(sync.pendingCount.value, 2);
      failWith = null;
      expect(await sync.syncNow(), 2);
    });

    test('keeps attempts on a server error that may pass', () async {
      failWith = const PostgrestException(message: 'timeout', code: '57014');
      expect(await SyncService(store: store, submit: submit).syncNow(), 0);
      expect((await store.pending()).length, 2);
    });

    test('drops attempts the server will never accept', () async {
      failWith = const PostgrestException(message: 'quiz not found', code: 'P0002');
      expect(await SyncService(store: store, submit: submit).syncNow(), 0);
      expect(await store.pending(), isEmpty);
    });

    test('overlapping calls share one run', () async {
      final sync = SyncService(store: store, submit: submit);
      final results = await Future.wait([sync.syncNow(), sync.syncNow()]);
      expect(results, [2, 2]);
      expect(sent, ['a', 'b']);
    });
  });
}
