import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Build-time settings; the defaults point at a local `supabase start`.
class AdminConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: 'http://127.0.0.1:54321');
  static const supabaseKey = String.fromEnvironment(
    'SUPABASE_KEY',
    defaultValue: 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH', // the public key every local Supabase uses
  );
}

final supabaseProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);
final adminRepositoryProvider = Provider((ref) => AdminRepository(ref.watch(supabaseProvider)));
final contentRepositoryProvider = Provider((ref) => ContentRepository(ref.watch(supabaseProvider)));
final fileStoreProvider = Provider((ref) => FileStore(ref.watch(supabaseProvider)));

final authStateProvider = StreamProvider<AuthState>((ref) => ref.watch(supabaseProvider).auth.onAuthStateChange);

final userIdProvider = Provider<String?>((ref) {
  ref.watch(authStateProvider);
  return ref.watch(supabaseProvider).auth.currentUser?.id;
});

final profileProvider = FutureProvider<Profile?>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(contentRepositoryProvider).myProfile();
});

final coursesProvider = FutureProvider<List<Course>>((ref) => ref.watch(contentRepositoryProvider).courses());

final outlineProvider = FutureProvider.family<CourseOutline, String>(
  (ref, courseId) => ref.watch(contentRepositoryProvider).outline(courseId),
);

final announcementsProvider = FutureProvider<List<Announcement>>(
  (ref) => ref.watch(contentRepositoryProvider).announcements(limit: 200),
);

final studentsProvider = FutureProvider<List<Profile>>((ref) => ref.watch(adminRepositoryProvider).students());

String friendlyError(Object error) {
  if (error is AuthException) return error.message;
  if (error is PostgrestException) {
    return error.code == '42501' ? 'This account is not allowed to do that.' : error.message;
  }
  if (error is StorageException) return error.message;
  if (error is StateError) return error.message;
  return 'Something went wrong: $error';
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Runs [action] and shows any error as a snackbar. Returns true when it worked.
Future<bool> guard(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } catch (e) {
    if (context.mounted) showMessage(context, friendlyError(e));
    return false;
  }
}

Future<bool> confirm(BuildContext context, {required String title, required String message, String action = 'Delete'}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
      ],
    ),
  );
  return ok == true;
}

/// Asks for one line of text. Returns null when cancelled or left empty.
Future<String?> askText(BuildContext context, {required String title, String initial = '', String label = 'Name'}) async {
  final controller = TextEditingController(text: initial);
  final text = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: label),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Save')),
      ],
    ),
  );
  final trimmed = text?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.onRetry, required this.builder});

  final AsyncValue<T> value;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) => value.when(
    skipLoadingOnRefresh: true,
    data: builder,
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (error, _) => Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(friendlyError(error)),
          const SizedBox(height: 12),
          FilledButton.tonal(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}
