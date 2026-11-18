import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';
import 'question_import.dart';

List<Json> _rows(Object? data) => [for (final r in data as List) r as Json];

/// The only place that talks to file storage. If files ever move to another host
/// (for example Cloudflare R2), this is the class to change.
class FileStore {
  FileStore(this._client);

  static const bucket = 'content';
  final SupabaseClient _client;

  /// Where a lesson's file lives: `lessons/{lesson id}/{file name}`.
  static String pathFor(String lessonId, String fileName) {
    final safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    return 'lessons/$lessonId/$safe';
  }

  /// A temporary link the app can open or stream.
  Future<String> signedUrl(String path, {int expiresInSeconds = 3600}) =>
      _client.storage.from(bucket).createSignedUrl(path, expiresInSeconds);

  Future<Uint8List> download(String path) => _client.storage.from(bucket).download(path);

  Future<void> upload(String path, Uint8List bytes, {required String contentType}) async {
    await _client.storage
        .from(bucket)
        .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: contentType, upsert: true));
  }

  Future<void> remove(List<String> paths) async {
    if (paths.isEmpty) return;
    await _client.storage.from(bucket).remove(paths);
  }

  /// Deletes every file stored for the given lessons (call before deleting the lessons).
  Future<void> removeLessonFiles(Iterable<String> lessonIds) async {
    for (final id in lessonIds) {
      final files = await _client.storage.from(bucket).list(path: 'lessons/$id');
      await remove([for (final f in files) 'lessons/$id/${f.name}']);
    }
  }
}

/// Reading content and recording progress, as the signed-in user.
class ContentRepository {
  ContentRepository(this._client);

  final SupabaseClient _client;

  Future<Profile?> myProfile() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return null;
    final row = await _client.from('profiles').select().eq('id', uid).maybeSingle();
    return row == null ? null : Profile.fromJson(row);
  }

  Future<void> updateMyProfile({required String fullName, String? targetExam}) async {
    final uid = _client.auth.currentUser!.id;
    await _client.from('profiles').update({'full_name': fullName.trim(), 'target_exam': targetExam}).eq('id', uid);
  }

  Future<List<Course>> courses() async {
    final data = await _client.from('courses').select().order('position').order('title');
    return [for (final r in _rows(data)) Course.fromJson(r)];
  }

  Future<CourseOutline> outline(String courseId) async {
    final results = await Future.wait([
      _client.from('sections').select().eq('course_id', courseId),
      _client.from('lessons').select().eq('course_id', courseId),
    ]);
    return CourseOutline(
      sections: [for (final r in _rows(results[0])) Section.fromJson(r)],
      lessons: [for (final r in _rows(results[1])) Lesson.fromJson(r)],
    );
  }

  Future<Lesson?> lesson(String lessonId) async {
    final row = await _client.from('lessons').select().eq('id', lessonId).maybeSingle();
    return row == null ? null : Lesson.fromJson(row);
  }

  Future<QuizBundle> quizBundle(String quizId) async {
    final data = await _client.rpc('quiz_bundle', params: {'p_quiz_id': quizId});
    if (data == null) throw StateError('This quiz is not available.');
    return QuizBundle.fromJson(data as Json);
  }

  /// Progress per course, keyed by course id.
  Future<Map<String, CourseProgress>> courseProgress() async {
    final data = await _client.from('course_progress').select();
    return {for (final r in _rows(data)) r['course_id'] as String: CourseProgress.fromJson(r)};
  }

  /// Ids of the lessons the signed-in user has completed in a course.
  Future<Set<String>> completedLessonIds(String courseId) async {
    final data = await _client
        .from('lesson_progress')
        .select('lesson_id, lessons!inner(course_id)')
        .eq('status', 'completed')
        .eq('lessons.course_id', courseId);
    return {for (final r in _rows(data)) r['lesson_id'] as String};
  }

  Future<void> markLesson(String lessonId, {required bool completed}) async {
    final uid = _client.auth.currentUser!.id;
    await _client.from('lesson_progress').upsert({
      'user_id': uid,
      'lesson_id': lessonId,
      'status': completed ? 'completed' : 'in_progress',
      'completed_at': completed ? DateTime.now().toUtc().toIso8601String() : null,
    });
  }

  Future<void> enroll(String courseId) async {
    final uid = _client.auth.currentUser!.id;
    // Insert-or-ignore: enrolling twice is fine, and students may not update enrollment rows.
    await _client.from('enrollments').upsert({'user_id': uid, 'course_id': courseId}, ignoreDuplicates: true);
  }

  Future<List<Announcement>> announcements({int limit = 50}) async {
    final data = await _client.from('announcements').select().order('created_at', ascending: false).limit(limit);
    return [for (final r in _rows(data)) Announcement.fromJson(r)];
  }
}

/// Starting, submitting and reading quiz attempts. Grading always happens on the server.
class AttemptRepository {
  AttemptRepository(this._client);

  final SupabaseClient _client;

  /// Opens (or resumes) a ranked test; the server's clock starts here.
  Future<StartedAttempt> start({required String quizId, required String clientAttemptId}) async {
    final data = await _client.rpc(
      'start_attempt',
      params: {'p_quiz_id': quizId, 'p_client_attempt_id': clientAttemptId},
    );
    return StartedAttempt.fromJson(data as Json);
  }

  /// Sends answers for grading. Safe to repeat with the same [clientAttemptId].
  /// [answers] maps question id to the chosen option id (null = skipped).
  Future<AttemptResult> submit({
    required String quizId,
    required String clientAttemptId,
    required Map<String, String?> answers,
    DateTime? startedAt,
    int? durationSeconds,
  }) async {
    final data = await _client.rpc(
      'submit_attempt',
      params: {
        'p_quiz_id': quizId,
        'p_client_attempt_id': clientAttemptId,
        'p_answers': [
          for (final e in answers.entries) {'question_id': e.key, 'option_id': e.value},
        ],
        'p_started_at': startedAt?.toUtc().toIso8601String(),
        'p_duration_seconds': durationSeconds,
      },
    );
    return AttemptResult.fromJson(data as Json);
  }

  Future<AttemptResult> result(String attemptId) async {
    final data = await _client.rpc('attempt_result', params: {'p_attempt_id': attemptId});
    return AttemptResult.fromJson(data as Json);
  }

  /// The signed-in user's submitted attempts, newest first (summary only).
  Future<List<AttemptResult>> history({int limit = 100}) async {
    final data = await _client
        .from('attempts')
        .select('*, quiz:quizzes(lesson:lessons(title))')
        .eq('user_id', _client.auth.currentUser!.id)
        .not('submitted_at', 'is', null)
        .order('submitted_at', ascending: false)
        .limit(limit);
    return [for (final r in _rows(data)) AttemptResult.fromJson(r)];
  }

  Future<List<LeaderboardEntry>> leaderboard(String quizId, {int limit = 100}) async {
    final data = await _client.rpc('quiz_leaderboard', params: {'p_quiz_id': quizId, 'p_limit': limit});
    return [for (final r in _rows(data)) LeaderboardEntry.fromJson(r)];
  }
}

/// Everything the admin panel changes. Row-level security rejects these for non-admins.
class AdminRepository {
  AdminRepository(this._client);

  final SupabaseClient _client;

  Future<Course> saveCourse({
    String? id,
    required String title,
    String description = '',
    bool isFree = true,
    bool published = false,
    int? position,
  }) async {
    final values = {
      'title': title.trim(),
      'description': description.trim(),
      'is_free': isFree,
      'published': published,
      'position': ?position,
    };
    final row = id == null
        ? await _client.from('courses').insert(values).select().single()
        : await _client.from('courses').update(values).eq('id', id).select().single();
    return Course.fromJson(row);
  }

  Future<void> deleteCourse(String id) => _client.from('courses').delete().eq('id', id);

  Future<Section> addSection({required String courseId, String? parentId, required String title, int position = 0}) async {
    final row = await _client
        .from('sections')
        .insert({'course_id': courseId, 'parent_id': parentId, 'title': title.trim(), 'position': position})
        .select()
        .single();
    return Section.fromJson(row);
  }

  Future<void> renameSection(String id, String title) =>
      _client.from('sections').update({'title': title.trim()}).eq('id', id);

  /// Moves a section (and everything under it) to another parent, possibly in another course.
  Future<void> moveSection(String id, {required String courseId, String? parentId}) =>
      _client.from('sections').update({'course_id': courseId, 'parent_id': parentId}).eq('id', id);

  Future<void> deleteSection(String id) => _client.from('sections').delete().eq('id', id);

  Future<Lesson> saveLesson({
    String? id,
    required String courseId,
    String? sectionId,
    required LessonKind kind,
    required String title,
    int? position,
    bool published = true,
    bool isPreview = false,
    String? youtubeVideoId,
    String? filePath,
    String? externalUrl,
    String? body,
  }) async {
    final values = {
      'course_id': courseId,
      'section_id': sectionId,
      'kind': kind.name,
      'title': title.trim(),
      'published': published,
      'is_preview': isPreview,
      'youtube_video_id': youtubeVideoId,
      'file_path': filePath,
      'external_url': externalUrl,
      'body': body,
      'position': ?position,
    };
    final row = id == null
        ? await _client.from('lessons').insert(values).select().single()
        : await _client.from('lessons').update(values).eq('id', id).select().single();
    return Lesson.fromJson(row);
  }

  Future<void> moveLesson(String id, {required String courseId, String? sectionId}) =>
      _client.from('lessons').update({'course_id': courseId, 'section_id': sectionId}).eq('id', id);

  Future<void> setLessonPublished(String id, bool published) =>
      _client.from('lessons').update({'published': published}).eq('id', id);

  Future<void> deleteLesson(String id) => _client.from('lessons').delete().eq('id', id);

  /// Writes positions 1..n in the order given. [table] is 'courses', 'sections' or 'lessons'.
  Future<void> reorder(String table, List<String> idsInOrder) async {
    await Future.wait([
      for (var i = 0; i < idsInOrder.length; i++)
        _client.from(table).update({'position': i + 1}).eq('id', idsInOrder[i]),
    ]);
  }

  /// Saves quiz settings and the full question list in one transaction.
  Future<QuizBundle> saveQuiz({
    required String lessonId,
    required Map<String, dynamic> settings,
    required List<DraftQuestion> questions,
  }) async {
    final data = await _client.rpc(
      'admin_save_quiz',
      params: {
        'p_lesson_id': lessonId,
        'p_settings': settings,
        'p_questions': [for (final q in questions) q.toJson()],
      },
    );
    return QuizBundle.fromJson(data as Json);
  }

  Future<Announcement> addAnnouncement({required String title, required String body, String? courseId}) async {
    final row = await _client
        .from('announcements')
        .insert({
          'title': title.trim(),
          'body': body.trim(),
          'course_id': courseId,
          'created_by': _client.auth.currentUser?.id,
        })
        .select()
        .single();
    return Announcement.fromJson(row);
  }

  Future<void> deleteAnnouncement(String id) => _client.from('announcements').delete().eq('id', id);

  /// Asks the server to push an announcement to phones. Returns null when it was sent,
  /// otherwise the reason it was not (for example, push is not set up yet).
  Future<String?> sendAnnouncementPush(String announcementId) async {
    try {
      final response = await _client.functions.invoke('send-announcement', body: {'announcement_id': announcementId});
      final data = response.data;
      if (data is Map && data['sent'] == true) return null;
      return data is Map ? '${data['reason'] ?? data['error'] ?? 'unknown reason'}' : 'unexpected reply';
    } catch (e) {
      return e is FunctionException ? 'the push service is not available (${e.status})' : '$e';
    }
  }

  Future<List<Profile>> students({int limit = 500}) async {
    final data = await _client.from('profiles').select().order('created_at', ascending: false).limit(limit);
    return [for (final r in _rows(data)) Profile.fromJson(r)];
  }

  /// Submitted attempts for one quiz, best first, with the student's name.
  Future<List<Json>> attemptsForQuiz(String quizId, {int limit = 500}) async {
    final data = await _client
        .from('attempts')
        .select('*, profile:profiles(full_name)')
        .eq('quiz_id', quizId)
        .not('submitted_at', 'is', null)
        .order('score', ascending: false)
        .limit(limit);
    return _rows(data);
  }
}

/// Pulls the video id out of whatever the admin pastes: a watch link, a short link,
/// an embed link, an `<iframe>` snippet or the bare id. Returns null if none is found.
String? parseYoutubeId(String input) {
  final text = input.trim();
  if (RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(text)) return text;
  final match = RegExp(
    r'(?:youtu\.be/|youtube(?:-nocookie)?\.com/(?:embed/|shorts/|live/|watch\?(?:[^"\s]*&)?v=))([A-Za-z0-9_-]{11})',
  ).firstMatch(text);
  return match?.group(1);
}
