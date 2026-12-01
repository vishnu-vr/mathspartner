import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'offline_store.dart';
import 'sync.dart';

final supabaseProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);

final contentRepositoryProvider = Provider((ref) => ContentRepository(ref.watch(supabaseProvider)));
final attemptRepositoryProvider = Provider((ref) => AttemptRepository(ref.watch(supabaseProvider)));
final fileStoreProvider = Provider((ref) => FileStore(ref.watch(supabaseProvider)));

/// Set in main() once the local database is open.
final offlineStoreProvider = Provider<OfflineStore>((ref) => throw UnimplementedError('overridden in main'));

final syncServiceProvider = Provider<SyncService>((ref) {
  final service = SyncService(
    store: ref.watch(offlineStoreProvider),
    submit: ref.watch(attemptRepositoryProvider).submit,
  );
  ref.onDispose(service.pendingCount.dispose);
  return service;
});

final authStateProvider = StreamProvider<AuthState>((ref) => ref.watch(supabaseProvider).auth.onAuthStateChange);

/// The signed-in user's id, or null.
final userIdProvider = Provider<String?>((ref) {
  ref.watch(authStateProvider);
  return ref.watch(supabaseProvider).auth.currentUser?.id;
});

final profileProvider = FutureProvider<Profile?>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(contentRepositoryProvider).myProfile();
});

final coursesProvider = FutureProvider<List<Course>>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(contentRepositoryProvider).courses();
});

final courseProgressProvider = FutureProvider<Map<String, CourseProgress>>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(contentRepositoryProvider).courseProgress();
});

final outlineProvider = FutureProvider.family<CourseOutline, String>(
  (ref, courseId) => ref.watch(contentRepositoryProvider).outline(courseId),
);

final completedLessonsProvider = FutureProvider.family<Set<String>, String>(
  (ref, courseId) => ref.watch(contentRepositoryProvider).completedLessonIds(courseId),
);

final historyProvider = FutureProvider<List<AttemptResult>>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(attemptRepositoryProvider).history();
});

final announcementsProvider = FutureProvider<List<Announcement>>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(contentRepositoryProvider).announcements();
});

/// Quizzes the student left part-way on this phone.
final inProgressProvider = FutureProvider<List<Json>>((ref) => ref.watch(offlineStoreProvider).sessions());

final downloadsProvider = FutureProvider<List<QuizBundle>>((ref) => ref.watch(offlineStoreProvider).bundles());

final leaderboardProvider = FutureProvider.family<List<LeaderboardEntry>, String>(
  (ref, quizId) => ref.watch(attemptRepositoryProvider).leaderboard(quizId),
);

/// Call after anything that changes progress, so lists show fresh numbers.
void refreshProgress(WidgetRef ref, {String? courseId}) {
  ref.invalidate(courseProgressProvider);
  ref.invalidate(inProgressProvider);
  ref.invalidate(historyProvider);
  if (courseId != null) ref.invalidate(completedLessonsProvider(courseId));
}
