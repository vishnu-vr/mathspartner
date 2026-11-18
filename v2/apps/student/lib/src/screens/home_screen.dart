import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';

import '../providers.dart';
import '../widgets.dart';
import 'course_screen.dart';
import 'quiz_intro_screen.dart';
import 'result_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Centered(
          child: IndexedStack(
            index: _tab,
            children: const [_HomeTab(), _DownloadsTab(), _HistoryTab(), _ProfileTab()],
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.download_for_offline_outlined),
            selectedIcon: Icon(Icons.download_for_offline_rounded),
            label: 'Downloads',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights_rounded),
            label: 'Results',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

/// The large title at the top of each tab.
class _TabTitle extends StatelessWidget {
  const _TabTitle(this.title, {this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.headlineMedium),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle!, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Home
// ---------------------------------------------------------------------------

class _HomeTab extends ConsumerWidget {
  const _HomeTab();

  static String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final profile = ref.watch(profileProvider).value;
    final progress = ref.watch(courseProgressProvider).value ?? const <String, CourseProgress>{};
    final history = ref.watch(historyProvider).value ?? const <AttemptResult>[];
    final firstName = (profile?.fullName ?? '').trim().split(RegExp(r'\s+')).first;

    final lessonsDone = progress.values.fold<int>(0, (n, p) => n + p.completedLessons);
    final graded = history.where((a) => a.totalCount > 0 && a.score != null).toList();
    final average = graded.isEmpty
        ? null
        : graded.fold<double>(0, (n, a) => n + (a.score! / a.totalCount).clamp(0, 1)) / graded.length;

    return AsyncView<List<Course>>(
      value: ref.watch(coursesProvider),
      onRetry: () => ref.invalidate(coursesProvider),
      builder: (courses) => RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(courseProgressProvider);
          ref.invalidate(historyProvider);
          return ref.refresh(coursesProvider.future);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _greeting(),
                          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          firstName.isEmpty ? 'Welcome' : firstName,
                          style: theme.textTheme.headlineMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconTile(color: scheme.primary, letter: firstName.isEmpty ? 'M' : firstName[0], size: 48),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: StatTile(
                    icon: Icons.task_alt_rounded,
                    color: MpPalette.success,
                    value: '$lessonsDone',
                    label: 'Lessons done',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StatTile(
                    icon: Icons.edit_note_rounded,
                    color: MpPalette.brand,
                    value: '${history.length}',
                    label: 'Quizzes taken',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StatTile(
                    icon: Icons.trending_up_rounded,
                    color: MpPalette.warning,
                    value: average == null ? '–' : '${(average * 100).round()}%',
                    label: 'Average score',
                  ),
                ),
              ],
            ),
            const SectionHeader('Courses'),
            if (courses.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 48),
                child: MessageView(icon: Icons.menu_book_outlined, message: 'No courses yet. Check back soon.'),
              )
            else
              for (final c in courses)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _CourseCard(course: c, progress: progress[c.id]),
                ),
          ],
        ),
      ),
    );
  }
}

class _CourseCard extends StatelessWidget {
  const _CourseCard({required this.course, this.progress});

  final Course course;
  final CourseProgress? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = MpPalette.accentFor(course.title);
    final p = progress;
    final hasProgress = p != null && p.totalLessons > 0;
    return SoftCard(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CourseScreen(course: course))),
      child: Row(
        children: [
          IconTile(color: accent, letter: course.title.trim().isEmpty ? '?' : course.title.trim()[0], size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(course.title, style: theme.textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                    ),
                    if (!course.isFree)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: MpPalette.warning.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Paid',
                          style: theme.textTheme.labelSmall?.copyWith(color: MpPalette.warning, fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
                if (course.description.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    course.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
                const SizedBox(height: 10),
                if (hasProgress) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(value: p.fraction, minHeight: 6, color: accent),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    p.completedLessons == 0
                        ? '${p.totalLessons} lesson${p.totalLessons == 1 ? '' : 's'}'
                        : '${p.completedLessons} of ${p.totalLessons} done',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ] else
                  Text(
                    'Tap to open',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Downloads
// ---------------------------------------------------------------------------

class _DownloadsTab extends ConsumerWidget {
  const _DownloadsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncView<List<QuizBundle>>(
      value: ref.watch(downloadsProvider),
      onRetry: () => ref.invalidate(downloadsProvider),
      builder: (bundles) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          const _TabTitle('Downloads', subtitle: 'Ready to use without internet'),
          const SizedBox(height: 8),
          if (bundles.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 64),
              child: MessageView(
                icon: Icons.download_for_offline_outlined,
                message: 'Open a practice quiz and tap "Download for offline". It will appear here.',
              ),
            )
          else
            for (final b in bundles)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SoftCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => QuizIntroScreen(quizId: b.quizId, title: b.title)),
                  ),
                  child: Row(
                    children: [
                      const IconTile(color: MpPalette.quiz, icon: Icons.quiz_rounded),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(b.title, style: Theme.of(context).textTheme.titleMedium),
                            Text(
                              '${b.questions.length} question${b.questions.length == 1 ? '' : 's'}'
                              '${b.durationSeconds == null ? '' : ' · ${(b.durationSeconds! / 60).ceil()} min'}',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Results
// ---------------------------------------------------------------------------

class _HistoryTab extends ConsumerWidget {
  const _HistoryTab();

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sync = ref.watch(syncServiceProvider);
    return AsyncView<List<AttemptResult>>(
      value: ref.watch(historyProvider),
      onRetry: () => ref.invalidate(historyProvider),
      builder: (attempts) => RefreshIndicator(
        onRefresh: () => ref.refresh(historyProvider.future),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            const _TabTitle('My results'),
            ValueListenableBuilder<int>(
              valueListenable: sync.pendingCount,
              builder: (context, count, _) => count == 0
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: SoftCard(
                        color: scheme.secondaryContainer,
                        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                        child: Row(
                          children: [
                            Icon(Icons.cloud_upload_outlined, color: scheme.onSecondaryContainer),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                '$count result${count == 1 ? '' : 's'} saved on this phone, waiting to upload.',
                                style: TextStyle(color: scheme.onSecondaryContainer),
                              ),
                            ),
                            TextButton(
                              onPressed: () async {
                                final sent = await sync.syncNow();
                                if (sent > 0) ref.invalidate(historyProvider);
                                if (context.mounted && sent == 0) {
                                  showMessage(context, 'Still offline. Will try again later.');
                                }
                              },
                              child: const Text('Upload'),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            if (attempts.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 64),
                child: MessageView(icon: Icons.insights_outlined, message: 'Your quiz results will appear here.'),
              )
            else
              for (final a in attempts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Builder(
                    builder: (context) {
                      final when = a.submittedAt?.toLocal();
                      final fraction = a.totalCount == 0 ? 0.0 : ((a.score ?? 0) / a.totalCount).clamp(0, 1).toDouble();
                      final ringColor = fraction >= 0.6
                          ? MpPalette.success
                          : fraction >= 0.35
                          ? MpPalette.warning
                          : MpPalette.danger;
                      return SoftCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        onTap: a.attemptId == null
                            ? null
                            : () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => SavedResultScreen(attemptId: a.attemptId!, quizId: a.quizId),
                                ),
                              ),
                        child: Row(
                          children: [
                            ProgressRing(
                              value: fraction,
                              size: 48,
                              stroke: 5,
                              color: ringColor,
                              child: Text(
                                '${(fraction * 100).round()}',
                                style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    a.quizTitle ?? 'Quiz',
                                    style: theme.textTheme.titleMedium,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                      if (when != null) '${when.day} ${_months[when.month - 1]}',
                                      a.mode == AttemptMode.ranked ? 'Ranked test' : 'Practice',
                                      '${a.correctCount} right · ${a.wrongCount} wrong',
                                    ].join(' · '),
                                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text('${formatScore(a.score)} / ${a.totalCount}', style: theme.textTheme.titleMedium),
                          ],
                        ),
                      );
                    },
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Profile
// ---------------------------------------------------------------------------

class _ProfileTab extends ConsumerWidget {
  const _ProfileTab();

  Future<void> _editName(BuildContext context, WidgetRef ref, Profile profile) async {
    final controller = TextEditingController(text: profile.fullName);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Your name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(helperText: 'Shown on leaderboards'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(88, 44)),
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || name == profile.fullName) return;
    try {
      await ref.read(contentRepositoryProvider).updateMyProfile(fullName: name, targetExam: profile.targetExam);
      ref.invalidate(profileProvider);
    } catch (e) {
      if (context.mounted) showMessage(context, friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final profile = ref.watch(profileProvider).value;
    final email = ref.watch(supabaseProvider).auth.currentUser?.email;
    final announcements = ref.watch(announcementsProvider).value ?? const <Announcement>[];
    final name = profile?.fullName.trim() ?? '';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        const _TabTitle('Profile'),
        const SizedBox(height: 8),
        SoftCard(
          onTap: profile == null ? null : () => _editName(context, ref, profile),
          child: Row(
            children: [
              IconTile(color: scheme.primary, letter: name.isEmpty ? 'M' : name[0], size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name.isEmpty ? 'Add your name' : name, style: theme.textTheme.titleLarge),
                    if (email != null)
                      Text(email, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              Icon(Icons.edit_outlined, color: scheme.onSurfaceVariant, size: 20),
            ],
          ),
        ),
        const SectionHeader('Announcements'),
        if (announcements.isEmpty)
          SoftCard(
            child: Text('Nothing new right now.', style: TextStyle(color: scheme.onSurfaceVariant)),
          )
        else
          for (final a in announcements.take(10))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SoftCard(
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const IconTile(color: MpPalette.warning, icon: Icons.campaign_rounded, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.title, style: theme.textTheme.titleMedium),
                          if (a.body.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(a.body, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: () => ref.read(supabaseProvider).auth.signOut(),
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Sign out'),
        ),
      ],
    );
  }
}
