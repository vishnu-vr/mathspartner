import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';

import 'common.dart';

/// Edits one quiz inside the right-hand pane: questions and settings, saved together.
/// [dirty] is kept up to date so the page can warn before switching away from unsaved edits.
class QuizEditor extends ConsumerStatefulWidget {
  const QuizEditor({super.key, required this.lesson, required this.dirty, this.breadcrumb, this.onSaved});

  final Lesson lesson;
  final ValueNotifier<bool> dirty;
  final String? breadcrumb;
  final VoidCallback? onSaved;

  @override
  ConsumerState<QuizEditor> createState() => _QuizEditorState();
}

class _QuizEditorState extends ConsumerState<QuizEditor> {
  final _title = TextEditingController();
  final _minutes = TextEditingController();
  final _negative = TextEditingController();
  final _description = TextEditingController();
  bool _ranked = false;
  bool _showAnswers = true;
  late bool _published = widget.lesson.published;
  String? _solutionPath;
  List<DraftQuestion> _questions = [];
  int? _open = 0; // index of the expanded question
  bool _settingsTab = false;

  bool _loading = true;
  Object? _loadError;
  bool _saving = false;

  String get _quizId => widget.lesson.id;

  set _dirty(bool value) => widget.dirty.value = value;

  @override
  void initState() {
    super.initState();
    _title.text = widget.lesson.title;
    _load();
  }

  @override
  void dispose() {
    for (final c in [_title, _minutes, _negative, _description]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      QuizBundle? bundle;
      try {
        bundle = await ref.read(contentRepositoryProvider).quizBundle(_quizId);
      } on StateError {
        bundle = null; // a new quiz that has never been saved
      }
      if (!mounted) return;
      setState(() {
        _apply(bundle);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadError = e;
          _loading = false;
        });
      }
    }
  }

  void _apply(QuizBundle? b) {
    _minutes.text = b?.durationSeconds == null ? '' : formatScore(b!.durationSeconds! / 60);
    _negative.text = formatScore(b?.negativeMark ?? 0.33);
    _description.text = b?.description ?? '';
    _ranked = b?.ranked ?? false;
    _showAnswers = b?.showAnswers ?? true;
    _solutionPath = b?.solutionPdfPath;
    _questions = [
      for (final q in b?.questions ?? const <QuizQuestion>[])
        DraftQuestion(
          id: q.id,
          body: q.body,
          sectionLabel: q.sectionLabel,
          explanation: q.explanation ?? '',
          imagePath: q.imagePath,
          options: [
            for (final o in q.options) DraftOption(id: o.id, body: o.body, isCorrect: o.id == q.correctOptionId),
          ],
        ),
    ];
    if (_questions.isEmpty) _open = null;
    _dirty = false;
  }

  void _changed([VoidCallback? change]) => setState(() {
    change?.call();
    _dirty = true;
  });

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) return showMessage(context, 'Give the quiz a name.');
    if (_questions.isEmpty) return showMessage(context, 'Add at least one question.');
    for (final (i, q) in _questions.indexed) {
      final problem = q.problem;
      if (problem != null) {
        setState(() {
          _settingsTab = false;
          _open = i;
        });
        return showMessage(context, 'Question ${i + 1}: $problem');
      }
    }
    final minutes = _minutes.text.trim().isEmpty ? null : double.tryParse(_minutes.text.trim());
    if (_minutes.text.trim().isNotEmpty && (minutes == null || minutes <= 0)) {
      setState(() => _settingsTab = true);
      return showMessage(context, 'Time must be a number of minutes, or empty for no limit.');
    }
    final negative = double.tryParse(_negative.text.trim());
    if (negative == null || negative < 0) {
      setState(() => _settingsTab = true);
      return showMessage(context, 'Negative mark must be 0 or more.');
    }

    setState(() => _saving = true);
    final ok = await guard(context, () async {
      final admin = ref.read(adminRepositoryProvider);
      final bundle = await admin.saveQuiz(
        lessonId: _quizId,
        settings: {
          'duration_seconds': minutes == null ? null : (minutes * 60).round(),
          'negative_mark': negative,
          'ranked': _ranked,
          'allow_offline': !_ranked,
          'show_answers': _showAnswers,
          'description': _description.text.trim(),
          'solution_pdf_path': _solutionPath ?? '',
        },
        questions: _questions,
      );
      final l = widget.lesson;
      await admin.saveLesson(
        id: l.id,
        courseId: l.courseId,
        sectionId: l.sectionId,
        kind: l.kind,
        title: _title.text,
        published: _published,
        isPreview: l.isPreview,
      );
      if (mounted) setState(() => _apply(bundle));
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      widget.onSaved?.call();
      showMessage(context, 'Saved.');
    }
  }

  Future<void> _uploadSolution() async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
    if (files.isEmpty || !mounted) return;
    final path = 'lessons/$_quizId/solution.pdf';
    final ok = await guard(context, () async {
      await ref.read(fileStoreProvider).upload(path, await files.first.readAsBytes(), contentType: 'application/pdf');
    });
    if (ok && mounted) {
      _changed(() => _solutionPath = path);
      showMessage(context, 'Uploaded. Press Save to attach it to the quiz.');
    }
  }

  Future<void> _import() async {
    final sections = {for (final q in _questions) q.sectionLabel}.where((s) => s.isNotEmpty);
    final imported = await showDialog<List<DraftQuestion>>(
      context: context,
      builder: (_) => _ImportDialog(defaultSection: sections.length == 1 ? sections.first : ''),
    );
    if (imported != null && imported.isNotEmpty) {
      _changed(() {
        _open = _questions.length;
        _questions.addAll(imported);
      });
    }
  }

  void _addQuestion() => _changed(() {
    _questions.add(DraftQuestion(sectionLabel: _questions.isEmpty ? '' : _questions.last.sectionLabel));
    _open = _questions.length - 1;
  });

  Future<void> _showResults() => showDialog<void>(
    context: context,
    builder: (_) => _ResultsDialog(quizId: _quizId),
  );

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(friendlyError(_loadError!)),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('Try again')),
          ],
        ),
      );
    }
    final problems = _questions.where((q) => q.problem != null).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaneHeader(
          breadcrumb: widget.breadcrumb,
          title: _title.text.isEmpty ? 'Untitled quiz' : _title.text,
          actions: [
            StatusPill(label: _published ? 'Published' : 'Hidden', positive: _published),
            OutlinedButton(style: compactOutlined, onPressed: _showResults, child: const Text('Results')),
            ValueListenableBuilder<bool>(
              valueListenable: widget.dirty,
              builder: (context, dirty, _) => FilledButton(
                style: compactFilled,
                onPressed: _saving || !dirty ? null : _save,
                child: Text(
                  _saving
                      ? 'Saving…'
                      : dirty
                      ? 'Save changes'
                      : 'Saved',
                ),
              ),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: MpPalette.line)),
          ),
          child: Row(
            children: [
              _Tab(
                label: 'Questions · ${_questions.length}',
                selected: !_settingsTab,
                onTap: () => setState(() => _settingsTab = false),
              ),
              _Tab(label: 'Settings', selected: _settingsTab, onTap: () => setState(() => _settingsTab = true)),
            ],
          ),
        ),
        Expanded(child: _settingsTab ? _settings(context) : _questionList(context, problems)),
      ],
    );
  }

  Widget _questionList(BuildContext context, int problems) {
    final summary = [
      _minutes.text.trim().isEmpty ? 'No time limit' : '${_minutes.text.trim()} min',
      '−${_negative.text.trim()} per wrong answer',
      _ranked ? 'Ranked test' : 'Practice',
    ].join(' · ');
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 40),
      itemCount: _questions.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  style: compactOutlined,
                  onPressed: _addQuestion,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add question'),
                ),
                OutlinedButton.icon(
                  style: compactOutlined,
                  onPressed: _import,
                  icon: const Icon(Icons.table_rows_outlined, size: 18),
                  label: const Text('Paste from spreadsheet'),
                ),
                const SizedBox(width: 8),
                Text(summary, style: const TextStyle(fontSize: 13, color: MpPalette.muted)),
                if (problems > 0)
                  Text(
                    '· $problems need fixing',
                    style: const TextStyle(fontSize: 13, color: MpPalette.danger, fontWeight: FontWeight.w600),
                  ),
              ],
            ),
          );
        }
        final index = i - 1;
        final q = _questions[index];
        return _QuestionCard(
          key: ObjectKey(q),
          number: index + 1,
          question: q,
          expanded: _open == index,
          onExpand: () => setState(() => _open = _open == index ? null : index),
          onChanged: _changed,
          onDelete: () => _changed(() {
            _questions.remove(q);
            _open = null;
          }),
          onMove: (delta) => _changed(() {
            final from = _questions.indexOf(q);
            final to = from + delta;
            if (to < 0 || to >= _questions.length) return;
            _questions
              ..removeAt(from)
              ..insert(to, q);
            _open = to;
          }),
        );
      },
    );
  }

  Widget _settings(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
    children: [
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FieldLabel('Quiz name'),
            TextField(controller: _title, onChanged: (_) => _changed()),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const FieldLabel('Time limit (minutes)'),
                      TextField(
                        controller: _minutes,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(hintText: 'Empty = no limit'),
                        onChanged: (_) => _changed(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const FieldLabel('Marks lost per wrong answer'),
                      TextField(
                        controller: _negative,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => _changed(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            const FieldLabel('Mode'),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('Practice')),
                ButtonSegment(value: true, label: Text('Ranked test')),
              ],
              selected: {_ranked},
              onSelectionChanged: (v) => _changed(() => _ranked = v.first),
            ),
            const SizedBox(height: 6),
            Text(
              _ranked
                  ? 'Online only, timed by the server; a student\'s first attempt goes on the leaderboard. Answers stay hidden until submitted.'
                  : 'Students can download it, take it offline and retake it as often as they like.',
              style: const TextStyle(fontSize: 13, color: MpPalette.muted),
            ),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show answers after submitting'),
              value: _showAnswers,
              onChanged: (v) => _changed(() => _showAnswers = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Visible to students'),
              value: _published,
              onChanged: (v) => _changed(() => _published = v),
            ),
            const SizedBox(height: 8),
            const FieldLabel('Description (optional)'),
            TextField(controller: _description, maxLines: 3, onChanged: (_) => _changed()),
            const SizedBox(height: 18),
            const FieldLabel('Solution PDF'),
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  style: compactOutlined,
                  onPressed: _uploadSolution,
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: Text(_solutionPath == null ? 'Upload PDF' : 'Replace PDF'),
                ),
                if (_solutionPath != null) ...[
                  const Text(
                    'Attached',
                    style: TextStyle(color: MpPalette.success, fontWeight: FontWeight.w600),
                  ),
                  TextButton(onPressed: () => _changed(() => _solutionPath = null), child: const Text('Remove')),
                ],
              ],
            ),
          ],
        ),
      ),
    ],
  );
}

class _Tab extends StatelessWidget {
  const _Tab({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: selected ? MpPalette.brand : Colors.transparent, width: 2)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? MpPalette.ink : MpPalette.muted,
        ),
      ),
    ),
  );
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({
    super.key,
    required this.number,
    required this.question,
    required this.expanded,
    required this.onExpand,
    required this.onChanged,
    required this.onDelete,
    required this.onMove,
  });

  final int number;
  final DraftQuestion question;
  final bool expanded;
  final VoidCallback onExpand;
  final void Function([VoidCallback? change]) onChanged;
  final VoidCallback onDelete;
  final void Function(int delta) onMove;

  @override
  Widget build(BuildContext context) {
    final q = question;
    final problem = q.problem;
    if (!expanded) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: problem != null ? const Color(0xFFFECACA) : MpPalette.line),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onExpand,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  SizedBox(
                    width: 40,
                    child: Text('Q$number', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                  Expanded(
                    child: Text(
                      q.body.trim().isEmpty ? 'Empty question' : q.body.trim().replaceAll('\n', ' '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: q.body.trim().isEmpty ? MpPalette.muted : const Color(0xFF334155)),
                    ),
                  ),
                  if (problem != null) ...[
                    const SizedBox(width: 8),
                    const Icon(Icons.error_outline, size: 18, color: MpPalette.danger),
                  ],
                  if (q.sectionLabel.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    Text(q.sectionLabel, style: const TextStyle(fontSize: 12, color: MpPalette.muted)),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: MpPalette.brand),
        boxShadow: const [BoxShadow(color: Color(0xFFCCFBF1), spreadRadius: 3)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Q$number', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              if (problem != null) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(problem, style: const TextStyle(color: MpPalette.danger, fontSize: 13)),
                ),
              ] else
                const Spacer(),
              IconButton(
                onPressed: () => onMove(-1),
                icon: const Icon(Icons.arrow_upward, size: 18),
                tooltip: 'Move up',
              ),
              IconButton(
                onPressed: () => onMove(1),
                icon: const Icon(Icons.arrow_downward, size: 18),
                tooltip: 'Move down',
              ),
              IconButton(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline, size: 18),
                tooltip: 'Delete question',
              ),
              IconButton(onPressed: onExpand, icon: const Icon(Icons.expand_less, size: 20), tooltip: 'Collapse'),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  initialValue: q.body,
                  maxLines: null,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1.5),
                  decoration: const InputDecoration(hintText: 'Question'),
                  onChanged: (v) => onChanged(() => q.body = v),
                ),
                const SizedBox(height: 12),
                const Text('Options · tick the correct one', style: TextStyle(fontSize: 12, color: MpPalette.muted)),
                const SizedBox(height: 6),
                for (final o in q.options)
                  Padding(
                    key: ObjectKey(o),
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Mark as the correct answer',
                          icon: Icon(
                            o.isCorrect ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                            color: o.isCorrect ? MpPalette.brand : const Color(0xFF94A3B8),
                          ),
                          onPressed: () => onChanged(() {
                            for (final other in q.options) {
                              other.isCorrect = identical(other, o);
                            }
                          }),
                        ),
                        Expanded(
                          child: TextFormField(
                            initialValue: o.body,
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'Option ${q.options.indexOf(o) + 1}',
                              fillColor: o.isCorrect ? MpPalette.brandSoft : null,
                            ),
                            onChanged: (v) => onChanged(() => o.body = v),
                          ),
                        ),
                        if (q.options.length > 2)
                          IconButton(
                            tooltip: 'Remove option',
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => onChanged(() => q.options.remove(o)),
                          ),
                      ],
                    ),
                  ),
                if (q.options.length < 6)
                  TextButton.icon(
                    onPressed: () => onChanged(() => q.options.add(DraftOption())),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add option'),
                  ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 200,
                      child: TextFormField(
                        initialValue: q.sectionLabel,
                        decoration: const InputDecoration(isDense: true, hintText: 'Section (optional)'),
                        onChanged: (v) => onChanged(() => q.sectionLabel = v),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        initialValue: q.explanation,
                        maxLines: null,
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'Explanation shown in the review (optional)',
                        ),
                        onChanged: (v) => onChanged(() => q.explanation = v),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Paste rows from Excel / Google Sheets, or load a CSV file, and turn them into questions.
class _ImportDialog extends StatefulWidget {
  const _ImportDialog({required this.defaultSection});

  final String defaultSection;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  final _text = TextEditingController();
  QuestionImportResult? _result;

  void _read() => setState(() {
    _result = _text.text.trim().isEmpty ? null : parseQuestions(_text.text, defaultSection: widget.defaultSection);
  });

  Future<void> _loadFile() async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['csv', 'tsv', 'txt']);
    if (files.isEmpty) return;
    _text.text = utf8.decode(await files.first.readAsBytes(), allowMalformed: true);
    _read();
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Import questions'),
      content: SizedBox(
        width: 720,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Copy rows from a spreadsheet and paste them below. Columns, in this order:\n'
              'Question · Option 1 · Option 2 · Option 3 · Option 4 · Correct · Section · Explanation\n'
              '"Correct" is the option number (1–4), its letter (A–D) or its exact text. '
              'Section and Explanation may be left out.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              maxLines: 10,
              decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Paste here'),
              onChanged: (_) => _read(),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _loadFile,
              icon: const Icon(Icons.upload_file),
              label: const Text('Or choose a CSV file'),
            ),
            if (result != null) ...[
              const SizedBox(height: 8),
              Text(
                '${result.questions.length} question${result.questions.length == 1 ? '' : 's'} ready'
                '${result.errors.isEmpty ? '' : ', ${result.errors.length} row${result.errors.length == 1 ? '' : 's'} skipped'}',
                style: theme.textTheme.titleSmall,
              ),
              if (result.errors.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 120),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final e in result.errors) Text(e, style: TextStyle(color: theme.colorScheme.error)),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: result == null || result.questions.isEmpty ? null : () => Navigator.pop(context, result.questions),
          child: Text(result == null || result.questions.isEmpty ? 'Add' : 'Add ${result.questions.length}'),
        ),
      ],
    );
  }
}

class _ResultsDialog extends ConsumerWidget {
  const _ResultsDialog({required this.quizId});

  final String quizId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AlertDialog(
    title: const Text('Results'),
    content: SizedBox(
      width: 640,
      height: 480,
      child: FutureBuilder<List<Json>>(
        future: ref.read(adminRepositoryProvider).attemptsForQuiz(quizId),
        builder: (context, snapshot) {
          if (snapshot.hasError) return Center(child: Text(friendlyError(snapshot.error!)));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final rows = snapshot.data!;
          if (rows.isEmpty) return const Center(child: Text('No one has taken this quiz yet.'));
          return SingleChildScrollView(
            child: DataTable(
              columns: const [
                DataColumn(label: Text('Student')),
                DataColumn(label: Text('Score'), numeric: true),
                DataColumn(label: Text('Right'), numeric: true),
                DataColumn(label: Text('Wrong'), numeric: true),
                DataColumn(label: Text('Time')),
                DataColumn(label: Text('Type')),
              ],
              rows: [
                for (final r in rows)
                  DataRow(
                    cells: [
                      DataCell(Text(((r['profile'] as Map?)?['full_name'] as String?) ?? '')),
                      DataCell(Text(formatScore((r['score'] as num?)?.toDouble()))),
                      DataCell(Text('${r['correct_count'] ?? ''}')),
                      DataCell(Text('${r['wrong_count'] ?? ''}')),
                      DataCell(Text(r['duration_seconds'] == null ? '' : formatDuration(r['duration_seconds'] as int))),
                      DataCell(
                        Text(r['mode'] == 'ranked' ? (r['counts_for_rank'] == true ? 'Ranked' : 'Retake') : 'Practice'),
                      ),
                    ],
                  ),
              ],
            ),
          );
        },
      ),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
  );
}
