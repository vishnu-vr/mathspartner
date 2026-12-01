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

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String action = 'Delete',
}) async {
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
Future<String?> askText(
  BuildContext context, {
  required String title,
  String initial = '',
  String label = 'Name',
}) async {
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

// ---------------------------------------------------------------------------
// Shared pieces of the Workspace layout
// ---------------------------------------------------------------------------

/// The teal "MP" tile used in the sidebar and on the sign-in card.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: MpPalette.brand, borderRadius: BorderRadius.circular(size * 0.28)),
    child: Text(
      'MP',
      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.4, letterSpacing: -0.5),
    ),
  );
}

/// A small bold label above a form field.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
    ),
  );
}

/// A rounded status label.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label, this.positive = true});

  final String label;
  final bool positive;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: positive ? const Color(0xFFDCFCE7) : MpPalette.faint,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: positive ? const Color(0xFF166534) : MpPalette.muted,
      ),
    ),
  );
}

/// The header strip at the top of a right-hand pane or page.
class PaneHeader extends StatelessWidget {
  const PaneHeader({super.key, required this.title, this.breadcrumb, this.actions = const []});

  final String title;
  final String? breadcrumb;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(24, 14, 24, 14),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: MpPalette.line)),
    ),
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      runSpacing: 10,
      spacing: 12,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (breadcrumb != null && breadcrumb!.isNotEmpty)
              Text(breadcrumb!, style: const TextStyle(fontSize: 12, color: MpPalette.muted)),
            Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.2)),
          ],
        ),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
      ],
    ),
  );
}

/// Compact button sizes for toolbars (the theme's default is sized for phones).
ButtonStyle get compactFilled => FilledButton.styleFrom(
  minimumSize: const Size(0, 38),
  padding: const EdgeInsets.symmetric(horizontal: 16),
  textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
);
ButtonStyle get compactOutlined => OutlinedButton.styleFrom(
  minimumSize: const Size(0, 38),
  padding: const EdgeInsets.symmetric(horizontal: 14),
  textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
);
