import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';

import '../providers.dart';
import '../push.dart';
import '../widgets.dart';
import 'lesson_screens.dart';
import 'quiz_intro_screen.dart';

IconData iconForLesson(LessonKind kind) => switch (kind) {
  LessonKind.quiz => Icons.quiz_rounded,
  LessonKind.pdf => Icons.picture_as_pdf_rounded,
  LessonKind.youtube => Icons.play_arrow_rounded,
  LessonKind.audio => Icons.headphones_rounded,
  LessonKind.note => Icons.article_rounded,
};

Color colorForLesson(LessonKind kind) => switch (kind) {
  LessonKind.quiz => MpPalette.quiz,
  LessonKind.pdf => MpPalette.pdf,
  LessonKind.youtube => MpPalette.video,
  LessonKind.audio => MpPalette.audio,
  LessonKind.note => MpPalette.note,
};

String labelForLesson(LessonKind kind) => switch (kind) {
  LessonKind.quiz => 'Quiz',
  LessonKind.pdf => 'PDF',
  LessonKind.youtube => 'Video',
  LessonKind.audio => 'Audio',
  LessonKind.note => 'Note',
};

/// One level of a course: the folders and lessons inside [section] (or the top of the course).
class CourseScreen extends ConsumerStatefulWidget {
  const CourseScreen({super.key, required this.course, this.section});

  final Course course;
  final Section? section;

  @override
  ConsumerState<CourseScreen> createState() => _CourseScreenState();
}

class _CourseScreenState extends ConsumerState<CourseScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.section == null) {
      // Opening a course follows it: it counts as started and its announcements arrive.
      unawaited(ref.read(contentRepositoryProvider).enroll(widget.course.id).catchError((_) {}));
      unawaited(PushService.followCourse(widget.course.id));
    }
  }

  Future<void> _open(Lesson lesson) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => lesson.kind == LessonKind.quiz
            ? QuizIntroScreen(quizId: lesson.id, title: lesson.title, courseId: lesson.courseId)
            : LessonScreen(lesson: lesson),
      ),
    );
    if (mounted) refreshProgress(ref, courseId: widget.course.id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final course = widget.course;
    final section = widget.section;
    final accent = MpPalette.accentFor(course.title);
    final completed = ref.watch(completedLessonsProvider(course.id)).value ?? const <String>{};

    return Scaffold(
      appBar: AppBar(title: Text(section == null ? '' : course.title, style: theme.textTheme.titleSmall)),
      body: Centered(
        child: AsyncView<CourseOutline>(
          value: ref.watch(outlineProvider(course.id)),
          onRetry: () => ref.invalidate(outlineProvider(course.id)),
          builder: (outline) {
            final sections = outline.sectionsIn(section?.id);
            final lessons = outline.lessonsIn(section?.id);

            // Progress for what is under this screen: the whole course, or this folder.
            final scope = section == null
                ? outline.lessons
                : outline.lessons.where((l) => outline.subtreeOf(section.id).contains(l.sectionId)).toList();
            final done = scope.where((l) => completed.contains(l.id)).length;
            final fraction = scope.isEmpty ? 0.0 : done / scope.length;

            int doneUnder(String sectionId) {
              final ids = outline.subtreeOf(sectionId);
              return outline.lessons.where((l) => ids.contains(l.sectionId) && completed.contains(l.id)).length;
            }

            return RefreshIndicator(
              onRefresh: () => ref.refresh(outlineProvider(course.id).future),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(section?.title ?? course.title, style: theme.textTheme.headlineMedium),
                            const SizedBox(height: 4),
                            Text(
                              scope.isEmpty
                                  ? 'Nothing here yet'
                                  : '$done of ${scope.length} lesson${scope.length == 1 ? '' : 's'} done',
                              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      if (scope.isNotEmpty)
                        ProgressRing(
                          value: fraction,
                          size: 60,
                          color: accent,
                          child: Text(
                            '${(fraction * 100).round()}%',
                            style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                    ],
                  ),
                  if (section == null && course.description.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(course.description, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                  const SizedBox(height: 20),
                  if (sections.isEmpty && lessons.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 48),
                      child: MessageView(icon: Icons.folder_open_outlined, message: 'Nothing here yet.'),
                    ),
                  for (final s in sections)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Builder(
                        builder: (context) {
                          final total = outline.lessonCountUnder(s.id);
                          final finished = doneUnder(s.id);
                          return SoftCard(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => CourseScreen(course: course, section: s)),
                            ),
                            child: Row(
                              children: [
                                IconTile(color: accent, icon: Icons.folder_rounded),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(s.title, style: theme.textTheme.titleMedium),
                                      Text(
                                        total == 0
                                            ? 'Empty'
                                            : finished == 0
                                            ? '$total lesson${total == 1 ? '' : 's'}'
                                            : '$finished of $total done',
                                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                      ),
                                    ],
                                  ),
                                ),
                                if (total > 0 && finished == total)
                                  const Icon(Icons.check_circle_rounded, color: MpPalette.success)
                                else
                                  Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  if (sections.isNotEmpty && lessons.isNotEmpty) const SizedBox(height: 8),
                  for (final l in lessons)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SoftCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        onTap: () => _open(l),
                        child: Row(
                          children: [
                            IconTile(color: colorForLesson(l.kind), icon: iconForLesson(l.kind)),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(l.title, style: theme.textTheme.titleMedium),
                                  Text(
                                    labelForLesson(l.kind),
                                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                            if (completed.contains(l.id))
                              const Icon(Icons.check_circle_rounded, color: MpPalette.success)
                            else
                              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
