import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';

import '../offline_store.dart';
import '../providers.dart';
import '../quiz_session.dart';
import '../widgets.dart';
import 'result_screen.dart';

class QuizPlayScreen extends ConsumerStatefulWidget {
  const QuizPlayScreen({super.key, required this.session, this.courseId});

  final QuizSession session;
  final String? courseId;

  @override
  ConsumerState<QuizPlayScreen> createState() => _QuizPlayScreenState();
}

class _QuizPlayScreenState extends ConsumerState<QuizPlayScreen> with WidgetsBindingObserver {
  late final QuizSession _session = widget.session;
  late final OfflineStore _store = ref.read(offlineStoreProvider);
  Timer? _timer;
  bool _submitting = false;
  DateTime _lastTick = DateTime.now();

  QuizBundle get _bundle => _session.bundle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_session.timeIsUp) _submit(auto: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _save();
    // Timers stop while the app is in the background; catch up when it returns.
    if (state == AppLifecycleState.resumed) _tick();
  }

  void _tick() {
    if (_submitting || !mounted) return;
    final now = DateTime.now();
    final elapsed = now.difference(_lastTick).inSeconds;
    if (elapsed < 1) return;
    _lastTick = _lastTick.add(Duration(seconds: elapsed));
    setState(() => _session.tick(elapsed));
    if (_session.secondsUsed % 10 < elapsed) _save();
    if (_session.timeIsUp) _submit(auto: true);
  }

  Future<void> _save() => _store.saveSession(_bundle.quizId, _session.toJson());

  void _choose(String optionId) {
    setState(() => _session.choose(_session.current.id, optionId));
    _save();
  }

  Future<void> _confirmSubmit() async {
    final blank = _session.questions.length - _session.answeredCount;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Submit your answers?'),
        content: Text(
          blank == 0
              ? 'You have answered every question.'
              : 'You have left $blank question${blank == 1 ? '' : 's'} blank.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep going')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Submit')),
        ],
      ),
    );
    if (ok == true) await _submit();
  }

  Future<void> _submit({bool auto = false}) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    _timer?.cancel();
    final answers = _session.answersForSubmit;
    final seconds = _session.secondsUsed;

    try {
      AttemptResult result;
      if (!_bundle.ranked && _bundle.hasAnswers) {
        // Practice: grade here for an instant result, queue the attempt, upload when possible.
        result = gradeOnDevice(
          bundle: _bundle,
          answers: answers,
          clientAttemptId: _session.clientAttemptId,
          startedAt: _session.startedAt,
          durationSeconds: seconds,
        );
        await _store.addPending(PendingAttempt(
          clientAttemptId: _session.clientAttemptId,
          quizId: _bundle.quizId,
          quizTitle: _bundle.title,
          answers: answers,
          startedAt: _session.startedAt,
          durationSeconds: seconds,
        ));
        await _store.clearSession(_bundle.quizId);
        final sync = ref.read(syncServiceProvider);
        unawaited(sync.syncNow().then((_) {}, onError: (_) {}));
      } else {
        result = await ref.read(attemptRepositoryProvider).submit(
          quizId: _bundle.quizId,
          clientAttemptId: _session.clientAttemptId,
          answers: answers,
          startedAt: _session.startedAt,
          durationSeconds: seconds,
        );
        await _store.clearSession(_bundle.quizId);
      }
      if (!mounted) return;
      refreshProgress(ref, courseId: widget.courseId);
      if (auto) showMessage(context, 'Time is up. Your answers were submitted.');
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => ResultScreen(result: result, bundle: _bundle)),
      );
    } catch (e) {
      // Answers are still saved on the phone; let the student try again.
      await _save();
      if (!mounted) return;
      setState(() => _submitting = false);
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Could not submit'),
          content: Text('${friendlyError(e)}\n\nYour answers are safe on this phone.'),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Try again')),
          ],
        ),
      );
      if (mounted) unawaited(_submit(auto: auto));
    }
  }

  Future<void> _showGrid() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 720),
      builder: (context) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('All questions', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    '${_session.answeredCount} of ${_session.questions.length} answered',
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (var i = 0; i < _session.questions.length; i++)
                        Builder(
                          builder: (context) {
                            final answered = _session.answers.containsKey(_session.questions[i].id);
                            final current = i == _session.index;
                            return Material(
                              color: answered ? scheme.primary : scheme.surfaceContainer,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: current ? BorderSide(color: scheme.onSurface, width: 2) : BorderSide.none,
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => Navigator.pop(context, i),
                                child: SizedBox(
                                  width: 46,
                                  height: 46,
                                  child: Center(
                                    child: Text(
                                      '${i + 1}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: answered ? scheme.onPrimary : scheme.onSurface,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (picked != null) setState(() => _session.goTo(picked));
  }

  Future<bool> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave the quiz?'),
        content: Text(
          _bundle.ranked
              ? 'Your answers are saved, but the clock keeps running.'
              : 'Your answers are saved. You can continue later.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Leave')),
        ],
      ),
    );
    return leave == true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final q = _session.current;
    final selected = _session.answers[q.id];
    final left = _session.secondsLeft;
    final low = left != null && left <= 60;
    final total = _session.questions.length;

    Future<void> leave() async {
      if (_submitting) return;
      final navigator = Navigator.of(context);
      if (await _confirmLeave()) {
        await _save();
        navigator.pop();
      }
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leave();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(onPressed: leave, icon: const Icon(Icons.close_rounded), tooltip: 'Leave'),
          titleSpacing: 0,
          title: Text('${_session.index + 1} of $total', style: theme.textTheme.titleMedium),
          actions: [
            if (left != null)
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: low ? scheme.errorContainer : scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.timer_outlined, size: 16, color: low ? scheme.onErrorContainer : scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Text(
                      formatDuration(left),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: low ? scheme.onErrorContainer : scheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            IconButton(onPressed: _showGrid, icon: const Icon(Icons.apps_rounded), tooltip: 'All questions'),
            const SizedBox(width: 4),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: _session.answeredCount / total),
                  duration: const Duration(milliseconds: 250),
                  builder: (context, v, _) => LinearProgressIndicator(value: v, minHeight: 5),
                ),
              ),
            ),
          ),
        ),
        body: _submitting
            ? const Center(child: CircularProgressIndicator())
            : Centered(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: ListView(
                    key: ValueKey(q.id),
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
                    children: [
                      if (q.sectionLabel.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                            q.sectionLabel.toUpperCase(),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                      Text(q.body, style: theme.textTheme.titleLarge?.copyWith(height: 1.4, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 24),
                      for (final (i, o) in q.options.indexed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _OptionTile(
                            letter: String.fromCharCode(65 + i),
                            text: o.body,
                            selected: o.id == selected,
                            onTap: () => _choose(o.id),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
        bottomNavigationBar: SafeArea(
          child: Centered(
            bar: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  IconButton.filledTonal(
                    tooltip: 'Previous',
                    style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
                    onPressed: _submitting || _session.index == 0
                        ? null
                        : () => setState(() => _session.goTo(_session.index - 1)),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(width: 10),
                  if (!_session.isLast) ...[
                    OutlinedButton(
                      onPressed: _submitting ? null : _confirmSubmit,
                      child: const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Text('Submit')),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: _session.isLast
                        ? FilledButton.icon(
                            onPressed: _submitting ? null : _confirmSubmit,
                            icon: const Icon(Icons.check_rounded),
                            label: const Text('Submit'),
                          )
                        : FilledButton.icon(
                            onPressed: _submitting ? null : () => setState(() => _session.goTo(_session.index + 1)),
                            iconAlignment: IconAlignment.end,
                            icon: const Icon(Icons.arrow_forward_rounded),
                            label: const Text('Next'),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({required this.letter, required this.text, required this.selected, required this.onTap});

  final String letter;
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 1.8 : 1),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? scheme.primary : scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: selected
                      ? Icon(Icons.check_rounded, size: 18, color: scheme.onPrimary)
                      : Text(
                          letter,
                          style: TextStyle(fontWeight: FontWeight.w700, color: scheme.onSurfaceVariant),
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    text,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? scheme.onPrimaryContainer : scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
