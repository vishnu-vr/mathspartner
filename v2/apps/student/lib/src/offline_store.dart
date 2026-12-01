import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:mp_core/mp_core.dart';

part 'offline_store.g.dart';

// ---------------------------------------------------------------------------
// Storage: one small table of JSON documents, keyed by (kind, id).
// ---------------------------------------------------------------------------

class Entries extends Table {
  TextColumn get kind => text()();
  TextColumn get id => text()();
  TextColumn get payload => text()();
  DateTimeColumn get savedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {kind, id};
}

@DriftDatabase(tables: [Entries])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? driftDatabase(name: 'mathspartner'));

  @override
  int get schemaVersion => 1;
}

abstract class EntryStore {
  Future<void> put(String kind, String id, String payload);
  Future<String?> get(String kind, String id);
  Future<Map<String, String>> all(String kind);
  Future<void> delete(String kind, String id);
}

/// On the phone: SQLite through drift.
class DriftEntryStore implements EntryStore {
  DriftEntryStore(this._db);

  final AppDatabase _db;

  @override
  Future<void> put(String kind, String id, String payload) => _db
      .into(_db.entries)
      .insertOnConflictUpdate(EntriesCompanion.insert(kind: kind, id: id, payload: payload, savedAt: DateTime.now()));

  @override
  Future<String?> get(String kind, String id) async {
    final row = await (_db.select(_db.entries)..where((e) => e.kind.equals(kind) & e.id.equals(id))).getSingleOrNull();
    return row?.payload;
  }

  @override
  Future<Map<String, String>> all(String kind) async {
    final rows = await (_db.select(_db.entries)
          ..where((e) => e.kind.equals(kind))
          ..orderBy([(e) => OrderingTerm.asc(e.savedAt)]))
        .get();
    return {for (final r in rows) r.id: r.payload};
  }

  @override
  Future<void> delete(String kind, String id) =>
      (_db.delete(_db.entries)..where((e) => e.kind.equals(kind) & e.id.equals(id))).go();
}

/// In the browser (development only) and in tests: nothing survives a restart.
class MemoryEntryStore implements EntryStore {
  final _data = <String, Map<String, String>>{};

  @override
  Future<void> put(String kind, String id, String payload) async => (_data[kind] ??= {})[id] = payload;

  @override
  Future<String?> get(String kind, String id) async => _data[kind]?[id];

  @override
  Future<Map<String, String>> all(String kind) async => Map.of(_data[kind] ?? const {});

  @override
  Future<void> delete(String kind, String id) async => _data[kind]?.remove(id);
}

// ---------------------------------------------------------------------------
// What the app keeps on the device
// ---------------------------------------------------------------------------

/// A finished practice attempt waiting to be sent to the server.
class PendingAttempt {
  PendingAttempt({
    required this.clientAttemptId,
    required this.quizId,
    required this.quizTitle,
    required this.answers,
    required this.startedAt,
    required this.durationSeconds,
  });

  final String clientAttemptId;
  final String quizId;
  final String quizTitle;
  final Map<String, String?> answers;
  final DateTime startedAt;
  final int durationSeconds;

  Json toJson() => {
    'client_attempt_id': clientAttemptId,
    'quiz_id': quizId,
    'quiz_title': quizTitle,
    'answers': answers,
    'started_at': startedAt.toUtc().toIso8601String(),
    'duration_seconds': durationSeconds,
  };

  factory PendingAttempt.fromJson(Json j) => PendingAttempt(
    clientAttemptId: j['client_attempt_id'] as String,
    quizId: j['quiz_id'] as String,
    quizTitle: (j['quiz_title'] as String?) ?? '',
    answers: {for (final e in (j['answers'] as Map).entries) e.key as String: e.value as String?},
    startedAt: DateTime.parse(j['started_at'] as String),
    durationSeconds: j['duration_seconds'] as int,
  );
}

class OfflineStore {
  OfflineStore(this._entries);

  final EntryStore _entries;

  static const _bundles = 'bundle';
  static const _sessions = 'session';
  static const _pending = 'pending';
  static const _files = 'file';

  // Downloaded quizzes -------------------------------------------------------

  Future<void> saveBundle(QuizBundle bundle) => _entries.put(_bundles, bundle.quizId, jsonEncode(bundle.toJson()));

  Future<QuizBundle?> bundle(String quizId) async {
    final text = await _entries.get(_bundles, quizId);
    return text == null ? null : QuizBundle.fromJson(jsonDecode(text) as Json);
  }

  Future<List<QuizBundle>> bundles() async {
    final all = await _entries.all(_bundles);
    return [for (final text in all.values) QuizBundle.fromJson(jsonDecode(text) as Json)]
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  Future<void> removeBundle(String quizId) => _entries.delete(_bundles, quizId);

  // A quiz in progress, so closing the app does not lose answers ---------------

  Future<void> saveSession(String quizId, Json session) => _entries.put(_sessions, quizId, jsonEncode(session));

  Future<Json?> session(String quizId) async {
    final text = await _entries.get(_sessions, quizId);
    return text == null ? null : jsonDecode(text) as Json;
  }

  Future<void> clearSession(String quizId) => _entries.delete(_sessions, quizId);

  /// Quizzes left part-way, most recently touched first.
  Future<List<Json>> sessions() async {
    final all = await _entries.all(_sessions);
    final list = [
      for (final e in all.entries) {...(jsonDecode(e.value) as Json), 'quiz_id': e.key},
    ]..sort((a, b) => '${b['saved_at'] ?? ''}'.compareTo('${a['saved_at'] ?? ''}'));
    return list;
  }

  // Attempts waiting to sync -------------------------------------------------

  Future<void> addPending(PendingAttempt attempt) =>
      _entries.put(_pending, attempt.clientAttemptId, jsonEncode(attempt.toJson()));

  Future<List<PendingAttempt>> pending() async {
    final all = await _entries.all(_pending);
    return [for (final text in all.values) PendingAttempt.fromJson(jsonDecode(text) as Json)];
  }

  Future<void> removePending(String clientAttemptId) => _entries.delete(_pending, clientAttemptId);

  // Files (PDFs) opened before, so they open again without a connection --------

  Future<void> saveFile(String path, Uint8List bytes) => _entries.put(_files, path, base64Encode(bytes));

  Future<Uint8List?> file(String path) async {
    final text = await _entries.get(_files, path);
    return text == null ? null : base64Decode(text);
  }
}
