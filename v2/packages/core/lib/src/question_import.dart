// Turns rows pasted from a spreadsheet (or a CSV file) into quiz questions.
//
// Expected columns, in this order:
//   question | option 1 | option 2 | option 3 | option 4 | correct | section | explanation
// "correct" may be the option's number (1-4), its letter (A-D) or its exact text.
// Section and explanation are optional. A header row is detected and skipped.

class DraftOption {
  DraftOption({this.id, this.body = '', this.isCorrect = false});

  String? id;
  String body;
  bool isCorrect;

  Map<String, dynamic> toJson() => {if (id != null) 'id': id, 'body': body, 'is_correct': isCorrect};
}

/// An editable question, in the shape `admin_save_quiz` accepts.
class DraftQuestion {
  DraftQuestion({
    this.id,
    this.body = '',
    this.sectionLabel = '',
    this.explanation = '',
    this.imagePath,
    List<DraftOption>? options,
  }) : options = options ?? List.generate(4, (_) => DraftOption());

  String? id;
  String body;
  String sectionLabel;
  String explanation;
  String? imagePath;
  List<DraftOption> options;

  /// What stops this question from being saved, or null when it is fine.
  String? get problem {
    if (body.trim().isEmpty) return 'The question text is empty.';
    if (options.length < 2) return 'Add at least two options.';
    if (options.any((o) => o.body.trim().isEmpty)) return 'An option is empty.';
    final correct = options.where((o) => o.isCorrect).length;
    if (correct == 0) return 'Mark the correct option.';
    if (correct > 1) return 'Only one option can be correct.';
    return null;
  }

  Map<String, dynamic> toJson() => {
    if (id != null) 'id': id,
    'body': body.trim(),
    'section_label': sectionLabel.trim(),
    'explanation': explanation.trim(),
    'image_path': imagePath,
    'options': [for (final o in options) o.toJson()..['body'] = o.body.trim()],
  };
}

class QuestionImportResult {
  QuestionImportResult(this.questions, this.errors);

  final List<DraftQuestion> questions;

  /// One message per row that could not be read, e.g. "Row 7: ...".
  final List<String> errors;
}

/// Splits delimited text into rows of cells. Handles quoted cells containing the delimiter,
/// line breaks and doubled quotes, which is how spreadsheets copy such cells.
List<List<String>> parseDelimited(String text, {String? delimiter}) {
  final input = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final sep = delimiter ?? (input.contains('\t') ? '\t' : ',');
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  var cellStart = true;

  void endCell() {
    row.add(cell.toString());
    cell.clear();
    cellStart = true;
  }

  void endRow() {
    endCell();
    if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < input.length; i++) {
    final ch = input[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < input.length && input[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"' && cellStart) {
      quoted = true;
      cellStart = false;
    } else if (ch == sep) {
      endCell();
    } else if (ch == '\n') {
      endRow();
    } else {
      cell.write(ch);
      cellStart = false;
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

bool _looksLikeHeader(List<String> row) {
  final first = row.first.trim().toLowerCase();
  return first == 'question' || first == 'questions';
}

/// Reads questions from pasted text. [optionCount] is the number of option columns.
QuestionImportResult parseQuestions(String text, {int optionCount = 4, String defaultSection = ''}) {
  final rows = parseDelimited(text);
  final questions = <DraftQuestion>[];
  final errors = <String>[];

  for (var r = 0; r < rows.length; r++) {
    final cells = [for (final c in rows[r]) c.trim()];
    if (r == 0 && _looksLikeHeader(cells)) continue;
    final rowNumber = r + 1;

    if (cells.length < optionCount + 2) {
      errors.add('Row $rowNumber: expected the question, $optionCount options and the correct answer.');
      continue;
    }
    final body = cells[0];
    final optionTexts = cells.sublist(1, 1 + optionCount);
    final correctCell = cells[1 + optionCount];
    if (body.isEmpty) {
      errors.add('Row $rowNumber: the question is empty.');
      continue;
    }
    if (optionTexts.any((o) => o.isEmpty)) {
      errors.add('Row $rowNumber: an option is empty.');
      continue;
    }

    final correctIndex = _correctIndex(correctCell, optionTexts);
    if (correctIndex == null) {
      errors.add('Row $rowNumber: "$correctCell" is not an option number, letter or one of the options.');
      continue;
    }

    String cellAt(int i) => cells.length > i ? cells[i] : '';
    final section = cellAt(2 + optionCount);
    questions.add(DraftQuestion(
      body: body,
      sectionLabel: section.isEmpty ? defaultSection : section,
      explanation: cellAt(3 + optionCount),
      options: [
        for (var i = 0; i < optionTexts.length; i++) DraftOption(body: optionTexts[i], isCorrect: i == correctIndex),
      ],
    ));
  }
  return QuestionImportResult(questions, errors);
}

int? _correctIndex(String cell, List<String> options) {
  if (cell.isEmpty) return null;
  // The option's own text wins, so an option that is literally "2" or "B" still works.
  final exact = [for (var i = 0; i < options.length; i++) if (options[i] == cell) i];
  if (exact.length == 1) return exact.first;

  final number = int.tryParse(cell);
  if (number != null) return number >= 1 && number <= options.length ? number - 1 : null;

  final letter = cell.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
  if (letter.length == 1 && cell.length <= 3) {
    final index = letter.codeUnitAt(0) - 'A'.codeUnitAt(0);
    if (index >= 0 && index < options.length) return index;
  }

  final loose = [
    for (var i = 0; i < options.length; i++)
      if (options[i].toLowerCase() == cell.toLowerCase()) i,
  ];
  return loose.length == 1 ? loose.first : null;
}
