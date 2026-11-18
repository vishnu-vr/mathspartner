// Plain data classes shared by the student app and the admin panel.
// Field names follow the database (see supabase/migrations).

typedef Json = Map<String, dynamic>;

double? _toDouble(Object? v) => v == null ? null : (v as num).toDouble();
DateTime? _toDate(Object? v) => v == null ? null : DateTime.parse(v as String);

enum UserRole { student, admin }

enum LessonKind { quiz, pdf, youtube, audio, note }

enum AttemptMode { practice, ranked }

class Profile {
  const Profile({required this.id, required this.fullName, required this.role, this.targetExam});

  final String id;
  final String fullName;
  final UserRole role;
  final String? targetExam;

  bool get isAdmin => role == UserRole.admin;

  factory Profile.fromJson(Json j) => Profile(
    id: j['id'] as String,
    fullName: (j['full_name'] as String?) ?? '',
    role: UserRole.values.byName(j['role'] as String),
    targetExam: j['target_exam'] as String?,
  );
}

class Course {
  const Course({
    required this.id,
    required this.title,
    this.description = '',
    this.isFree = true,
    this.published = false,
    this.position = 0,
  });

  final String id;
  final String title;
  final String description;
  final bool isFree;
  final bool published;
  final int position;

  factory Course.fromJson(Json j) => Course(
    id: j['id'] as String,
    title: j['title'] as String,
    description: (j['description'] as String?) ?? '',
    isFree: j['is_free'] as bool? ?? true,
    published: j['published'] as bool? ?? false,
    position: j['position'] as int? ?? 0,
  );
}

class Section {
  const Section({
    required this.id,
    required this.courseId,
    required this.title,
    this.parentId,
    this.position = 0,
  });

  final String id;
  final String courseId;
  final String? parentId;
  final String title;
  final int position;

  factory Section.fromJson(Json j) => Section(
    id: j['id'] as String,
    courseId: j['course_id'] as String,
    parentId: j['parent_id'] as String?,
    title: j['title'] as String,
    position: j['position'] as int? ?? 0,
  );
}

class Lesson {
  const Lesson({
    required this.id,
    required this.courseId,
    required this.kind,
    required this.title,
    this.sectionId,
    this.position = 0,
    this.published = true,
    this.isPreview = false,
    this.youtubeVideoId,
    this.filePath,
    this.externalUrl,
    this.body,
  });

  final String id;
  final String courseId;
  final String? sectionId;
  final LessonKind kind;
  final String title;
  final int position;
  final bool published;
  final bool isPreview;
  final String? youtubeVideoId;
  final String? filePath;
  final String? externalUrl;
  final String? body;

  factory Lesson.fromJson(Json j) => Lesson(
    id: j['id'] as String,
    courseId: j['course_id'] as String,
    sectionId: j['section_id'] as String?,
    kind: LessonKind.values.byName(j['kind'] as String),
    title: j['title'] as String,
    position: j['position'] as int? ?? 0,
    published: j['published'] as bool? ?? true,
    isPreview: j['is_preview'] as bool? ?? false,
    youtubeVideoId: j['youtube_video_id'] as String?,
    filePath: j['file_path'] as String?,
    externalUrl: j['external_url'] as String?,
    body: j['body'] as String?,
  );
}

/// The sections and lessons of one course, with helpers to walk the tree.
class CourseOutline {
  CourseOutline({required this.sections, required this.lessons});

  final List<Section> sections;
  final List<Lesson> lessons;

  static int _byPosition(int pa, String ta, int pb, String tb) =>
      pa != pb ? pa.compareTo(pb) : ta.toLowerCase().compareTo(tb.toLowerCase());

  /// Sections directly inside [parentId] (null = top of the course).
  List<Section> sectionsIn(String? parentId) =>
      sections.where((s) => s.parentId == parentId).toList()
        ..sort((a, b) => _byPosition(a.position, a.title, b.position, b.title));

  /// Lessons directly inside [sectionId] (null = top of the course).
  List<Lesson> lessonsIn(String? sectionId) =>
      lessons.where((l) => l.sectionId == sectionId).toList()
        ..sort((a, b) => _byPosition(a.position, a.title, b.position, b.title));

  /// Ids of [sectionId] and every section below it.
  Set<String> subtreeOf(String sectionId) {
    final ids = <String>{sectionId};
    var grew = true;
    while (grew) {
      grew = false;
      for (final s in sections) {
        if (s.parentId != null && ids.contains(s.parentId) && ids.add(s.id)) grew = true;
      }
    }
    return ids;
  }

  /// Number of lessons anywhere under [sectionId].
  int lessonCountUnder(String sectionId) {
    final ids = subtreeOf(sectionId);
    return lessons.where((l) => l.sectionId != null && ids.contains(l.sectionId)).length;
  }
}

class CourseProgress {
  const CourseProgress({required this.courseId, required this.totalLessons, required this.completedLessons});

  final String courseId;
  final int totalLessons;
  final int completedLessons;

  double get fraction => totalLessons == 0 ? 0 : completedLessons / totalLessons;

  factory CourseProgress.fromJson(Json j) => CourseProgress(
    courseId: j['course_id'] as String,
    totalLessons: j['total_lessons'] as int? ?? 0,
    completedLessons: j['completed_lessons'] as int? ?? 0,
  );
}

class QuizOption {
  const QuizOption({required this.id, required this.body});

  final String id;
  final String body;

  factory QuizOption.fromJson(Json j) => QuizOption(id: j['id'] as String, body: (j['body'] as String?) ?? '');
  Json toJson() => {'id': id, 'body': body};
}

class QuizQuestion {
  const QuizQuestion({
    required this.id,
    required this.body,
    required this.options,
    this.sectionLabel = '',
    this.imagePath,
    this.correctOptionId,
    this.explanation,
  });

  final String id;
  final String sectionLabel;
  final String body;
  final String? imagePath;
  final List<QuizOption> options;

  /// Null when the server keeps the answer back (ranked tests).
  final String? correctOptionId;
  final String? explanation;

  factory QuizQuestion.fromJson(Json j) => QuizQuestion(
    id: j['id'] as String,
    sectionLabel: (j['section_label'] as String?) ?? '',
    body: j['body'] as String,
    imagePath: j['image_path'] as String?,
    correctOptionId: j['correct_option_id'] as String?,
    explanation: j['explanation'] as String?,
    options: [for (final o in (j['options'] as List? ?? const [])) QuizOption.fromJson(o as Json)],
  );

  Json toJson() => {
    'id': id,
    'section_label': sectionLabel,
    'body': body,
    'image_path': imagePath,
    'correct_option_id': correctOptionId,
    'explanation': explanation,
    'options': [for (final o in options) o.toJson()],
  };
}

/// Everything needed to play a quiz. Comes from the `quiz_bundle` database function and is
/// also what the app stores for offline use.
class QuizBundle {
  const QuizBundle({
    required this.quizId,
    required this.title,
    required this.questions,
    this.durationSeconds,
    this.negativeMark = 0.33,
    this.ranked = false,
    this.allowOffline = true,
    this.showAnswers = true,
    this.description = '',
    this.solutionPdfPath,
    this.updatedAt,
  });

  final String quizId;
  final String title;
  final int? durationSeconds;
  final double negativeMark;
  final bool ranked;
  final bool allowOffline;
  final bool showAnswers;
  final String description;
  final String? solutionPdfPath;
  final DateTime? updatedAt;
  final List<QuizQuestion> questions;

  /// True when every question carries its answer, so the quiz can be graded on the device.
  bool get hasAnswers => questions.isNotEmpty && questions.every((q) => q.correctOptionId != null);

  factory QuizBundle.fromJson(Json j) => QuizBundle(
    quizId: j['quiz_id'] as String,
    title: (j['title'] as String?) ?? '',
    durationSeconds: j['duration_seconds'] as int?,
    negativeMark: _toDouble(j['negative_mark']) ?? 0.33,
    ranked: j['ranked'] as bool? ?? false,
    allowOffline: j['allow_offline'] as bool? ?? true,
    showAnswers: j['show_answers'] as bool? ?? true,
    description: (j['description'] as String?) ?? '',
    solutionPdfPath: j['solution_pdf_path'] as String?,
    updatedAt: _toDate(j['updated_at']),
    questions: [for (final q in (j['questions'] as List? ?? const [])) QuizQuestion.fromJson(q as Json)],
  );

  Json toJson() => {
    'quiz_id': quizId,
    'title': title,
    'duration_seconds': durationSeconds,
    'negative_mark': negativeMark,
    'ranked': ranked,
    'allow_offline': allowOffline,
    'show_answers': showAnswers,
    'description': description,
    'solution_pdf_path': solutionPdfPath,
    'updated_at': updatedAt?.toUtc().toIso8601String(),
    'questions': [for (final q in questions) q.toJson()],
  };
}

class SectionScore {
  const SectionScore({
    required this.sectionLabel,
    required this.correctCount,
    required this.wrongCount,
    required this.skippedCount,
    required this.score,
  });

  final String sectionLabel;
  final int correctCount;
  final int wrongCount;
  final int skippedCount;
  final double score;

  factory SectionScore.fromJson(Json j) => SectionScore(
    sectionLabel: (j['section_label'] as String?) ?? '',
    correctCount: j['correct_count'] as int? ?? 0,
    wrongCount: j['wrong_count'] as int? ?? 0,
    skippedCount: j['skipped_count'] as int? ?? 0,
    score: _toDouble(j['score']) ?? 0,
  );
}

class AnswerReview {
  const AnswerReview({
    required this.questionId,
    this.selectedOptionId,
    this.isCorrect,
    this.correctOptionId,
    this.explanation = '',
  });

  final String questionId;
  final String? selectedOptionId;

  /// Null when the question was not answered.
  final bool? isCorrect;
  final String? correctOptionId;
  final String explanation;

  factory AnswerReview.fromJson(Json j) => AnswerReview(
    questionId: j['question_id'] as String,
    selectedOptionId: j['selected_option_id'] as String?,
    isCorrect: j['is_correct'] as bool?,
    correctOptionId: j['correct_option_id'] as String?,
    explanation: (j['explanation'] as String?) ?? '',
  );
}

/// A graded attempt: from the `attempt_result` / `submit_attempt` functions, a row of the
/// `attempts` table (summary only), or graded on the device while offline.
class AttemptResult {
  const AttemptResult({
    required this.clientAttemptId,
    required this.quizId,
    required this.mode,
    required this.startedAt,
    this.attemptId,
    this.quizTitle,
    this.submittedAt,
    this.durationSeconds,
    this.score,
    this.correctCount = 0,
    this.wrongCount = 0,
    this.skippedCount = 0,
    this.totalCount = 0,
    this.countsForRank = false,
    this.sections = const [],
    this.answers,
    this.gradedOnDevice = false,
  });

  /// Null until the server has stored the attempt.
  final String? attemptId;
  final String clientAttemptId;
  final String quizId;
  final String? quizTitle;
  final AttemptMode mode;
  final DateTime startedAt;
  final DateTime? submittedAt;
  final int? durationSeconds;
  final double? score;
  final int correctCount;
  final int wrongCount;
  final int skippedCount;
  final int totalCount;
  final bool countsForRank;
  final List<SectionScore> sections;

  /// Null when the quiz does not show answers after submitting.
  final List<AnswerReview>? answers;
  final bool gradedOnDevice;

  factory AttemptResult.fromJson(Json j) => AttemptResult(
    attemptId: (j['attempt_id'] ?? j['id']) as String?,
    clientAttemptId: j['client_attempt_id'] as String,
    quizId: j['quiz_id'] as String,
    quizTitle: ((j['quiz'] as Json?)?['lesson'] as Json?)?['title'] as String?,
    mode: AttemptMode.values.byName(j['mode'] as String),
    startedAt: DateTime.parse(j['started_at'] as String),
    submittedAt: _toDate(j['submitted_at']),
    durationSeconds: j['duration_seconds'] as int?,
    score: _toDouble(j['score']),
    correctCount: j['correct_count'] as int? ?? 0,
    wrongCount: j['wrong_count'] as int? ?? 0,
    skippedCount: j['skipped_count'] as int? ?? 0,
    totalCount: j['total_count'] as int? ?? 0,
    countsForRank: j['counts_for_rank'] as bool? ?? false,
    sections: [for (final s in (j['sections'] as List? ?? const [])) SectionScore.fromJson(s as Json)],
    answers: j['answers'] == null
        ? null
        : [for (final a in j['answers'] as List) AnswerReview.fromJson(a as Json)],
  );
}

/// What `start_attempt` returns for a ranked test.
class StartedAttempt {
  const StartedAttempt({
    required this.attemptId,
    required this.clientAttemptId,
    required this.startedAt,
    required this.serverNow,
    this.durationSeconds,
  });

  final String attemptId;
  final String clientAttemptId;
  final DateTime startedAt;
  final DateTime serverNow;
  final int? durationSeconds;

  /// Seconds left on the server's clock; null when the test has no time limit.
  int? get secondsLeft {
    final limit = durationSeconds;
    if (limit == null) return null;
    final left = limit - serverNow.difference(startedAt).inSeconds;
    return left < 0 ? 0 : left;
  }

  factory StartedAttempt.fromJson(Json j) => StartedAttempt(
    attemptId: j['attempt_id'] as String,
    clientAttemptId: j['client_attempt_id'] as String,
    startedAt: DateTime.parse(j['started_at'] as String),
    serverNow: DateTime.parse(j['server_now'] as String),
    durationSeconds: j['duration_seconds'] as int?,
  );
}

class LeaderboardEntry {
  const LeaderboardEntry({
    required this.rank,
    required this.fullName,
    required this.score,
    required this.isMe,
    this.durationSeconds,
  });

  final int rank;
  final String fullName;
  final double score;
  final int? durationSeconds;
  final bool isMe;

  factory LeaderboardEntry.fromJson(Json j) => LeaderboardEntry(
    rank: j['rank'] as int,
    fullName: (j['full_name'] as String?) ?? '',
    score: _toDouble(j['score']) ?? 0,
    durationSeconds: j['duration_seconds'] as int?,
    isMe: j['is_me'] as bool? ?? false,
  );
}

class Announcement {
  const Announcement({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    this.courseId,
    this.sentAt,
  });

  final String id;
  final String title;
  final String body;
  final String? courseId;
  final DateTime createdAt;
  final DateTime? sentAt;

  factory Announcement.fromJson(Json j) => Announcement(
    id: j['id'] as String,
    title: j['title'] as String,
    body: (j['body'] as String?) ?? '',
    courseId: j['course_id'] as String?,
    createdAt: DateTime.parse(j['created_at'] as String),
    sentAt: _toDate(j['sent_at']),
  );
}
