import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'src/common.dart';
import 'src/content_page.dart';
import 'src/other_pages.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: AdminConfig.supabaseUrl, publishableKey: AdminConfig.supabaseKey);
  runApp(ProviderScope(retry: (_, _) => null, child: const AdminApp()));
}

class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Maths Partner Admin',
    debugShowCheckedModeBanner: false,
    theme: buildMpTheme(),
    themeMode: ThemeMode.light,
    home: const _Gate(),
  );
}

/// Sign-in, then a check that the account is an admin, then the panel.
class _Gate extends ConsumerWidget {
  const _Gate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(userIdProvider) == null) return const _SignIn();
    return ref
        .watch(profileProvider)
        .when(
          loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (e, _) => _Blocked(message: friendlyError(e)),
          data: (profile) => profile != null && profile.isAdmin
              ? const _Shell()
              : const _Blocked(message: 'This account is not an admin. Ask the owner to give it admin access.'),
        );
  }
}

class _Blocked extends ConsumerWidget {
  const _Blocked({required this.message});

  final String message;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: () => ref.read(supabaseProvider).auth.signOut(), child: const Text('Sign out')),
        ],
      ),
    ),
  );
}

class _SignIn extends ConsumerStatefulWidget {
  const _SignIn();

  @override
  ConsumerState<_SignIn> createState() => _SignInState();
}

class _SignInState extends ConsumerState<_SignIn> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(supabaseProvider).auth.signInWithPassword(email: _email.text.trim(), password: _password.text);
    } on AuthException catch (e) {
      if (mounted) {
        setState(() => _error = e.code == 'invalid_credentials' ? 'That email and password do not match.' : e.message);
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: MpPalette.tint,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Container(
            width: 400,
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: MpPalette.line),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Align(alignment: Alignment.centerLeft, child: BrandMark(size: 44)),
                const SizedBox(height: 20),
                Text('Sign in to admin', style: theme.textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text(
                  'Maths Partner content and students',
                  style: theme.textTheme.bodyMedium?.copyWith(color: MpPalette.muted),
                ),
                const SizedBox(height: 24),
                const FieldLabel('Email'),
                TextField(controller: _email, keyboardType: TextInputType.emailAddress),
                const SizedBox(height: 14),
                const FieldLabel('Password'),
                TextField(controller: _password, obscureText: true, onSubmitted: (_) => _submit()),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Text(_error!, style: const TextStyle(color: MpPalette.danger)),
                ],
                const SizedBox(height: 20),
                FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Signing in…' : 'Sign in')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Shell extends ConsumerStatefulWidget {
  const _Shell();

  @override
  ConsumerState<_Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<_Shell> {
  int _page = 0;

  static const _items = [
    (Icons.menu_book_outlined, 'Content'),
    (Icons.campaign_outlined, 'Announcements'),
    (Icons.people_outline, 'Students'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final email = ref.watch(supabaseProvider).auth.currentUser?.email ?? '';
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 232,
            decoration: const BoxDecoration(
              color: MpPalette.tint,
              border: Border(right: BorderSide(color: MpPalette.line)),
            ),
            padding: const EdgeInsets.fromLTRB(14, 20, 14, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 22),
                  child: Row(
                    children: [
                      const BrandMark(size: 32),
                      const SizedBox(width: 10),
                      Text('Maths Partner', style: theme.textTheme.titleSmall?.copyWith(fontSize: 15)),
                    ],
                  ),
                ),
                for (final (i, item) in _items.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: _NavItem(
                      icon: item.$1,
                      label: item.$2,
                      selected: _page == i,
                      onTap: () => setState(() => _page = i),
                    ),
                  ),
                const Spacer(),
                const Divider(),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        email,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: MpPalette.muted),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Sign out',
                      icon: const Icon(Icons.logout, size: 20),
                      onPressed: () => ref.read(supabaseProvider).auth.signOut(),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: switch (_page) {
              0 => const ContentPage(),
              1 => const AnnouncementsPage(),
              _ => const StudentsPage(),
            },
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? Colors.white : Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: selected ? const BorderSide(color: MpPalette.line) : BorderSide.none,
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 19, color: selected ? MpPalette.brand : const Color(0xFF334155)),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? MpPalette.ink : const Color(0xFF334155),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
