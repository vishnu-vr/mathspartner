import 'models.dart';

/// Grades a quiz on the device, with the same rules as the `submit_attempt` database
/// function: +1 per correct answer, minus `negativeMark` per wrong one, 0 when skipped.
///
/// Used for instant results while offline. The server grades the attempt again when it
/// syncs, and the server's result is the one that is kept.
///
/// [answers] maps question id to the chosen option id (absent or null = skipped).
/// Throws [StateError] if the bundle has no answers (ranked tests).
AttemptResult gradeOnDevice({
  required QuizBundle bundle,
  required Map<String, String?> answers,
  required String clientAttemptId,
  required DateTime startedAt,
  required int durationSeconds,
  DateTime? submittedAt,
}) {
  if (!bundle.hasAnswers) {
    throw StateError('This quiz can only be graded by the server.');
  }

  final reviews = <AnswerReview>[];
  final perSection = <String, List<int>>{}; // label -> [correct, wrong, skipped]
  var correct = 0, wrong = 0;

  for (final q in bundle.questions) {
    final selected = answers[q.id];
    // An option id that is not one of the question's options counts as not answered.
    final valid = selected != null && q.options.any((o) => o.id == selected);
    final bool? isCorrect = valid ? selected == q.correctOptionId : null;
    final tally = perSection.putIfAbsent(q.sectionLabel, () => [0, 0, 0]);
    if (isCorrect == true) {
      correct++;
      tally[0]++;
    } else if (isCorrect == false) {
      wrong++;
      tally[1]++;
    } else {
      tally[2]++;
    }
    reviews.add(AnswerReview(
      questionId: q.id,
      selectedOptionId: valid ? selected : null,
      isCorrect: isCorrect,
      correctOptionId: q.correctOptionId,
      explanation: q.explanation ?? '',
    ));
  }

  var duration = durationSeconds < 0 ? 0 : durationSeconds;
  final limit = bundle.durationSeconds;
  if (limit != null && duration > limit) duration = limit;

  final labels = perSection.keys.toList()..sort();
  return AttemptResult(
    clientAttemptId: clientAttemptId,
    quizId: bundle.quizId,
    quizTitle: bundle.title,
    mode: AttemptMode.practice,
    startedAt: startedAt,
    submittedAt: submittedAt ?? DateTime.now(),
    durationSeconds: duration,
    score: scoreFor(correct, wrong, bundle.negativeMark),
    correctCount: correct,
    wrongCount: wrong,
    skippedCount: bundle.questions.length - correct - wrong,
    totalCount: bundle.questions.length,
    sections: [
      for (final label in labels)
        SectionScore(
          sectionLabel: label,
          correctCount: perSection[label]![0],
          wrongCount: perSection[label]![1],
          skippedCount: perSection[label]![2],
          score: scoreFor(perSection[label]![0], perSection[label]![1], bundle.negativeMark),
        ),
    ],
    answers: bundle.showAnswers ? reviews : null,
    gradedOnDevice: true,
  );
}

/// Score rounded to two decimals, like the database's `round(x, 2)`.
double scoreFor(int correct, int wrong, double negativeMark) {
  // Work in hundredths with integers so 2 - 0.33 is exactly 1.67.
  final hundredths = correct * 100 - (wrong * negativeMark * 100).round();
  return hundredths / 100;
}

/// Formats seconds as "m:ss" or "h:mm:ss".
String formatDuration(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  final mm = h > 0 ? m.toString().padLeft(2, '0') : m.toString();
  return '${h > 0 ? '$h:' : ''}$mm:${sec.toString().padLeft(2, '0')}';
}

/// Formats a score without trailing zeros: 4, 1.67, -0.33.
String formatScore(double? score) {
  if (score == null) return '-';
  final text = score.toStringAsFixed(2);
  return text.contains('.') ? text.replaceFirst(RegExp(r'\.?0+$'), '') : text;
}
