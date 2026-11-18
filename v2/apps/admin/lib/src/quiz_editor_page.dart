import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';

import 'common.dart';

/// Edits one quiz: its settings and the whole list of questions, saved together.
class QuizEditorPage extends ConsumerStatefulWidget {
  const QuizEditorPage({super.key, required this.lesson});

  final Lesson lesson;

  @override
  ConsumerState<QuizEditorPage> createState() => _QuizEditorPageState();
}

class _QuizEditorPageState extends ConsumerState<QuizEditorPage> {
  final _title = TextEditingController();
  final _minutes = TextEditingController();
  final _negative = TextEditingController();
  final _description = TextEditingController();
  bool _ranked = false;
  bool _showAnswers = true;
  late bool _published = widget.lesson.published;
  String? _solutionPath;
  List<DraftQuestion> _questions = [];

  bool _loading = true;
  Object? _loadError;
  bool _saving = false;
  bool _dirty = false;

  String get _quizId => widget.lesson.id;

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
          options: [for (final o in q.options) DraftOption(id: o.id, body: o.body, isCorrect: o.id == q.correctOptionId)],
        ),
    ];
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
      if (problem != null) return showMessage(context, 'Question ${i + 1}: $problem');
    }
    final minutes = _minutes.text.trim().isEmpty ? null : double.tryParse(_minutes.text.trim());
    if (_minutes.text.trim().isNotEmpty && (minutes == null || minutes <= 0)) {
      return showMessage(context, 'Time must be a number of minutes, or empty for no limit.');
    }
    final negative = double.tryParse(_negative.text.trim());
    if (negative == null || negative < 0) return showMessage(context, 'Negative mark must be 0 or more.');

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
        id: l.id, courseId: l.courseId, sectionId: l.sectionId, kind: l.kind, title: _title.text,
        published: _published, isPreview: l.isPreview,
      );
      if (mounted) setState(() => _apply(bundle));
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) showMessage(context, 'Saved.');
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
    if (imported != null && imported.isNotEmpty) _changed(() => _questions.addAll(imported));
  }

  Future<void> _showResults() => showDialog<void>(context: context, builder: (_) => _ResultsDialog(quizId: _quizId));

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final leave = await confirm(
          context,
          title: 'Leave without saving?',
          message: 'Your changes to this quiz will be lost.',
          action: 'Leave',
        );
        if (leave) {
          setState(() => _dirty = false);
          WidgetsBinding.instance.addPostFrameCallback((_) => navigator.pop());
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_title.text.isEmpty ? 'Quiz' : _title.text),
          actions: [
            TextButton.icon(onPressed: _showResults, icon: const Icon(Icons.insights_outlined), label: const Text('Results')),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: FilledButton.icon(
                onPressed: _saving || _loading ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Saving…' : _dirty ? 'Save changes' : 'Saved'),
              ),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(friendlyError(_loadError!)),
                    const SizedBox(height: 12),
                    FilledButton.tonal(onPressed: _load, child: const Text('Try again')),
                  ],
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _questions.length + 2,
                    itemBuilder: (context, i) {
                      if (i == 0) return _settings(context);
                      if (i == _questions.length + 1) return _footer();
                      final q = _questions[i - 1];
                      return _QuestionCard(
                        key: ObjectKey(q),
                        number: i,
                        question: q,
                        onChanged: _changed,
                        onDelete: () => _changed(() => _questions.remove(q)),
                        onMove: (delta) => _changed(() {
                          final from = _questions.indexOf(q);
                          final to = from + delta;
                          if (to < 0 || to >= _questions.length) return;
                          _questions
                            ..removeAt(from)
                            ..insert(to, q);
                        }),
                      );
                    },
                  ),
                ),
              ),
      ),
    );
  }

  Widget _settings(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _title,
            decoration: const InputDecoration(labelText: 'Quiz name'),
            onChanged: (_) => _changed(),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _minutes,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Time (minutes)', helperText: 'Empty = no time limit'),
                  onChanged: (_) => _changed(),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: TextField(
                  controller: _negative,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Marks lost per wrong answer', helperText: ' '),
                  onChanged: (_) => _changed(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Practice'), icon: Icon(Icons.fitness_center)),
              ButtonSegment(value: true, label: Text('Ranked test'), icon: Icon(Icons.leaderboard_outlined)),
            ],
            selected: {_ranked},
            onSelectionChanged: (v) => _changed(() => _ranked = v.first),
          ),
          const SizedBox(height: 6),
          Text(
            _ranked
                ? 'Online only, timed by the server, first attempt goes on the leaderboard. Answers stay hidden until submitted.'
                : 'Students can download it, take it offline and retake it as often as they like.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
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
          TextField(
            controller: _description,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Description (optional)'),
            onChanged: (_) => _changed(),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _uploadSolution,
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: Text(_solutionPath == null ? 'Upload solution PDF' : 'Replace solution PDF'),
              ),
              if (_solutionPath != null) ...[
                const SizedBox(width: 12),
                const Icon(Icons.check_circle, size: 18, color: Color(0xFF2E7D32)),
                const SizedBox(width: 4),
                const Text('Solution PDF attached'),
                TextButton(onPressed: () => _changed(() => _solutionPath = null), child: const Text('Remove')),
              ],
            ],
          ),
        ],
      ),
    ),
  );

  Widget _footer() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.tonalIcon(
          onPressed: () => _changed(() => _questions.add(
            DraftQuestion(sectionLabel: _questions.isEmpty ? '' : _questions.last.sectionLabel),
          )),
          icon: const Icon(Icons.add),
          label: const Text('Add question'),
        ),
        OutlinedButton.icon(
          onPressed: _import,
          icon: const Icon(Icons.table_rows_outlined),
          label: const Text('Import from spreadsheet'),
        ),
        Text('${_questions.length} question${_questions.length == 1 ? '' : 's'}'),
      ],
    ),
  );
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({
    super.key,
    required this.number,
    required this.question,
    required this.onChanged,
    required this.onDelete,
    required this.onMove,
  });

  final int number;
  final DraftQuestion question;
  final void Function([VoidCallback? change]) onChanged;
  final VoidCallback onDelete;
  final void Function(int delta) onMove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final q = question;
    final problem = q.problem;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Question $number', style: Theme.of(context).textTheme.titleSmall),
                if (problem != null) ...[
                  const SizedBox(width: 12),
                  Expanded(child: Text(problem, style: TextStyle(color: scheme.error))),
                ] else
                  const Spacer(),
                IconButton(onPressed: () => onMove(-1), icon: const Icon(Icons.arrow_upward), tooltip: 'Move up'),
                IconButton(onPressed: () => onMove(1), icon: const Icon(Icons.arrow_downward), tooltip: 'Move down'),
                IconButton(onPressed: onDelete, icon: const Icon(Icons.delete_outline), tooltip: 'Delete question'),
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
                    decoration: const InputDecoration(labelText: 'Question'),
                    onChanged: (v) => onChanged(() => q.body = v),
                  ),
                  const SizedBox(height: 8),
                  for (final o in q.options)
                    Row(
                      key: ObjectKey(o),
                      children: [
                        IconButton(
                          tooltip: 'Mark as the correct answer',
                          icon: Icon(
                            o.isCorrect ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                            color: o.isCorrect ? const Color(0xFF2E7D32) : scheme.outline,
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
                  if (q.options.length < 6)
                    TextButton.icon(
                      onPressed: () => onChanged(() => q.options.add(DraftOption())),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add option'),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 200,
                        child: TextFormField(
                          initialValue: q.sectionLabel,
                          decoration: const InputDecoration(labelText: 'Section (optional)'),
                          onChanged: (v) => onChanged(() => q.sectionLabel = v),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: TextFormField(
                          initialValue: q.explanation,
                          maxLines: null,
                          decoration: const InputDecoration(labelText: 'Explanation shown in the review (optional)'),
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
                      DataCell(Text(r['mode'] == 'ranked' ? (r['counts_for_rank'] == true ? 'Ranked' : 'Retake') : 'Practice')),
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
