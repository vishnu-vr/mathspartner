import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';
import 'package:uuid/uuid.dart';

import '../providers.dart';
import '../quiz_session.dart';
import '../widgets.dart';
import 'leaderboard_screen.dart';
import 'quiz_play_screen.dart';

class _Intro {
  _Intro({required this.bundle, required this.downloaded, required this.fromDevice, this.saved});

  final QuizBundle bundle;
  final bool downloaded;

  /// True when the server could not be reached and the downloaded copy is in use.
  final bool fromDevice;
  final Json? saved;
}

/// Shown before a quiz starts: what it is, how long, and the buttons to start or download it.
class QuizIntroScreen extends ConsumerStatefulWidget {
  const QuizIntroScreen({super.key, required this.quizId, required this.title, this.courseId});

  final String quizId;
  final String title;
  final String? courseId;

  @override
  ConsumerState<QuizIntroScreen> createState() => _QuizIntroScreenState();
}

class _QuizIntroScreenState extends ConsumerState<QuizIntroScreen> {
  late Future<_Intro> _intro = _load();
  bool _busy = false;

  Future<_Intro> _load() async {
    final store = ref.read(offlineStoreProvider);
    final stored = await store.bundle(widget.quizId);
    QuizBundle bundle;
    var fromDevice = false;
    try {
      bundle = await ref.read(contentRepositoryProvider).quizBundle(widget.quizId);
      // Keep the downloaded copy up to date with edits made by the admin.
      if (stored != null && bundle.allowOffline && bundle.updatedAt != stored.updatedAt) {
        await store.saveBundle(bundle);
        ref.invalidate(downloadsProvider);
      }
    } catch (_) {
      if (stored == null) rethrow;
      bundle = stored;
      fromDevice = true;
    }
    return _Intro(
      bundle: bundle,
      downloaded: stored != null,
      fromDevice: fromDevice,
      saved: await store.session(widget.quizId),
    );
  }

  void _reload() => setState(() {
    _intro = _load();
  });

  Future<void> _toggleDownload(_Intro intro) async {
    final store = ref.read(offlineStoreProvider);
    if (intro.downloaded) {
      await store.removeBundle(widget.quizId);
    } else {
      await store.saveBundle(intro.bundle);
    }
    ref.invalidate(downloadsProvider);
    if (mounted) showMessage(context, intro.downloaded ? 'Removed from this phone.' : 'Saved for offline use.');
    _reload();
  }

  Future<void> _start(_Intro intro) async {
    final bundle = intro.bundle;
    setState(() => _busy = true);
    try {
      final saved = intro.saved;
      var session = saved == null ? null : QuizSession.restore(bundle, saved);

      if (bundle.ranked) {
        // The server owns the clock for ranked tests, and tells us which attempt is open.
        final started = await ref.read(attemptRepositoryProvider).start(
          quizId: bundle.quizId,
          clientAttemptId: session?.clientAttemptId ?? const Uuid().v4(),
        );
        if (session == null || session.clientAttemptId != started.clientAttemptId) {
          session = QuizSession.start(
            bundle: bundle,
            clientAttemptId: started.clientAttemptId,
            startedAt: started.startedAt,
          );
        }
        final left = started.secondsLeft;
        if (left != null) session.secondsUsed = bundle.durationSeconds! - left;
      } else {
        session ??= QuizSession.start(bundle: bundle, clientAttemptId: const Uuid().v4());
      }

      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => QuizPlayScreen(session: session!, courseId: widget.courseId)),
      );
      if (mounted) _reload();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Intro>(
      future: _intro,
      builder: (context, snapshot) {
        final intro = snapshot.connectionState == ConnectionState.done && !snapshot.hasError ? snapshot.data : null;
        final ready = intro != null && intro.bundle.questions.isNotEmpty;
        return Scaffold(
          appBar: AppBar(),
          body: Centered(
            child: snapshot.hasError
                ? MessageView(
                    icon: Icons.cloud_off_outlined,
                    message: friendlyError(snapshot.error!),
                    actionLabel: 'Try again',
                    onAction: _reload,
                  )
                : intro == null
                ? const Center(child: CircularProgressIndicator())
                : _body(context, intro),
          ),
          bottomNavigationBar: ready ? _actions(context, intro) : null,
        );
      },
    );
  }

  Widget _body(BuildContext context, _Intro intro) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final b = intro.bundle;
    if (b.questions.isEmpty) {
      return const MessageView(icon: Icons.quiz_outlined, message: 'This quiz has no questions yet.');
    }
    final accent = b.ranked ? MpPalette.warning : MpPalette.brand;

    Widget rule(IconData icon, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          alignment: Alignment.centerLeft,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(b.ranked ? Icons.emoji_events_rounded : Icons.fitness_center_rounded, size: 16, color: accent),
                  const SizedBox(width: 6),
                  Text(
                    b.ranked ? 'Ranked test' : 'Practice',
                    style: theme.textTheme.labelMedium?.copyWith(color: accent, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
        ),
        Text(b.title.isEmpty ? widget.title : b.title, style: theme.textTheme.headlineMedium),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: StatTile(
                icon: Icons.format_list_numbered_rounded,
                value: '${b.questions.length}',
                label: b.questions.length == 1 ? 'Question' : 'Questions',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: StatTile(
                icon: Icons.timer_outlined,
                color: MpPalette.audio,
                value: b.durationSeconds == null ? '∞' : '${(b.durationSeconds! / 60).ceil()}',
                label: b.durationSeconds == null ? 'No time limit' : 'Minutes',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: StatTile(
                icon: Icons.remove_circle_outline_rounded,
                color: MpPalette.danger,
                value: '−${formatScore(b.negativeMark)}',
                label: 'Per wrong answer',
              ),
            ),
          ],
        ),
        const SectionHeader('How it works'),
        SoftCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            children: [
              rule(Icons.add_circle_outline_rounded, '1 mark for each correct answer, nothing for a blank.'),
              if (b.ranked) ...[
                rule(Icons.wifi_rounded, 'Needs internet. The clock keeps running if you leave.'),
                rule(Icons.emoji_events_outlined, 'Only your first attempt counts for the leaderboard.'),
              ] else ...[
                rule(Icons.replay_rounded, 'Retake it as often as you like.'),
                rule(Icons.save_outlined, 'Your answers are saved if you close the app.'),
              ],
              if (!b.showAnswers) rule(Icons.visibility_off_outlined, 'Answers are not shown afterwards.'),
            ],
          ),
        ),
        if (b.description.isNotEmpty) ...[
          const SectionHeader('About'),
          SoftCard(child: SelectableText(b.description)),
        ],
        if (intro.fromDevice) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(Icons.cloud_off_outlined, size: 18, color: scheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'You are offline. Using the copy saved on this phone.',
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// The buttons pinned to the bottom of the screen.
  Widget _actions(BuildContext context, _Intro intro) {
    final scheme = Theme.of(context).colorScheme;
    final b = intro.bundle;
    final canResume = intro.saved != null && QuizSession.restore(b, intro.saved!) != null;
    return SafeArea(
      child: Centered(
        bar: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              if (b.ranked)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: IconButton.filledTonal(
                    tooltip: 'Leaderboard',
                    style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => LeaderboardScreen(quizId: b.quizId, title: b.title)),
                    ),
                    icon: const Icon(Icons.leaderboard_rounded),
                  ),
                ),
              if (b.allowOffline && !intro.fromDevice)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: IconButton.filledTonal(
                    tooltip: intro.downloaded ? 'Remove download' : 'Download for offline',
                    style: IconButton.styleFrom(
                      minimumSize: const Size(52, 52),
                      backgroundColor: intro.downloaded ? MpPalette.success.withValues(alpha: 0.16) : null,
                      foregroundColor: intro.downloaded ? MpPalette.success : scheme.onSecondaryContainer,
                    ),
                    onPressed: _busy ? null : () => _toggleDownload(intro),
                    icon: Icon(intro.downloaded ? Icons.download_done_rounded : Icons.download_rounded),
                  ),
                ),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : () => _start(intro),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(canResume ? 'Continue' : 'Start'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
