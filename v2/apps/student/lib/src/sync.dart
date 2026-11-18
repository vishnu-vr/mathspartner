import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mp_core/mp_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'offline_store.dart';

/// Signature of [AttemptRepository.submit], so tests can stand in for the server.
typedef SubmitAttempt = Future<AttemptResult> Function({
  required String quizId,
  required String clientAttemptId,
  required Map<String, String?> answers,
  DateTime? startedAt,
  int? durationSeconds,
});

/// Sends practice attempts that were finished offline. The server grades them again and
/// ignores repeats (same client attempt id), so sending twice is harmless.
class SyncService {
  SyncService({required OfflineStore store, required SubmitAttempt submit})
    : _store = store, // ignore: prefer_initializing_formals
      _submit = submit; // ignore: prefer_initializing_formals

  final OfflineStore _store;
  final SubmitAttempt _submit;
  Future<int>? _running;

  /// Number of attempts still waiting; screens listen to show a "waiting to sync" note.
  final pendingCount = ValueNotifier<int>(0);

  Future<void> refreshCount() async => pendingCount.value = (await _store.pending()).length;

  /// Tries to send everything that is waiting. Returns how many were sent.
  /// Calls made while a run is in progress share that run.
  Future<int> syncNow() => _running ??= _run().whenComplete(() => _running = null);

  Future<int> _run() async {
    var sent = 0;
    for (final attempt in await _store.pending()) {
      try {
        await _submit(
          quizId: attempt.quizId,
          clientAttemptId: attempt.clientAttemptId,
          answers: attempt.answers,
          startedAt: attempt.startedAt,
          durationSeconds: attempt.durationSeconds,
        );
        await _store.removePending(attempt.clientAttemptId);
        sent++;
      } on PostgrestException catch (e) {
        if (isPermanent(e)) {
          // The quiz was deleted or is no longer open to this student: it can never be stored.
          await _store.removePending(attempt.clientAttemptId);
        } else {
          break; // server trouble: try again later, keep the order
        }
      } catch (_) {
        break; // no connection: try again later
      }
    }
    await refreshCount();
    return sent;
  }

  /// Errors that will not go away by retrying (bad request, not found, not allowed).
  static bool isPermanent(PostgrestException e) {
    const codes = {'P0002', '22023', '42501', '23503'};
    return codes.contains(e.code);
  }
}
