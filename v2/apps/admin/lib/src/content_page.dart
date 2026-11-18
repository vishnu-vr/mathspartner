import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';

import 'common.dart';
import 'quiz_editor_page.dart';

/// Courses on the left; the selected course's folders and lessons on the right.
class ContentPage extends ConsumerStatefulWidget {
  const ContentPage({super.key});

  @override
  ConsumerState<ContentPage> createState() => _ContentPageState();
}

class _ContentPageState extends ConsumerState<ContentPage> {
  String? _courseId;

  Future<void> _editCourse([Course? course]) async {
    final saved = await showDialog<Course>(context: context, builder: (_) => _CourseDialog(course: course));
    if (saved == null) return;
    ref.invalidate(coursesProvider);
    setState(() => _courseId = saved.id);
  }

  Future<void> _deleteCourse(Course course) async {
    final outline = await ref.read(outlineProvider(course.id).future);
    if (!mounted) return;
    final sure = await confirm(
      context,
      title: 'Delete "${course.title}"?',
      message:
          'This deletes its ${outline.sections.length} folders and ${outline.lessons.length} lessons, with their '
          'questions, files and students\' results for them. This cannot be undone.',
    );
    if (!sure || !mounted) return;
    await guard(context, () async {
      await ref.read(fileStoreProvider).removeLessonFiles(outline.lessons.map((l) => l.id));
      await ref.read(adminRepositoryProvider).deleteCourse(course.id);
    });
    ref.invalidate(coursesProvider);
    if (mounted) setState(() => _courseId = null);
  }

  Future<void> _moveCourse(List<Course> courses, int index, int delta) async {
    final ids = [for (final c in courses) c.id];
    final id = ids.removeAt(index);
    ids.insert(index + delta, id);
    await guard(context, () => ref.read(adminRepositoryProvider).reorder('courses', ids));
    ref.invalidate(coursesProvider);
  }

  @override
  Widget build(BuildContext context) {
    return AsyncView<List<Course>>(
      value: ref.watch(coursesProvider),
      onRetry: () => ref.invalidate(coursesProvider),
      builder: (courses) {
        final selected = courses.where((c) => c.id == _courseId).firstOrNull ?? courses.firstOrNull;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 300,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: FilledButton.icon(
                      onPressed: _editCourse,
                      icon: const Icon(Icons.add),
                      label: const Text('New course'),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final (i, c) in courses.indexed)
                          ListTile(
                            selected: c.id == selected?.id,
                            title: Text(c.title),
                            subtitle: Text(c.published ? 'Published' : 'Hidden from students'),
                            onTap: () => setState(() => _courseId = c.id),
                            trailing: PopupMenuButton<String>(
                              onSelected: (action) => switch (action) {
                                'edit' => _editCourse(c),
                                'up' => _moveCourse(courses, i, -1),
                                'down' => _moveCourse(courses, i, 1),
                                _ => _deleteCourse(c),
                              },
                              itemBuilder: (_) => [
                                const PopupMenuItem(value: 'edit', child: Text('Edit')),
                                if (i > 0) const PopupMenuItem(value: 'up', child: Text('Move up')),
                                if (i < courses.length - 1) const PopupMenuItem(value: 'down', child: Text('Move down')),
                                const PopupMenuItem(value: 'delete', child: Text('Delete')),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: selected == null
                  ? const Center(child: Text('Create a course to begin.'))
                  : _OutlineView(key: ValueKey(selected.id), course: selected, courses: courses),
            ),
          ],
        );
      },
    );
  }
}

class _CourseDialog extends ConsumerStatefulWidget {
  const _CourseDialog({this.course});

  final Course? course;

  @override
  ConsumerState<_CourseDialog> createState() => _CourseDialogState();
}

class _CourseDialogState extends ConsumerState<_CourseDialog> {
  late final _title = TextEditingController(text: widget.course?.title ?? '');
  late final _description = TextEditingController(text: widget.course?.description ?? '');
  late bool _published = widget.course?.published ?? false;
  late bool _free = widget.course?.isFree ?? true;

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) return showMessage(context, 'Give the course a title.');
    Course? saved;
    final ok = await guard(context, () async {
      saved = await ref.read(adminRepositoryProvider).saveCourse(
        id: widget.course?.id,
        title: _title.text,
        description: _description.text,
        isFree: _free,
        published: _published,
      );
    });
    if (ok && mounted) Navigator.pop(context, saved);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.course == null ? 'New course' : 'Edit course'),
    content: SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(controller: _title, autofocus: true, decoration: const InputDecoration(labelText: 'Title')),
          TextField(
            controller: _description,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Description (optional)'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Published'),
            subtitle: const Text('Students can see this course'),
            value: _published,
            onChanged: (v) => setState(() => _published = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Free'),
            subtitle: const Text('Turn off only once paid access is set up; students lose access until then'),
            value: _free,
            onChanged: (v) => setState(() => _free = v),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}

class _OutlineView extends ConsumerStatefulWidget {
  const _OutlineView({super.key, required this.course, required this.courses});

  final Course course;
  final List<Course> courses;

  @override
  ConsumerState<_OutlineView> createState() => _OutlineViewState();
}

class _OutlineViewState extends ConsumerState<_OutlineView> {
  final _collapsed = <String>{};

  Course get course => widget.course;
  AdminRepository get _admin => ref.read(adminRepositoryProvider);

  void _refresh() => ref.invalidate(outlineProvider(course.id));

  Future<void> _addSection(CourseOutline outline, String? parentId) async {
    final title = await askText(context, title: 'New folder');
    if (title == null || !mounted) return;
    await guard(context, () => _admin.addSection(
      courseId: course.id,
      parentId: parentId,
      title: title,
      position: outline.sectionsIn(parentId).length + 1,
    ));
    _refresh();
  }

  Future<void> _renameSection(Section s) async {
    final title = await askText(context, title: 'Rename folder', initial: s.title);
    if (title == null || !mounted) return;
    await guard(context, () => _admin.renameSection(s.id, title));
    _refresh();
  }

  Future<void> _deleteSection(CourseOutline outline, Section s) async {
    final ids = outline.subtreeOf(s.id);
    final lessons = outline.lessons.where((l) => ids.contains(l.sectionId)).toList();
    final sure = await confirm(
      context,
      title: 'Delete "${s.title}"?',
      message:
          'This deletes ${ids.length - 1} folders and ${lessons.length} lessons inside it, with their questions, '
          'files and students\' results for them. This cannot be undone.',
    );
    if (!sure || !mounted) return;
    await guard(context, () async {
      await ref.read(fileStoreProvider).removeLessonFiles(lessons.map((l) => l.id));
      await _admin.deleteSection(s.id);
    });
    _refresh();
  }

  Future<void> _deleteLesson(Lesson l) async {
    final sure = await confirm(
      context,
      title: 'Delete "${l.title}"?',
      message: 'Its questions, files and students\' results for it are deleted too. This cannot be undone.',
    );
    if (!sure || !mounted) return;
    await guard(context, () async {
      await ref.read(fileStoreProvider).removeLessonFiles([l.id]);
      await _admin.deleteLesson(l.id);
    });
    _refresh();
  }

  Future<void> _reorder(String table, List<String> ids, int index, int delta) async {
    final id = ids.removeAt(index);
    ids.insert(index + delta, id);
    await guard(context, () => _admin.reorder(table, ids));
    _refresh();
  }

  Future<void> _move({Section? section, Lesson? lesson}) async {
    final target = await showDialog<_MoveTarget>(
      context: context,
      builder: (_) => _MoveDialog(courses: widget.courses, startCourseId: course.id, movingSection: section),
    );
    if (target == null || !mounted) return;
    await guard(context, () => section != null
        ? _admin.moveSection(section.id, courseId: target.courseId, parentId: target.sectionId)
        : _admin.moveLesson(lesson!.id, courseId: target.courseId, sectionId: target.sectionId));
    _refresh();
    ref.invalidate(outlineProvider(target.courseId));
  }

  Future<void> _addLesson(CourseOutline outline, String? sectionId, LessonKind kind) async {
    final position = outline.lessonsIn(sectionId).length + 1;
    if (kind == LessonKind.quiz) {
      final title = await askText(context, title: 'New quiz', label: 'Quiz name');
      if (title == null || !mounted) return;
      Lesson? lesson;
      // Hidden until its questions are saved, so students never see an empty quiz.
      final ok = await guard(context, () async {
        lesson = await _admin.saveLesson(
          courseId: course.id, sectionId: sectionId, kind: kind, title: title, position: position, published: false,
        );
      });
      _refresh();
      if (ok && mounted) await _openQuiz(lesson!);
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _LessonDialog(courseId: course.id, sectionId: sectionId, kind: kind, position: position),
    );
    if (saved == true) _refresh();
  }

  Future<void> _editLesson(Lesson l) async {
    if (l.kind == LessonKind.quiz) return _openQuiz(l);
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _LessonDialog(courseId: l.courseId, sectionId: l.sectionId, kind: l.kind, lesson: l),
    );
    if (saved == true) _refresh();
  }

  Future<void> _openQuiz(Lesson l) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => QuizEditorPage(lesson: l)));
    _refresh();
  }

  static const _kindLabels = {
    LessonKind.quiz: 'Quiz',
    LessonKind.youtube: 'YouTube video',
    LessonKind.pdf: 'PDF',
    LessonKind.note: 'Note',
    LessonKind.audio: 'Audio',
  };

  static IconData _iconFor(LessonKind kind) => switch (kind) {
    LessonKind.quiz => Icons.quiz_outlined,
    LessonKind.pdf => Icons.picture_as_pdf_outlined,
    LessonKind.youtube => Icons.play_circle_outline,
    LessonKind.audio => Icons.headphones_outlined,
    LessonKind.note => Icons.article_outlined,
  };

  Widget _addMenu(CourseOutline outline, String? sectionId, {required Widget child}) => PopupMenuButton<Object>(
    tooltip: 'Add',
    onSelected: (v) => v is LessonKind ? _addLesson(outline, sectionId, v) : _addSection(outline, sectionId),
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'folder', child: Text('Folder')),
      const PopupMenuDivider(),
      for (final e in _kindLabels.entries) PopupMenuItem(value: e.key, child: Text(e.value)),
    ],
    child: child,
  );

  List<Widget> _rows(CourseOutline outline, String? parentId, int depth) {
    final sections = outline.sectionsIn(parentId);
    final lessons = outline.lessonsIn(parentId);
    final indent = EdgeInsets.only(left: 16.0 + depth * 28, right: 8);
    return [
      for (final (i, s) in sections.indexed) ...[
        ListTile(
          contentPadding: indent,
          leading: Icon(_collapsed.contains(s.id) ? Icons.folder_outlined : Icons.folder_open_outlined),
          title: Text(s.title),
          subtitle: Text(outline.lessonCountUnder(s.id) == 1 ? '1 lesson' : '${outline.lessonCountUnder(s.id)} lessons'),
          onTap: () => setState(() => _collapsed.contains(s.id) ? _collapsed.remove(s.id) : _collapsed.add(s.id)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _addMenu(outline, s.id, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.add))),
              PopupMenuButton<String>(
                onSelected: (action) => switch (action) {
                  'rename' => _renameSection(s),
                  'move' => _move(section: s),
                  'up' => _reorder('sections', [for (final x in sections) x.id], i, -1),
                  'down' => _reorder('sections', [for (final x in sections) x.id], i, 1),
                  _ => _deleteSection(outline, s),
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'rename', child: Text('Rename')),
                  const PopupMenuItem(value: 'move', child: Text('Move to…')),
                  if (i > 0) const PopupMenuItem(value: 'up', child: Text('Move up')),
                  if (i < sections.length - 1) const PopupMenuItem(value: 'down', child: Text('Move down')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
        ),
        if (!_collapsed.contains(s.id)) ..._rows(outline, s.id, depth + 1),
      ],
      for (final (i, l) in lessons.indexed)
        ListTile(
          contentPadding: indent,
          leading: Icon(_iconFor(l.kind)),
          title: Text(l.title),
          subtitle: Text('${_kindLabels[l.kind]}${l.published ? '' : ' · hidden from students'}'),
          onTap: () => _editLesson(l),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Switch(
                value: l.published,
                onChanged: (v) async {
                  await guard(context, () => _admin.setLessonPublished(l.id, v));
                  _refresh();
                },
              ),
              PopupMenuButton<String>(
                onSelected: (action) => switch (action) {
                  'edit' => _editLesson(l),
                  'move' => _move(lesson: l),
                  'up' => _reorder('lessons', [for (final x in lessons) x.id], i, -1),
                  'down' => _reorder('lessons', [for (final x in lessons) x.id], i, 1),
                  _ => _deleteLesson(l),
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  const PopupMenuItem(value: 'move', child: Text('Move to…')),
                  if (i > 0) const PopupMenuItem(value: 'up', child: Text('Move up')),
                  if (i < lessons.length - 1) const PopupMenuItem(value: 'down', child: Text('Move down')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return AsyncView<CourseOutline>(
      value: ref.watch(outlineProvider(course.id)),
      onRetry: _refresh,
      builder: (outline) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(child: Text(course.title, style: Theme.of(context).textTheme.titleLarge)),
                _addMenu(
                  outline,
                  null,
                  child: const Chip(avatar: Icon(Icons.add, size: 18), label: Text('Add to this course')),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: outline.sections.isEmpty && outline.lessons.isEmpty
                ? const Center(child: Text('This course is empty. Use "Add to this course".'))
                : ListView(children: _rows(outline, null, 0)),
          ),
        ],
      ),
    );
  }
}

class _MoveTarget {
  _MoveTarget(this.courseId, this.sectionId);

  final String courseId;
  final String? sectionId;
}

/// Picks where to move a folder or lesson: a course, then a folder in it (or its top level).
class _MoveDialog extends ConsumerStatefulWidget {
  const _MoveDialog({required this.courses, required this.startCourseId, this.movingSection});

  final List<Course> courses;
  final String startCourseId;
  final Section? movingSection;

  @override
  ConsumerState<_MoveDialog> createState() => _MoveDialogState();
}

class _MoveDialogState extends ConsumerState<_MoveDialog> {
  late String _courseId = widget.startCourseId;

  List<Widget> _targets(CourseOutline outline, String? parentId, int depth, Set<String> excluded) => [
    for (final s in outline.sectionsIn(parentId))
      if (!excluded.contains(s.id)) ...[
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.only(left: 16.0 + depth * 24),
          leading: const Icon(Icons.folder_outlined),
          title: Text(s.title),
          onTap: () => Navigator.pop(context, _MoveTarget(_courseId, s.id)),
        ),
        ..._targets(outline, s.id, depth + 1, excluded),
      ],
  ];

  @override
  Widget build(BuildContext context) {
    final outline = ref.watch(outlineProvider(_courseId));
    final moving = widget.movingSection;
    return AlertDialog(
      title: const Text('Move to'),
      content: SizedBox(
        width: 460,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _courseId,
              decoration: const InputDecoration(labelText: 'Course'),
              items: [for (final c in widget.courses) DropdownMenuItem(value: c.id, child: Text(c.title))],
              onChanged: (v) => setState(() => _courseId = v!),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: AsyncView<CourseOutline>(
                value: outline,
                onRetry: () => ref.invalidate(outlineProvider(_courseId)),
                builder: (o) => ListView(
                  children: [
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.home_outlined),
                      title: const Text('Top of this course'),
                      onTap: () => Navigator.pop(context, _MoveTarget(_courseId, null)),
                    ),
                    // A folder cannot be moved into itself or anything inside it.
                    ..._targets(
                      o,
                      null,
                      0,
                      moving != null && moving.courseId == _courseId ? o.subtreeOf(moving.id) : const {},
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}

/// Creates or edits a YouTube, PDF, audio or note lesson.
class _LessonDialog extends ConsumerStatefulWidget {
  const _LessonDialog({required this.courseId, required this.kind, this.sectionId, this.lesson, this.position});

  final String courseId;
  final String? sectionId;
  final LessonKind kind;
  final Lesson? lesson;
  final int? position;

  @override
  ConsumerState<_LessonDialog> createState() => _LessonDialogState();
}

class _LessonDialogState extends ConsumerState<_LessonDialog> {
  late final _title = TextEditingController(text: widget.lesson?.title ?? '');
  late final _link = TextEditingController(
    text: widget.kind == LessonKind.youtube ? widget.lesson?.youtubeVideoId ?? '' : widget.lesson?.externalUrl ?? '',
  );
  late final _body = TextEditingController(text: widget.lesson?.body ?? '');
  PlatformFile? _picked;
  bool _saving = false;

  LessonKind get kind => widget.kind;

  Future<void> _pick() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: kind == LessonKind.pdf ? ['pdf'] : ['mp3', 'm4a', 'wav', 'ogg'],
    );
    if (files.isNotEmpty) setState(() => _picked = files.first);
  }

  static String _contentType(String name) => switch (name.split('.').last.toLowerCase()) {
    'pdf' => 'application/pdf',
    'm4a' => 'audio/mp4',
    'wav' => 'audio/wav',
    'ogg' => 'audio/ogg',
    _ => 'audio/mpeg',
  };

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) return showMessage(context, 'Give it a title.');
    final existing = widget.lesson;

    String? videoId, externalUrl;
    if (kind == LessonKind.youtube) {
      videoId = parseYoutubeId(_link.text);
      if (videoId == null) return showMessage(context, 'Paste a YouTube link, embed code or video id.');
    }
    if (kind == LessonKind.audio) {
      externalUrl = _link.text.trim().isEmpty ? null : _link.text.trim();
      if (_picked == null && externalUrl == null && existing?.filePath == null) {
        return showMessage(context, 'Choose an audio file or paste a link.');
      }
    }
    if (kind == LessonKind.pdf && _picked == null && existing?.filePath == null) {
      return showMessage(context, 'Choose a PDF file.');
    }

    setState(() => _saving = true);
    final ok = await guard(context, () async {
      final admin = ref.read(adminRepositoryProvider);
      Future<Lesson> save({String? id, String? filePath}) => admin.saveLesson(
        id: id,
        courseId: widget.courseId,
        sectionId: widget.sectionId,
        kind: kind,
        title: title,
        position: widget.position,
        published: existing?.published ?? true,
        isPreview: existing?.isPreview ?? false,
        youtubeVideoId: videoId,
        externalUrl: externalUrl,
        filePath: filePath,
        body: kind == LessonKind.note ? _body.text : null,
      );

      // The lesson has to exist first: its id is part of the file's path.
      var lesson = await save(id: existing?.id, filePath: existing?.filePath);
      final picked = _picked;
      if (picked != null) {
        final files = ref.read(fileStoreProvider);
        final path = FileStore.pathFor(lesson.id, picked.name);
        await files.upload(path, await picked.readAsBytes(), contentType: _contentType(picked.name));
        final old = lesson.filePath;
        lesson = await save(id: lesson.id, filePath: path);
        if (old != null && old != path) await files.remove([old]);
      }
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.lesson?.filePath?.split('/').last;
    return AlertDialog(
      title: Text(switch (kind) {
        LessonKind.youtube => 'YouTube video',
        LessonKind.pdf => 'PDF',
        LessonKind.audio => 'Audio',
        _ => 'Note',
      }),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(controller: _title, autofocus: true, decoration: const InputDecoration(labelText: 'Title')),
            if (kind == LessonKind.youtube)
              TextField(
                controller: _link,
                decoration: const InputDecoration(
                  labelText: 'YouTube link',
                  helperText: 'A watch link, a youtu.be link, the embed code or the video id',
                ),
              ),
            if (kind == LessonKind.note)
              TextField(controller: _body, maxLines: 12, decoration: const InputDecoration(labelText: 'Text')),
            if (kind == LessonKind.pdf || kind == LessonKind.audio) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  OutlinedButton.icon(onPressed: _pick, icon: const Icon(Icons.upload_file), label: const Text('Choose file')),
                  const SizedBox(width: 12),
                  Expanded(child: Text(_picked?.name ?? current ?? 'No file chosen', overflow: TextOverflow.ellipsis)),
                ],
              ),
            ],
            if (kind == LessonKind.audio)
              TextField(
                controller: _link,
                decoration: const InputDecoration(labelText: 'Or a link to the audio (optional)'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save')),
      ],
    );
  }
}
