import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'src/config.dart';
import 'src/offline_store.dart';
import 'src/providers.dart';
import 'src/push.dart';
import 'src/screens/home_screen.dart';
import 'src/screens/sign_in_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: AppConfig.supabaseUrl, publishableKey: AppConfig.supabaseKey);
  // The browser build is for development only and keeps nothing between reloads.
  final entries = kIsWeb ? MemoryEntryStore() : DriftEntryStore(AppDatabase());
  unawaited(PushService.init());
  runApp(
    ProviderScope(
      // Screens show their own "Try again" button; do not retry behind the student's back.
      retry: (_, _) => null,
      overrides: [offlineStoreProvider.overrideWithValue(OfflineStore(entries))],
      child: const MathsPartnerApp(),
    ),
  );
}

class MathsPartnerApp extends StatelessWidget {
  const MathsPartnerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Maths Partner',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: PushService.messengerKey,
      theme: buildMpTheme(Brightness.light),
      darkTheme: buildMpTheme(Brightness.dark),
      home: const AuthGate(),
    );
  }
}

/// Shows the sign-in screen or the app, and uploads waiting results when a connection returns.
class AuthGate extends ConsumerStatefulWidget {
  const AuthGate({super.key});

  @override
  ConsumerState<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends ConsumerState<AuthGate> {
  StreamSubscription<List<ConnectivityResult>>? _connectivity;

  @override
  void initState() {
    super.initState();
    _connectivity = Connectivity().onConnectivityChanged.listen((results) {
      if (results.any((r) => r != ConnectivityResult.none)) _sync();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  Future<void> _sync() async {
    if (!mounted || ref.read(userIdProvider) == null) return;
    final sync = ref.read(syncServiceProvider);
    await sync.refreshCount();
    final sent = await sync.syncNow();
    if (sent > 0 && mounted) {
      ref.invalidate(historyProvider);
      ref.invalidate(courseProgressProvider);
    }
  }

  @override
  void dispose() {
    _connectivity?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(userIdProvider, (previous, next) {
      // Signing in or out: leave any open screens and start from the top.
      if (previous != next) {
        Navigator.of(context).popUntil((route) => route.isFirst);
        if (next != null) _sync();
      }
    });
    return ref.watch(userIdProvider) == null ? const SignInScreen() : const HomeScreen();
  }
}
