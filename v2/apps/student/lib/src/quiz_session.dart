import 'dart:math';

import 'package:mp_core/mp_core.dart';

/// One sitting of a quiz: the shuffled order, the answers so far and the time used.
/// Pure logic, so it can be saved, restored and tested without any UI.
class QuizSession {
  QuizSession._({
    required this.bundle,
    required this.clientAttemptId,
    required this.startedAt,
    required this.questions,
    required this.answers,
    required this.secondsUsed,
    required this.index,
  });

  /// Starts a new sitting. Questions are shuffled inside each section (sections keep their
  /// order) and every question's options are shuffled, as on the old site.
  factory QuizSession.start({
    required QuizBundle bundle,
    required String clientAttemptId,
    DateTime? startedAt,
    Random? random,
  }) {
    final rng = random ?? Random();
    final sectionOrder = <String>[];
    final bySection = <String, List<QuizQuestion>>{};
    for (final q in bundle.questions) {
      bySection.putIfAbsent(q.sectionLabel, () {
        sectionOrder.add(q.sectionLabel);
        return [];
      }).add(q);
    }
    final ordered = <QuizQuestion>[];
    for (final label in sectionOrder) {
      final list = bySection[label]!..shuffle(rng);
      for (final q in list) {
        ordered.add(_withOptions(q, [...q.options]..shuffle(rng)));
      }
    }
    return QuizSession._(
      bundle: bundle,
      clientAttemptId: clientAttemptId,
      startedAt: startedAt ?? DateTime.now(),
      questions: ordered,
      answers: {},
      secondsUsed: 0,
      index: 0,
    );
  }

  /// Restores a saved sitting. Returns null if the quiz has changed since it was saved.
  static QuizSession? restore(QuizBundle bundle, Json saved) {
    try {
      final byId = {for (final q in bundle.questions) q.id: q};
      final order = (saved['order'] as List).cast<Map>();
      if (order.length != bundle.questions.length) return null;
      final questions = <QuizQuestion>[];
      for (final entry in order) {
        final q = byId[entry['id']];
        if (q == null) return null;
        final options = {for (final o in q.options) o.id: o};
        final optionIds = (entry['options'] as List).cast<String>();
        if (optionIds.length != options.length || !optionIds.every(options.containsKey)) return null;
        questions.add(_withOptions(q, [for (final id in optionIds) options[id]!]));
      }
      return QuizSession._(
        bundle: bundle,
        clientAttemptId: saved['client_attempt_id'] as String,
        startedAt: DateTime.parse(saved['started_at'] as String),
        questions: questions,
        answers: {
          for (final e in (saved['answers'] as Map).entries)
            if (byId.containsKey(e.key)) e.key as String: e.value as String,
        },
        secondsUsed: saved['seconds_used'] as int? ?? 0,
        index: ((saved['index'] as int?) ?? 0).clamp(0, questions.length - 1),
      );
    } catch (_) {
      return null;
    }
  }

  static QuizQuestion _withOptions(QuizQuestion q, List<QuizOption> options) => QuizQuestion(
    id: q.id,
    sectionLabel: q.sectionLabel,
    body: q.body,
    imagePath: q.imagePath,
    correctOptionId: q.correctOptionId,
    explanation: q.explanation,
    options: options,
  );

  final QuizBundle bundle;
  final String clientAttemptId;
  final DateTime startedAt;

  /// In display order, each with its options in display order.
  final List<QuizQuestion> questions;

  /// Question id to chosen option id. Unanswered questions are absent.
  final Map<String, String> answers;
  int secondsUsed;
  int index;

  QuizQuestion get current => questions[index];
  int get answeredCount => answers.length;
  bool get isLast => index == questions.length - 1;

  /// Seconds left, or null when the quiz has no time limit.
  int? get secondsLeft {
    final limit = bundle.durationSeconds;
    if (limit == null) return null;
    return max(0, limit - secondsUsed);
  }

  bool get timeIsUp => secondsLeft == 0;

  /// Chooses an option; choosing the same one again clears the answer.
  void choose(String questionId, String optionId) {
    if (answers[questionId] == optionId) {
      answers.remove(questionId);
    } else {
      answers[questionId] = optionId;
    }
  }

  void goTo(int i) => index = i.clamp(0, questions.length - 1);

  void tick([int seconds = 1]) => secondsUsed += seconds;

  /// Answers for every question, null where skipped: what the server expects.
  Map<String, String?> get answersForSubmit => {for (final q in questions) q.id: answers[q.id]};

  Json toJson() => {
    // For the "Continue" card on the home screen; restore() ignores these.
    'quiz_id': bundle.quizId,
    'title': bundle.title,
    'answered': answers.length,
    'total': questions.length,
    'saved_at': DateTime.now().toUtc().toIso8601String(),
    'client_attempt_id': clientAttemptId,
    'started_at': startedAt.toUtc().toIso8601String(),
    'seconds_used': secondsUsed,
    'index': index,
    'answers': answers,
    'order': [
      for (final q in questions)
        {
          'id': q.id,
          'options': [for (final o in q.options) o.id],
        },
    ],
  };
}
