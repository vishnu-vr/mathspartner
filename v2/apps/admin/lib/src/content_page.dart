import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';

import 'common.dart';
import 'quiz_editor_page.dart';

const _kindLabels = {
  LessonKind.quiz: 'Quiz',
  LessonKind.youtube: 'YouTube video',
  LessonKind.pdf: 'PDF',
  LessonKind.note: 'Note',
  LessonKind.audio: 'Audio',
};

IconData _iconFor(LessonKind kind) => switch (kind) {
  LessonKind.quiz => Icons.quiz_outlined,
  LessonKind.pdf => Icons.picture_as_pdf_outlined,
  LessonKind.youtube => Icons.play_circle_outline,
  LessonKind.audio => Icons.headphones_outlined,
  LessonKind.note => Icons.article_outlined,
};

enum _Kind { course, section, lesson }

/// What is selected in the tree.
class _Sel {
  const _Sel(this.kind, this.courseId, this.id);

  final _Kind kind;
  final String courseId;
  final String id;

  @override
  bool operator ==(Object other) => other is _Sel && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);
}

/// The Workspace: course tree in the middle, the selected item's editor on the right.
class ContentPage extends ConsumerStatefulWidget {
  const ContentPage({super.key});

  @override
  ConsumerState<ContentPage> createState() => _ContentPageState();
}

class _ContentPageState extends ConsumerState<ContentPage> {
  _Sel? _sel;
  final _expanded = <String>{};
  final _search = TextEditingController();
  final _dirty = ValueNotifier<bool>(false);

  AdminRepository get _admin => ref.read(adminRepositoryProvider);

  @override
  void dispose() {
    _search.dispose();
    _dirty.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // Selection
  // -------------------------------------------------------------------------

  Future<void> _select(_Sel? sel) async {
    if (sel == _sel) return;
    if (_dirty.value) {
      final leave = await confirm(
        context,
        title: 'Discard unsaved changes?',
        message: 'You have edits to this quiz that are not saved.',
        action: 'Discard',
      );
      if (!leave) return;
    }
    _dirty.value = false;
    setState(() => _sel = sel);
  }

  void _refresh(String courseId) => ref.invalidate(outlineProvider(courseId));

  /// "Course / Folder / Sub-folder" for a section or lesson.
  String _breadcrumb(Course course, CourseOutline outline, String? sectionId) {
    final parts = <String>[];
    var cursor = sectionId;
    var guard = 0;
    while (cursor != null && guard++ < 64) {
      final s = outline.sections.where((x) => x.id == cursor).firstOrNull;
      if (s == null) break;
      parts.insert(0, s.title);
      cursor = s.parentId;
    }
    return [course.title, ...parts].join(' / ');
  }

  // -------------------------------------------------------------------------
  // Actions (shared by the tree's menus and the right-hand pane)
  // -------------------------------------------------------------------------

  Future<void> _editCourse([Course? course]) async {
    final saved = await showDialog<Course>(
      context: context,
      builder: (_) => _CourseDialog(course: course),
    );
    if (saved == null) return;
    ref.invalidate(coursesProvider);
    if (course == null) await _select(_Sel(_Kind.course, saved.id, saved.id));
  }

  Future<void> _deleteCourse(Course course, CourseOutline outline) async {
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
      await _admin.deleteCourse(course.id);
    });
    ref.invalidate(coursesProvider);
    _dirty.value = false;
    if (mounted) setState(() => _sel = null);
  }

  Future<void> _reorder(String table, List<String> ids, int index, int delta, {String? courseId}) async {
    final to = index + delta;
    if (to < 0 || to >= ids.length) return;
    final copy = [...ids];
    final id = copy.removeAt(index);
    copy.insert(to, id);
    await guard(context, () => _admin.reorder(table, copy));
    if (courseId == null) {
      ref.invalidate(coursesProvider);
    } else {
      _refresh(courseId);
    }
  }

  Future<void> _addSection(String courseId, CourseOutline outline, String? parentId) async {
    final title = await askText(context, title: 'New folder');
    if (title == null || !mounted) return;
    Section? created;
    await guard(context, () async {
      created = await _admin.addSection(
        courseId: courseId,
        parentId: parentId,
        title: title,
        position: outline.sectionsIn(parentId).length + 1,
      );
    });
    _refresh(courseId);
    setState(() {
      _expanded.add(parentId ?? courseId);
    });
    if (created != null) await _select(_Sel(_Kind.section, courseId, created!.id));
  }

  Future<void> _renameSection(Section s) async {
    final title = await askText(context, title: 'Rename folder', initial: s.title);
    if (title == null || !mounted) return;
    await guard(context, () => _admin.renameSection(s.id, title));
    _refresh(s.courseId);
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
    _refresh(s.courseId);
    _dirty.value = false;
    if (mounted) setState(() => _sel = _Sel(_Kind.course, s.courseId, s.courseId));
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
    _refresh(l.courseId);
    _dirty.value = false;
    if (mounted) {
      setState(
        () => _sel = l.sectionId == null
            ? _Sel(_Kind.course, l.courseId, l.courseId)
            : _Sel(_Kind.section, l.courseId, l.sectionId!),
      );
    }
  }

  Future<void> _move(List<Course> courses, {Section? section, Lesson? lesson}) async {
    final target = await showDialog<_MoveTarget>(
      context: context,
      builder: (_) =>
          _MoveDialog(courses: courses, startCourseId: section?.courseId ?? lesson!.courseId, movingSection: section),
    );
    if (target == null || !mounted) return;
    await guard(
      context,
      () => section != null
          ? _admin.moveSection(section.id, courseId: target.courseId, parentId: target.sectionId)
          : _admin.moveLesson(lesson!.id, courseId: target.courseId, sectionId: target.sectionId),
    );
    _refresh(section?.courseId ?? lesson!.courseId);
    _refresh(target.courseId);
    setState(() => _expanded.add(target.sectionId ?? target.courseId));
  }

  Future<void> _setPublished(Lesson l, bool published) async {
    await guard(context, () => _admin.setLessonPublished(l.id, published));
    _refresh(l.courseId);
  }

  Future<void> _addLesson(String courseId, CourseOutline outline, String? sectionId, LessonKind kind) async {
    final position = outline.lessonsIn(sectionId).length + 1;
    Lesson? created;
    if (kind == LessonKind.quiz) {
      final title = await askText(context, title: 'New quiz', label: 'Quiz name');
      if (title == null || !mounted) return;
      // Hidden until its questions are saved, so students never see an empty quiz.
      await guard(context, () async {
        created = await _admin.saveLesson(
          courseId: courseId,
          sectionId: sectionId,
          kind: kind,
          title: title,
          position: position,
          published: false,
        );
      });
    } else {
      created = await showDialog<Lesson>(
        context: context,
        builder: (_) => _LessonDialog(courseId: courseId, sectionId: sectionId, kind: kind, position: position),
      );
    }
    _refresh(courseId);
    setState(() => _expanded.add(sectionId ?? courseId));
    if (created != null) await _select(_Sel(_Kind.lesson, courseId, created!.id));
  }

  Future<void> _editLesson(Lesson l) async {
    final saved = await showDialog<Lesson>(
      context: context,
      builder: (_) => _LessonDialog(courseId: l.courseId, sectionId: l.sectionId, kind: l.kind, lesson: l),
    );
    if (saved != null) _refresh(l.courseId);
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return AsyncView<List<Course>>(
      value: ref.watch(coursesProvider),
      onRetry: () => ref.invalidate(coursesProvider),
      builder: (courses) {
        final outlines = {for (final c in courses) c.id: ref.watch(outlineProvider(c.id))};
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 330, child: _treePane(context, courses, outlines)),
            const VerticalDivider(width: 1, color: MpPalette.line),
            Expanded(child: _detailPane(context, courses, outlines)),
          ],
        );
      },
    );
  }

  // ----- middle pane --------------------------------------------------------

  Widget _treePane(BuildContext context, List<Course> courses, Map<String, AsyncValue<CourseOutline>> outlines) {
    final query = _search.text.trim().toLowerCase();
    final total = outlines.values.fold<int>(0, (n, o) => n + (o.value?.lessons.length ?? 0));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 12, 10),
          child: Row(
            children: [
              const Expanded(
                child: Text('Content', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ),
              FilledButton.icon(
                style: compactFilled.copyWith(minimumSize: const WidgetStatePropertyAll(Size(0, 34))),
                onPressed: _editCourse,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New course'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 18),
              hintText: 'Search $total lessons',
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () => setState(_search.clear),
                    ),
            ),
          ),
        ),
        const Divider(height: 1, color: MpPalette.faint),
        Expanded(
          child: query.isNotEmpty
              ? _searchResults(courses, outlines, query)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
                  children: [for (final (i, c) in courses.indexed) ..._courseRows(courses, i, c, outlines[c.id]!)],
                ),
        ),
      ],
    );
  }

  Widget _searchResults(List<Course> courses, Map<String, AsyncValue<CourseOutline>> outlines, String query) {
    final hits = <Widget>[];
    for (final c in courses) {
      final o = outlines[c.id]?.value;
      if (o == null) continue;
      for (final s in o.sections.where((s) => s.title.toLowerCase().contains(query))) {
        hits.add(
          _TreeRow(
            depth: 0,
            icon: Icons.folder_outlined,
            title: s.title,
            subtitle: _breadcrumb(c, o, s.parentId),
            selected: _sel == _Sel(_Kind.section, c.id, s.id),
            onTap: () => _select(_Sel(_Kind.section, c.id, s.id)),
          ),
        );
      }
      for (final l in o.lessons.where((l) => l.title.toLowerCase().contains(query))) {
        hits.add(
          _TreeRow(
            depth: 0,
            icon: _iconFor(l.kind),
            title: l.title,
            subtitle: _breadcrumb(c, o, l.sectionId),
            muted: !l.published,
            selected: _sel == _Sel(_Kind.lesson, c.id, l.id),
            onTap: () => _select(_Sel(_Kind.lesson, c.id, l.id)),
          ),
        );
      }
    }
    if (hits.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text('Nothing matches.', style: TextStyle(color: MpPalette.muted)),
      );
    }
    return ListView(padding: const EdgeInsets.all(8), children: hits.take(200).toList());
  }

  List<Widget> _courseRows(List<Course> courses, int index, Course c, AsyncValue<CourseOutline> outline) {
    final o = outline.value;
    final open = _expanded.contains(c.id);
    return [
      _TreeRow(
        depth: 0,
        expanded: open,
        onToggle: () => setState(() => open ? _expanded.remove(c.id) : _expanded.add(c.id)),
        title: c.title,
        bold: true,
        muted: !c.published,
        trailingText: o == null ? null : '${o.lessons.length}',
        selected: _sel == _Sel(_Kind.course, c.id, c.id),
        onTap: () {
          setState(() => _expanded.add(c.id));
          _select(_Sel(_Kind.course, c.id, c.id));
        },
        menu: o == null
            ? null
            : [
                _MenuAction('Edit course', () => _editCourse(c)),
                _MenuAction('Add folder', () => _addSection(c.id, o, null)),
                if (index > 0)
                  _MenuAction('Move up', () => _reorder('courses', [for (final x in courses) x.id], index, -1)),
                if (index < courses.length - 1)
                  _MenuAction('Move down', () => _reorder('courses', [for (final x in courses) x.id], index, 1)),
                _MenuAction('Delete', () => _deleteCourse(c, o), danger: true),
              ],
      ),
      if (open)
        if (o == null)
          const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator())
        else
          ..._childRows(courses, c, o, null, 1),
    ];
  }

  List<Widget> _childRows(List<Course> courses, Course c, CourseOutline o, String? parentId, int depth) {
    final sections = o.sectionsIn(parentId);
    final lessons = o.lessonsIn(parentId);
    return [
      for (final (i, s) in sections.indexed) ...[
        _TreeRow(
          depth: depth,
          expanded: _expanded.contains(s.id),
          onToggle: () => setState(() => _expanded.contains(s.id) ? _expanded.remove(s.id) : _expanded.add(s.id)),
          title: s.title,
          trailingText: '${o.lessonCountUnder(s.id)}',
          selected: _sel == _Sel(_Kind.section, c.id, s.id),
          onTap: () {
            setState(() => _expanded.add(s.id));
            _select(_Sel(_Kind.section, c.id, s.id));
          },
          menu: [
            _MenuAction('Rename', () => _renameSection(s)),
            _MenuAction('Add folder inside', () => _addSection(c.id, o, s.id)),
            _MenuAction('Move to…', () => _move(courses, section: s)),
            if (i > 0)
              _MenuAction(
                'Move up',
                () => _reorder('sections', [for (final x in sections) x.id], i, -1, courseId: c.id),
              ),
            if (i < sections.length - 1)
              _MenuAction(
                'Move down',
                () => _reorder('sections', [for (final x in sections) x.id], i, 1, courseId: c.id),
              ),
            _MenuAction('Delete', () => _deleteSection(o, s), danger: true),
          ],
        ),
        if (_expanded.contains(s.id)) ..._childRows(courses, c, o, s.id, depth + 1),
      ],
      for (final (i, l) in lessons.indexed)
        _TreeRow(
          depth: depth,
          icon: _iconFor(l.kind),
          title: l.title,
          muted: !l.published,
          selected: _sel == _Sel(_Kind.lesson, c.id, l.id),
          onTap: () => _select(_Sel(_Kind.lesson, c.id, l.id)),
          menu: [
            _MenuAction(l.published ? 'Hide from students' : 'Show to students', () => _setPublished(l, !l.published)),
            _MenuAction('Move to…', () => _move(courses, lesson: l)),
            if (i > 0)
              _MenuAction('Move up', () => _reorder('lessons', [for (final x in lessons) x.id], i, -1, courseId: c.id)),
            if (i < lessons.length - 1)
              _MenuAction(
                'Move down',
                () => _reorder('lessons', [for (final x in lessons) x.id], i, 1, courseId: c.id),
              ),
            _MenuAction('Delete', () => _deleteLesson(l), danger: true),
          ],
        ),
    ];
  }

  // ----- right pane ---------------------------------------------------------

  Widget _detailPane(BuildContext context, List<Course> courses, Map<String, AsyncValue<CourseOutline>> outlines) {
    final sel = _sel;
    final course = sel == null ? null : courses.where((c) => c.id == sel.courseId).firstOrNull;
    final outline = sel == null ? null : outlines[sel.courseId]?.value;
    if (sel == null || course == null) return _emptyPane(courses.isEmpty);
    if (outline == null) return const Center(child: CircularProgressIndicator());

    switch (sel.kind) {
      case _Kind.course:
        return _containerPane(
          course: course,
          outline: outline,
          sectionId: null,
          title: course.title,
          breadcrumb: 'Course',
          actions: [
            StatusPill(label: course.published ? 'Published' : 'Hidden', positive: course.published),
            OutlinedButton(
              style: compactOutlined,
              onPressed: () => _editCourse(course),
              child: const Text('Edit course'),
            ),
          ],
          description: course.description,
        );
      case _Kind.section:
        final s = outline.sections.where((x) => x.id == sel.id).firstOrNull;
        if (s == null) return _emptyPane(false);
        return _containerPane(
          course: course,
          outline: outline,
          sectionId: s.id,
          title: s.title,
          breadcrumb: _breadcrumb(course, outline, s.parentId),
          actions: [
            OutlinedButton(style: compactOutlined, onPressed: () => _renameSection(s), child: const Text('Rename')),
            OutlinedButton(
              style: compactOutlined,
              onPressed: () => _move(courses, section: s),
              child: const Text('Move to…'),
            ),
          ],
        );
      case _Kind.lesson:
        final l = outline.lessons.where((x) => x.id == sel.id).firstOrNull;
        if (l == null) return _emptyPane(false);
        final crumb = _breadcrumb(course, outline, l.sectionId);
        if (l.kind == LessonKind.quiz) {
          return QuizEditor(
            key: ValueKey(l.id),
            lesson: l,
            dirty: _dirty,
            breadcrumb: crumb,
            onSaved: () => _refresh(l.courseId),
          );
        }
        return _lessonPane(l, crumb, courses);
    }
  }

  Widget _emptyPane(bool noCourses) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(color: MpPalette.brandSoft, borderRadius: BorderRadius.circular(16)),
          child: const Icon(Icons.touch_app_outlined, color: MpPalette.brand),
        ),
        const SizedBox(height: 16),
        Text(
          noCourses ? 'Create your first course to begin.' : 'Pick a course, folder or lesson on the left to edit it.',
          style: const TextStyle(color: MpPalette.muted),
        ),
        if (noCourses) ...[
          const SizedBox(height: 16),
          FilledButton(style: compactFilled, onPressed: _editCourse, child: const Text('New course')),
        ],
      ],
    ),
  );

  Widget _containerPane({
    required Course course,
    required CourseOutline outline,
    required String? sectionId,
    required String title,
    required String breadcrumb,
    required List<Widget> actions,
    String description = '',
  }) {
    final sections = outline.sectionsIn(sectionId);
    final lessons = outline.lessonsIn(sectionId);
    final scope = sectionId == null
        ? outline.lessons
        : outline.lessons.where((l) => outline.subtreeOf(sectionId).contains(l.sectionId)).toList();
    int count(LessonKind k) => scope.where((l) => l.kind == k).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaneHeader(title: title, breadcrumb: breadcrumb, actions: actions),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
            children: [
              if (description.isNotEmpty) ...[
                Text(description, style: const TextStyle(color: Color(0xFF334155))),
                const SizedBox(height: 16),
              ],
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _Stat(value: '${scope.length}', label: 'Lessons'),
                  _Stat(value: '${count(LessonKind.quiz)}', label: 'Quizzes'),
                  _Stat(value: '${count(LessonKind.youtube)}', label: 'Videos'),
                  _Stat(value: '${scope.where((l) => !l.published).length}', label: 'Hidden'),
                ],
              ),
              const SizedBox(height: 24),
              const Text(
                'Add here',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: MpPalette.muted),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    style: compactOutlined,
                    onPressed: () => _addSection(course.id, outline, sectionId),
                    icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                    label: const Text('Folder'),
                  ),
                  for (final e in _kindLabels.entries)
                    OutlinedButton.icon(
                      style: compactOutlined,
                      onPressed: () => _addLesson(course.id, outline, sectionId, e.key),
                      icon: Icon(_iconFor(e.key), size: 18),
                      label: Text(e.value),
                    ),
                ],
              ),
              const SizedBox(height: 28),
              Text(
                sections.isEmpty && lessons.isEmpty ? 'Nothing here yet.' : 'Inside',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: MpPalette.muted),
              ),
              const SizedBox(height: 8),
              for (final s in sections)
                _ItemRow(
                  icon: Icons.folder_outlined,
                  title: s.title,
                  subtitle: outline.lessonCountUnder(s.id) == 1
                      ? '1 lesson'
                      : '${outline.lessonCountUnder(s.id)} lessons',
                  onTap: () {
                    setState(
                      () => _expanded
                        ..add(sectionId ?? course.id)
                        ..add(s.id),
                    );
                    _select(_Sel(_Kind.section, course.id, s.id));
                  },
                ),
              for (final l in lessons)
                _ItemRow(
                  icon: _iconFor(l.kind),
                  title: l.title,
                  subtitle: '${_kindLabels[l.kind]}${l.published ? '' : ' · hidden from students'}',
                  onTap: () {
                    setState(() => _expanded.add(sectionId ?? course.id));
                    _select(_Sel(_Kind.lesson, course.id, l.id));
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _lessonPane(Lesson l, String crumb, List<Course> courses) {
    final videoId = l.kind == LessonKind.youtube ? parseYoutubeId(l.youtubeVideoId ?? '') : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaneHeader(
          title: l.title,
          breadcrumb: crumb,
          actions: [
            StatusPill(label: l.published ? 'Published' : 'Hidden', positive: l.published),
            OutlinedButton(
              style: compactOutlined,
              onPressed: () => _setPublished(l, !l.published),
              child: Text(l.published ? 'Hide' : 'Publish'),
            ),
            OutlinedButton(
              style: compactOutlined,
              onPressed: () => _move(courses, lesson: l),
              child: const Text('Move to…'),
            ),
            FilledButton(style: compactFilled, onPressed: () => _editLesson(l), child: const Text('Edit')),
          ],
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
            children: [
              Text(
                _kindLabels[l.kind]!,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: MpPalette.muted),
              ),
              const SizedBox(height: 10),
              if (l.kind == LessonKind.youtube)
                Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: AspectRatio(
                            aspectRatio: 16 / 9,
                            child: videoId == null
                                ? const ColoredBox(
                                    color: MpPalette.faint,
                                    child: Center(child: Text('No valid video link')),
                                  )
                                : Image.network(
                                    'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => const ColoredBox(color: MpPalette.faint),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SelectableText(
                          videoId == null ? (l.youtubeVideoId ?? '') : 'youtube.com/watch?v=$videoId',
                          style: const TextStyle(color: MpPalette.muted),
                        ),
                      ],
                    ),
                  ),
                ),
              if (l.kind == LessonKind.pdf || l.kind == LessonKind.audio)
                Text(
                  l.filePath?.split('/').last ?? l.externalUrl ?? 'No file attached yet.',
                  style: const TextStyle(fontSize: 15),
                ),
              if (l.kind == LessonKind.note)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    border: Border.all(color: MpPalette.line),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SelectableText(
                    (l.body ?? '').isEmpty ? 'This note is empty.' : l.body!,
                    style: const TextStyle(height: 1.6),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Small pieces
// ---------------------------------------------------------------------------

class _MenuAction {
  _MenuAction(this.label, this.run, {this.danger = false});

  final String label;
  final VoidCallback run;
  final bool danger;
}

/// One line of the tree: indent, chevron or icon, title, count, and a "…" menu.
class _TreeRow extends StatelessWidget {
  const _TreeRow({
    required this.depth,
    required this.title,
    required this.onTap,
    required this.selected,
    this.icon,
    this.expanded,
    this.onToggle,
    this.subtitle,
    this.trailingText,
    this.menu,
    this.bold = false,
    this.muted = false,
  });

  final int depth;
  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool? expanded;
  final VoidCallback? onToggle;
  final VoidCallback onTap;
  final bool selected;
  final String? trailingText;
  final List<_MenuAction>? menu;
  final bool bold;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? const Color(0xFF134E4A)
        : muted
        ? MpPalette.muted
        : const Color(0xFF1E293B);
    return Material(
      color: selected ? MpPalette.brandSoft : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.only(left: 4.0 + depth * 16, right: 2),
          child: SizedBox(
            height: subtitle == null ? 34 : 46,
            child: Row(
              children: [
                SizedBox(
                  width: 26,
                  child: expanded != null
                      ? InkWell(
                          borderRadius: BorderRadius.circular(4),
                          onTap: onToggle,
                          child: Icon(
                            expanded! ? Icons.expand_more : Icons.chevron_right,
                            size: 18,
                            color: MpPalette.muted,
                          ),
                        )
                      : Icon(icon, size: 16, color: selected ? MpPalette.brand : MpPalette.muted),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: color,
                          fontWeight: selected || bold ? FontWeight.w600 : FontWeight.w400,
                          fontStyle: muted ? FontStyle.italic : FontStyle.normal,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5, color: MpPalette.muted),
                        ),
                    ],
                  ),
                ),
                if (trailingText != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Text(trailingText!, style: const TextStyle(fontSize: 12, color: MpPalette.muted)),
                  ),
                if (menu != null)
                  SizedBox(
                    width: 30,
                    height: 30,
                    child: PopupMenuButton<_MenuAction>(
                      tooltip: 'More',
                      padding: EdgeInsets.zero,
                      iconSize: 18,
                      icon: const Icon(Icons.more_horiz, color: MpPalette.muted),
                      onSelected: (a) => a.run(),
                      itemBuilder: (_) => [
                        for (final a in menu!)
                          PopupMenuItem(
                            value: a,
                            height: 38,
                            child: Text(
                              a.label,
                              style: TextStyle(fontSize: 13.5, color: a.danger ? MpPalette.danger : null),
                            ),
                          ),
                      ],
                    ),
                  )
                else
                  const SizedBox(width: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    width: 140,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: MpPalette.tint, borderRadius: BorderRadius.circular(12)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        Text(label, style: const TextStyle(fontSize: 12.5, color: MpPalette.muted)),
      ],
    ),
  );
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.icon, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: MpPalette.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 18, color: MpPalette.brand),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              Text(subtitle, style: const TextStyle(fontSize: 12.5, color: MpPalette.muted)),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right, size: 18, color: MpPalette.muted),
            ],
          ),
        ),
      ),
    ),
  );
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
      saved = await ref
          .read(adminRepositoryProvider)
          .saveCourse(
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
          TextField(
            controller: _title,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Title'),
          ),
          const SizedBox(height: 14),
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
    Lesson? result;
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
      result = lesson;
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context, result);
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
            TextField(
              controller: _title,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            const SizedBox(height: 14),
            if (kind == LessonKind.youtube)
              TextField(
                controller: _link,
                decoration: const InputDecoration(
                  labelText: 'YouTube link',
                  helperText: 'A watch link, a youtu.be link, the embed code or the video id',
                ),
              ),
            if (kind == LessonKind.note)
              TextField(
                controller: _body,
                maxLines: 12,
                decoration: const InputDecoration(labelText: 'Text'),
              ),
            if (kind == LessonKind.pdf || kind == LessonKind.audio) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _pick,
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Choose file'),
                  ),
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
