import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';

import '../providers.dart';
import '../widgets.dart';
import 'leaderboard_screen.dart';
import 'lesson_screens.dart';

/// The score, the breakdown and (when the quiz allows it) every question with the right answer.
class ResultScreen extends StatelessWidget {
  const ResultScreen({super.key, required this.result, required this.bundle});

  final AttemptResult result;
  final QuizBundle bundle;

  static (String, Color) _verdict(double fraction) {
    if (fraction >= 0.8) return ('Excellent work', MpPalette.success);
    if (fraction >= 0.6) return ('Good going', MpPalette.success);
    if (fraction >= 0.35) return ('Keep practising', MpPalette.warning);
    return ('Needs more practice', MpPalette.danger);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final answers = result.answers;
    final reviewByQuestion = {for (final a in answers ?? const <AnswerReview>[]) a.questionId: a};
    final fraction = result.totalCount == 0 ? 0.0 : ((result.score ?? 0) / result.totalCount).clamp(0, 1).toDouble();
    final (verdict, verdictColor) = _verdict(fraction);

    return Scaffold(
      appBar: AppBar(title: Text(bundle.title, style: theme.textTheme.titleSmall)),
      body: Centered(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
                child: Column(
                  children: [
                    ProgressRing(
                      value: fraction,
                      size: 148,
                      stroke: 12,
                      color: verdictColor,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(formatScore(result.score), style: theme.textTheme.displaySmall),
                          Text(
                            'out of ${result.totalCount}',
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(verdict, style: theme.textTheme.titleLarge),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        _Stat(label: 'Right', value: '${result.correctCount}', color: MpPalette.success),
                        _Stat(label: 'Wrong', value: '${result.wrongCount}', color: MpPalette.danger),
                        _Stat(label: 'Blank', value: '${result.skippedCount}', color: scheme.outline),
                        if (result.durationSeconds != null)
                          _Stat(label: 'Time', value: formatDuration(result.durationSeconds!), color: MpPalette.note),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (result.gradedOnDevice)
              const _Note(Icons.cloud_upload_outlined, 'Saved on this phone. It uploads to your results when you are online.'),
            if (result.mode == AttemptMode.ranked)
              _Note(
                Icons.emoji_events_outlined,
                result.countsForRank
                    ? 'This attempt counts for the leaderboard.'
                    : 'This attempt does not count for the leaderboard (only your first attempt, finished in time, does).',
              ),
            if (bundle.solutionPdfPath != null || bundle.ranked) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  if (bundle.solutionPdfPath != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => PdfScreen(title: 'Solutions', path: bundle.solutionPdfPath!)),
                        ),
                        icon: const Icon(Icons.picture_as_pdf_outlined),
                        label: const Text('Solutions'),
                      ),
                    ),
                  if (bundle.solutionPdfPath != null && bundle.ranked) const SizedBox(width: 10),
                  if (bundle.ranked)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => LeaderboardScreen(quizId: bundle.quizId, title: bundle.title)),
                        ),
                        icon: const Icon(Icons.leaderboard_outlined),
                        label: const Text('Leaderboard'),
                      ),
                    ),
                ],
              ),
            ],
            if (result.sections.length > 1) ...[
              const SectionHeader('By section'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Column(
                    children: [
                      for (final (i, s) in result.sections.indexed) ...[
                        if (i > 0) const Divider(),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(s.sectionLabel.isEmpty ? 'General' : s.sectionLabel, style: theme.textTheme.titleMedium),
                                    Text(
                                      '${s.correctCount} right · ${s.wrongCount} wrong · ${s.skippedCount} blank',
                                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                              Text(formatScore(s.score), style: theme.textTheme.titleLarge),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            if (bundle.description.isNotEmpty) ...[
              const SectionHeader('About this quiz'),
              SoftCard(child: SelectableText(bundle.description)),
            ],
            if (answers == null)
              const _Note(Icons.visibility_off_outlined, 'Answers for this test are not shown.')
            else ...[
              const SectionHeader('Review'),
              for (final (i, q) in bundle.questions.indexed)
                if (reviewByQuestion[q.id] case final review?) _ReviewCard(number: i + 1, question: q, review: review),
            ],
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        children: [
          Text(value, style: theme.textTheme.titleLarge),
          const SizedBox(height: 2),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ),
        ],
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.number, required this.question, required this.review});

  final int number;
  final QuizQuestion question;
  final AnswerReview review;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (label, color, icon) = switch (review.isCorrect) {
      true => ('Right', MpPalette.success, Icons.check_circle_rounded),
      false => ('Wrong', MpPalette.danger, Icons.cancel_rounded),
      null => ('Not answered', scheme.outline, Icons.remove_circle_outline_rounded),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'QUESTION $number',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const Spacer(),
                  Icon(icon, size: 16, color: color),
                  const SizedBox(width: 4),
                  Text(label, style: theme.textTheme.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 8),
              Text(question.body, style: theme.textTheme.titleMedium?.copyWith(height: 1.4)),
              const SizedBox(height: 12),
              for (final o in question.options)
                Builder(
                  builder: (context) {
                    final isCorrect = o.id == review.correctOptionId;
                    final isMine = o.id == review.selectedOptionId;
                    final tint = isCorrect
                        ? MpPalette.success
                        : isMine
                        ? MpPalette.danger
                        : null;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: tint?.withValues(alpha: 0.10) ?? scheme.surfaceContainer.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(12),
                        border: tint == null ? null : Border.all(color: tint.withValues(alpha: 0.5)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              o.body,
                              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: tint == null ? null : FontWeight.w600),
                            ),
                          ),
                          if (isMine)
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Text(
                                'Your answer',
                                style: theme.textTheme.labelSmall?.copyWith(color: tint, fontWeight: FontWeight.w700),
                              ),
                            ),
                          if (tint != null) ...[
                            const SizedBox(width: 6),
                            Icon(isCorrect ? Icons.check_rounded : Icons.close_rounded, size: 18, color: tint),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              if (review.explanation.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.lightbulb_outline_rounded, size: 18, color: MpPalette.warning),
                    const SizedBox(width: 8),
                    Expanded(child: Text(review.explanation, style: theme.textTheme.bodyMedium)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens a past attempt from "My results": loads it and its quiz, then shows [ResultScreen].
class SavedResultScreen extends ConsumerStatefulWidget {
  const SavedResultScreen({super.key, required this.attemptId, required this.quizId});

  final String attemptId;
  final String quizId;

  @override
  ConsumerState<SavedResultScreen> createState() => _SavedResultScreenState();
}

class _SavedResultScreenState extends ConsumerState<SavedResultScreen> {
  late Future<(AttemptResult, QuizBundle)> _data = _load();

  Future<(AttemptResult, QuizBundle)> _load() async {
    final result = ref.read(attemptRepositoryProvider).result(widget.attemptId);
    final bundle = ref.read(contentRepositoryProvider).quizBundle(widget.quizId);
    return (await result, await bundle);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.hasData) return ResultScreen(result: snapshot.data!.$1, bundle: snapshot.data!.$2);
      return Scaffold(
        appBar: AppBar(),
        body: snapshot.hasError
            ? MessageView(
                icon: Icons.cloud_off_outlined,
                message: friendlyError(snapshot.error!),
                actionLabel: 'Try again',
                onAction: () => setState(() {
                  _data = _load();
                }),
              )
            : const Center(child: CircularProgressIndicator()),
      );
    },
  );
}
