import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';

import '../providers.dart';
import '../widgets.dart';

class LeaderboardScreen extends ConsumerWidget {
  const LeaderboardScreen({super.key, required this.quizId, required this.title});

  final String quizId;
  final String title;

  static const _medals = [Color(0xFFEAB308), Color(0xFF94A3B8), Color(0xFFB45309)];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(title, style: theme.textTheme.titleSmall)),
      body: Centered(
        child: AsyncView<List<LeaderboardEntry>>(
          value: ref.watch(leaderboardProvider(quizId)),
          onRetry: () => ref.invalidate(leaderboardProvider(quizId)),
          builder: (entries) => RefreshIndicator(
            onRefresh: () => ref.refresh(leaderboardProvider(quizId).future),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                Text('Leaderboard', style: theme.textTheme.headlineMedium),
                const SizedBox(height: 4),
                Text(
                  entries.isEmpty
                      ? 'First attempts only, ranked by score and then time'
                      : '${entries.length} student${entries.length == 1 ? '' : 's'} · first attempts only',
                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 20),
                if (entries.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 48),
                    child: MessageView(icon: Icons.emoji_events_outlined, message: 'No one has taken this test yet. Be the first.'),
                  ),
                for (final e in entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SoftCard(
                      color: e.isMe ? scheme.primaryContainer : null,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: e.rank <= 3 ? _medals[e.rank - 1] : scheme.surfaceContainer,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              '${e.rank}',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: e.rank <= 3 ? Colors.white : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${e.fullName.isEmpty ? 'Student' : e.fullName}${e.isMe ? ' (you)' : ''}',
                                  style: theme.textTheme.titleMedium,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (e.durationSeconds != null)
                                  Text(
                                    'Time ${formatDuration(e.durationSeconds!)}',
                                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                              ],
                            ),
                          ),
                          Text(formatScore(e.score), style: theme.textTheme.titleLarge),
                        ],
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
