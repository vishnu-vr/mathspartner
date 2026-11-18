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

/// The shared theme, with form fields that keep their label inside the field: the admin
/// panel's forms rely on labels, where the student app uses placeholder text.
ThemeData _adminTheme(Brightness brightness) {
  final base = buildMpTheme(brightness);
  final radius = BorderRadius.circular(12);
  return base.copyWith(
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: base.colorScheme.surfaceContainer,
      border: UnderlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      enabledBorder: UnderlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      focusedBorder: UnderlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: base.colorScheme.primary, width: 2),
      ),
    ),
  );
}

class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Maths Partner Admin',
    debugShowCheckedModeBanner: false,
    theme: _adminTheme(Brightness.light),
    darkTheme: _adminTheme(Brightness.dark),
    home: const _Gate(),
  );
}

/// Sign-in, then a check that the account is an admin, then the panel.
class _Gate extends ConsumerWidget {
  const _Gate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(userIdProvider) == null) return const _SignIn();
    return ref.watch(profileProvider).when(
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
          FilledButton.tonal(
            onPressed: () => ref.read(supabaseProvider).auth.signOut(),
            child: const Text('Sign out'),
          ),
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

  Future<void> _submit() async {
    setState(() => _busy = true);
    await guard(
      context,
      () => ref.read(supabaseProvider).auth.signInWithPassword(email: _email.text.trim(), password: _password.text),
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Maths Partner Admin', style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            TextField(controller: _email, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _busy ? null : _submit, child: const Text('Sign in')),
          ],
        ),
      ),
    ),
  );
}

class _Shell extends ConsumerStatefulWidget {
  const _Shell();

  @override
  ConsumerState<_Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<_Shell> {
  int _page = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Row(
      children: [
        NavigationRail(
          selectedIndex: _page,
          onDestinationSelected: (i) => setState(() => _page = i),
          labelType: NavigationRailLabelType.all,
          destinations: const [
            NavigationRailDestination(icon: Icon(Icons.menu_book_outlined), label: Text('Content')),
            NavigationRailDestination(icon: Icon(Icons.campaign_outlined), label: Text('Announce')),
            NavigationRailDestination(icon: Icon(Icons.people_outline), label: Text('Students')),
          ],
          trailing: Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: IconButton(
                  tooltip: 'Sign out',
                  icon: const Icon(Icons.logout),
                  onPressed: () => ref.read(supabaseProvider).auth.signOut(),
                ),
              ),
            ),
          ),
        ),
        const VerticalDivider(width: 1),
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
