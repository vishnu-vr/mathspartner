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
    final scheme = Theme.of(context).colorScheme;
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
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: scheme.outlineVariant))),
        child: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
            NavigationDestination(
              icon: Icon(Icons.download_outlined),
              selectedIcon: Icon(Icons.download),
              label: 'Downloads',
            ),
            NavigationDestination(
              icon: Icon(Icons.bar_chart_outlined),
              selectedIcon: Icon(Icons.bar_chart),
              label: 'Results',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Profile',
            ),
          ],
        ),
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
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 12),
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

/// A row in a plain list: title, subtitle, something on the right, a divider below.
class _ListRow extends StatelessWidget {
  const _ListRow({required this.title, this.subtitle, this.trailing, this.onTap, this.divider = true});

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: divider ? Border(bottom: BorderSide(color: scheme.surfaceContainerHigh)) : null,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleMedium?.copyWith(fontSize: 15)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: theme.colorScheme.surfaceContainer, borderRadius: BorderRadius.circular(12)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: theme.textTheme.titleLarge?.copyWith(fontSize: 20)),
            const SizedBox(height: 2),
            Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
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
    final inProgress = ref.watch(inProgressProvider).value ?? const <Json>[];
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
          ref.invalidate(inProgressProvider);
          return ref.refresh(coursesProvider.future);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_greeting(), style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                        Text(
                          firstName.isEmpty ? 'Welcome' : firstName,
                          style: theme.textTheme.headlineMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainer,
                      shape: BoxShape.circle,
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Text(
                      firstName.isEmpty ? 'M' : firstName[0].toUpperCase(),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
            ),
            if (inProgress.isNotEmpty) ...[
              const SizedBox(height: 24),
              _ContinueCard(session: inProgress.first),
            ],
            const SizedBox(height: 24),
            Row(
              children: [
                _Stat(value: '$lessonsDone', label: 'Lessons done'),
                const SizedBox(width: 10),
                _Stat(value: '${history.length}', label: 'Tests taken'),
                const SizedBox(width: 10),
                _Stat(value: average == null ? '–' : '${(average * 100).round()}%', label: 'Avg. score'),
              ],
            ),
            const SizedBox(height: 28),
            Text('Courses', style: theme.textTheme.titleMedium?.copyWith(fontSize: 17)),
            const SizedBox(height: 4),
            if (courses.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 40),
                child: MessageView(icon: Icons.menu_book_outlined, message: 'No courses yet. Check back soon.'),
              )
            else
              for (final (i, c) in courses.indexed)
                Builder(
                  builder: (context) {
                    final p = progress[c.id];
                    final total = p?.totalLessons ?? 0;
                    final done = p?.completedLessons ?? 0;
                    final percent = total == 0 ? 0 : (done * 100 / total).round();
                    return _ListRow(
                      title: c.title,
                      subtitle: total == 0
                          ? (c.description.isEmpty ? 'Coming soon' : c.description)
                          : '$total lesson${total == 1 ? '' : 's'} · ${done == 0 ? 'not started' : '$done done'}',
                      divider: i < courses.length - 1,
                      trailing: Text(
                        '$percent%',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: done == 0 ? scheme.onSurfaceVariant : scheme.primary,
                        ),
                      ),
                      onTap: () async {
                        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CourseScreen(course: c)));
                        refreshProgress(ref, courseId: c.id);
                      },
                    );
                  },
                ),
          ],
        ),
      ),
    );
  }
}

class _ContinueCard extends ConsumerWidget {
  const _ContinueCard({required this.session});

  final Json session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quizId = session['quiz_id'] as String;
    final title = (session['title'] as String?)?.trim();
    final answered = session['answered'] as int? ?? 0;
    final total = session['total'] as int? ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'CONTINUE',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 8),
            Text(title == null || title.isEmpty ? 'Your quiz' : title, style: theme.textTheme.titleMedium?.copyWith(fontSize: 18)),
            if (total > 0) ...[
              const SizedBox(height: 4),
              Text(
                '$answered of $total answered',
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(value: answered / total, minHeight: 6),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => QuizIntroScreen(quizId: quizId, title: title ?? 'Quiz')),
                );
                refreshProgress(ref);
              },
              child: const Text('Resume'),
            ),
          ],
        ),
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
    final scheme = Theme.of(context).colorScheme;
    return AsyncView<List<QuizBundle>>(
      value: ref.watch(downloadsProvider),
      onRetry: () => ref.invalidate(downloadsProvider),
      builder: (bundles) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          const _TabTitle('Downloads', subtitle: 'Ready to use without internet'),
          if (bundles.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 56),
              child: MessageView(
                icon: Icons.download_outlined,
                message: 'Open a practice quiz and tap the download button. It will appear here.',
              ),
            )
          else
            for (final (i, b) in bundles.indexed)
              _ListRow(
                title: b.title,
                subtitle:
                    '${b.questions.length} question${b.questions.length == 1 ? '' : 's'}'
                    '${b.durationSeconds == null ? '' : ' · ${(b.durationSeconds! / 60).ceil()} min'}',
                divider: i < bundles.length - 1,
                trailing: Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => QuizIntroScreen(quizId: b.quizId, title: b.title)),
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
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            const _TabTitle('Results'),
            ValueListenableBuilder<int>(
              valueListenable: sync.pendingCount,
              builder: (context, count, _) => count == 0
                  ? const SizedBox.shrink()
                  : Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.cloud_upload_outlined, size: 20, color: scheme.onSurfaceVariant),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '$count result${count == 1 ? '' : 's'} waiting to upload',
                              style: theme.textTheme.bodyMedium,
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
            if (attempts.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 56),
                child: MessageView(icon: Icons.bar_chart_outlined, message: 'Your test results will appear here.'),
              )
            else
              for (final (i, a) in attempts.indexed)
                Builder(
                  builder: (context) {
                    final when = a.submittedAt?.toLocal();
                    return _ListRow(
                      title: a.quizTitle ?? 'Quiz',
                      subtitle: [
                        if (when != null) '${when.day} ${_months[when.month - 1]}',
                        a.mode == AttemptMode.ranked ? 'Ranked test' : 'Practice',
                        '${a.correctCount} right · ${a.wrongCount} wrong',
                      ].join(' · '),
                      divider: i < attempts.length - 1,
                      trailing: Text('${formatScore(a.score)} / ${a.totalCount}', style: theme.textTheme.titleSmall),
                      onTap: a.attemptId == null
                          ? null
                          : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => SavedResultScreen(attemptId: a.attemptId!, quizId: a.quizId),
                              ),
                            ),
                    );
                  },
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
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        const _TabTitle('Profile'),
        Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: profile == null ? null : () => _editName(context, ref, profile),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
                    child: Text(
                      name.isEmpty ? 'M' : name[0].toUpperCase(),
                      style: theme.textTheme.titleLarge?.copyWith(color: scheme.primary),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name.isEmpty ? 'Add your name' : name, style: theme.textTheme.titleMedium?.copyWith(fontSize: 17)),
                        if (email != null)
                          Text(email, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  Icon(Icons.edit_outlined, size: 20, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 28),
        Text('Announcements', style: theme.textTheme.titleMedium?.copyWith(fontSize: 17)),
        const SizedBox(height: 4),
        if (announcements.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text('Nothing new right now.', style: TextStyle(color: scheme.onSurfaceVariant)),
          )
        else
          for (final (i, a) in announcements.take(10).indexed)
            _ListRow(
              title: a.title,
              subtitle: a.body.isEmpty ? null : a.body,
              divider: i < announcements.take(10).length - 1,
            ),
        const SizedBox(height: 28),
        OutlinedButton.icon(
          onPressed: () => ref.read(supabaseProvider).auth.signOut(),
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
        ),
      ],
    );
  }
}
