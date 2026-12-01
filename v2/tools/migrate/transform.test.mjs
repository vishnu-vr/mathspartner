// Run with: npm test   (inside tools/migrate)
import test from 'node:test';
import assert from 'node:assert/strict';
import { transform, findCorrectOption, legacyId, youtubeId, FALLBACK_COURSE_TITLE } from './transform.mjs';

const topic = (parent, child, type = '', extra = {}) => ({
  parent, child, type, on_off: '', duration: '', pdf_path: '', date: '', show_answers: '', description: '', ...extra,
});
const qa = (question, options, correct, section = '') => ({ question, options, correct, section });

const fixture = () => ({
  topics: [
    topic('null', 'QUESTION PAPERS'),
    topic('QUESTION PAPERS', 'ENGLISH'),
    // Practice quiz with a PDF whose path the old site forgot.
    topic('QUESTION PAPERS-ENGLISH', 'ARTICLES 1', 'quiz'),
    topic('QUESTION PAPERS-ENGLISH-ARTICLES 1', 'null', 'quiz', {
      on_off: 'true', show_answers: 'true', duration: 600, description: 'Ten questions',
    }),
    // Test-only quiz with a stored PDF path and a bad question.
    topic('QUESTION PAPERS-ENGLISH', 'ARTICLES 2', 'quiz'),
    topic('QUESTION PAPERS-ENGLISH-ARTICLES 2', 'null', 'quiz', {
      on_off: 'false', show_answers: 'false', duration: '',
      pdf_path: '/pdf_uploads/QUESTION PAPERS-ENGLISH-ARTICLES 2.pdf',
    }),
    topic('null', 'YOUTUBE'),
    topic('YOUTUBE', 'CLASS 1', 'youtube', { pdf_path: 'https://www.youtube.com/embed/abc123XYZ_-' }),
    topic('YOUTUBE-CLASS 1', 'youtube', 'youtube', { pdf_path: 'https://www.youtube.com/embed/abc123XYZ_-' }),
    topic('QUESTION PAPERS', 'LISTEN', 'audio'),
    topic('QUESTION PAPERS-LISTEN', 'audio', 'audio', { pdf_path: 'DRIVEFILEID' }),
    // A quiz sitting directly on the home page.
    topic('null', 'QUICK TEST', 'quiz'),
    topic('QUICK TEST', 'null', 'quiz', { on_off: 'true', show_answers: 'true', duration: 60 }),
    topic('null', 'HIDDEN', 'forbidden'),
    topic('QUESTION PAPERS', 'OLD CLASS', 'online_class'),
    topic('MISSING FOLDER', 'ORPHAN'),
  ],
  papers: [
    { name: 'QUESTION PAPERS-ENGLISH-ARTICLES 1', questions_and_answers_list: [
      qa('Pick one', ['a', 'an', 'the', 'none'], 'an', 'Grammar'),
      qa('Tom & Jerry', ['Tom &amp; Jerry ', 'x', 'y', 'z'], 'Tom & Jerry', 'Grammar'),
    ] },
    { name: 'QUESTION PAPERS-ENGLISH-ARTICLES 2', questions_and_answers_list: [
      qa('Good', ['1', '2', '3', '4'], '3'),
      qa('Broken', ['1', '2', '3', '4'], '5'),
    ] },
    { name: 'QUICK TEST', questions_and_answers_list: [qa('Dup', ['x', 'x', 'y', 'z'], 'x')] },
  ],
  userResults: [
    { _id: { $oid: 'r1' }, name: ' Asha ', quiz_name: 'QUESTION PAPERS-ENGLISH-ARTICLES 2', score: 3.67,
      correct: 4, wrong: 1, na: 0, date: '2023-01-05', time_taken: 5.7 },
    { _id: { $oid: 'r2' }, name: 'Binu', quiz_name: 'DELETED QUIZ', score: 1, correct: 1, wrong: 0, na: 9,
      date: 'not a date', time_taken: 1.1 },
  ],
  pdfFiles: [
    'QUESTION PAPERS-ENGLISH-ARTICLES 1.pdf',
    'QUESTION PAPERS-ENGLISH-ARTICLES 2.pdf',
    'LEFTOVER.pdf',
  ],
});

test('legacyId is a stable, valid uuid', () => {
  assert.equal(legacyId('a', 'b'), legacyId('a', 'b'));
  assert.notEqual(legacyId('a', 'b'), legacyId('ab'));
  assert.match(legacyId('x'), /^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
});

test('youtubeId accepts the embed URLs the old site stored', () => {
  assert.equal(youtubeId('https://www.youtube.com/embed/mH40J95OuLU'), 'mH40J95OuLU');
  assert.equal(youtubeId('https://youtu.be/mH40J95OuLU'), 'mH40J95OuLU');
  assert.equal(youtubeId('mH40J95OuLU'), 'mH40J95OuLU');
  assert.equal(youtubeId('not a video'), null);
});

test('findCorrectOption', () => {
  assert.deepEqual(findCorrectOption(['a', 'b'], 'b'), { index: 1, problem: null });
  assert.deepEqual(findCorrectOption(['a ', ' B'], 'b'), { index: 1, problem: null });
  assert.deepEqual(findCorrectOption(['x &amp; y', 'z'], 'x & y'), { index: 0, problem: null });
  assert.deepEqual(findCorrectOption(['x', 'x'], 'x'), { index: 0, problem: 'duplicate-options' });
  assert.deepEqual(findCorrectOption(['a', 'b'], 'c'), { index: -1, problem: 'no-match' });
  assert.deepEqual(findCorrectOption(['', 'b'], ''), { index: -1, problem: 'no-match' });
});

test('builds courses, sections and lessons from the path tree', () => {
  const out = transform(fixture());
  assert.deepEqual(out.courses.map((c) => [c.title, c.published]).sort(), [
    [FALLBACK_COURSE_TITLE, true], ['HIDDEN', true], ['QUESTION PAPERS', true], ['YOUTUBE', true],
  ]);
  assert.deepEqual(out.sections.map((s) => s.title), ['ENGLISH']);
  const english = out.sections[0];
  assert.equal(english.parent_id, null);
  assert.equal(english.course_id, out.courses.find((c) => c.title === 'QUESTION PAPERS').id);

  const titles = Object.fromEntries(out.lessons.map((l) => [l.title, l]));
  assert.deepEqual(Object.keys(titles).sort(), ['ARTICLES 1', 'ARTICLES 2', 'CLASS 1', 'LISTEN', 'QUICK TEST']);
  assert.equal(titles['ARTICLES 1'].section_id, english.id);
  assert.equal(titles['LISTEN'].section_id, null);
  assert.equal(titles['CLASS 1'].youtube_video_id, 'abc123XYZ_-');
  assert.match(titles['LISTEN'].external_url, /id=DRIVEFILEID$/);
  assert.equal(titles['QUICK TEST'].course_id, out.courses.find((c) => c.title === FALLBACK_COURSE_TITLE).id);
  assert.deepEqual(out.audioLinks, [{ lessonId: titles['LISTEN'].id, driveFileId: 'DRIVEFILEID' }]);
});

test('converts quiz settings, questions and answers', () => {
  const out = transform(fixture());
  const lesson = (title) => out.lessons.find((l) => l.title === title);
  const quiz = (title) => out.quizzes.find((q) => q.lesson_id === lesson(title).id);

  const first = quiz('ARTICLES 1');
  assert.equal(first.duration_seconds, 600);
  assert.equal(first.ranked, false);
  assert.equal(first.allow_offline, true);
  assert.equal(first.show_answers, true);
  assert.equal(first.description, 'Ten questions');

  const second = quiz('ARTICLES 2');
  assert.equal(second.duration_seconds, null);
  assert.equal(second.ranked, true);
  assert.equal(second.allow_offline, false);
  assert.equal(second.show_answers, false);
  assert.deepEqual(out.report.rankedQuizzes, ['QUESTION PAPERS-ENGLISH-ARTICLES 2']);

  // Every key points at an option of its own question, with the right text.
  for (const key of out.answerKeys) {
    const option = out.options.find((o) => o.id === key.correct_option_id);
    assert.equal(option.question_id, key.question_id);
  }
  const questionsOf = (title) => out.questions.filter((q) => q.quiz_id === lesson(title).id);
  const correctText = (question) => {
    const key = out.answerKeys.find((k) => k.question_id === question.id);
    return key && out.options.find((o) => o.id === key.correct_option_id).body;
  };
  assert.deepEqual(questionsOf('ARTICLES 1').map(correctText), ['an', 'Tom &amp; Jerry']);
  assert.equal(questionsOf('ARTICLES 1')[0].section_label, 'Grammar');

  // The broken question is kept without a key and its quiz is hidden.
  assert.deepEqual(questionsOf('ARTICLES 2').map(correctText), ['3', undefined]);
  assert.equal(lesson('ARTICLES 2').published, false);
  assert.equal(lesson('ARTICLES 1').published, true);
  assert.equal(out.report.unpublished.length, 1);
  assert.match(out.report.unpublished[0].problems[0], /question 2/);
  assert.ok(out.report.warnings.some((w) => w.includes('QUICK TEST') && w.includes('same text')));
});

test('links solution PDFs, including ones the old site lost', () => {
  const out = transform(fixture());
  const lesson = (title) => out.lessons.find((l) => l.title === title);
  assert.deepEqual(out.files.map((f) => f.source).sort(), [
    'QUESTION PAPERS-ENGLISH-ARTICLES 1.pdf', 'QUESTION PAPERS-ENGLISH-ARTICLES 2.pdf',
  ]);
  const quiz = out.quizzes.find((q) => q.lesson_id === lesson('ARTICLES 1').id);
  assert.equal(quiz.solution_pdf_path, `lessons/${lesson('ARTICLES 1').id}/solution.pdf`);
  assert.ok(out.report.warnings.some((w) => w.includes('re-linked')));
  assert.deepEqual(out.report.unusedPdfFiles, ['LEFTOVER.pdf']);
});

test('reports what it could not import', () => {
  const out = transform(fixture());
  assert.ok(out.report.skipped.some((s) => s.includes('OLD CLASS') && s.includes('online_class')));
  assert.ok(out.report.skipped.some((s) => s.includes('ORPHAN')));
  assert.equal(out.report.counts.legacyQuestions, 5);
  assert.equal(out.report.counts.questions, 5);
  assert.equal(out.report.counts.answerKeys, 4);
});

test('keeps old results and links them to their quiz when it still exists', () => {
  const out = transform(fixture());
  assert.equal(out.legacyResults.length, 2);
  const [asha, binu] = out.legacyResults;
  assert.equal(asha.student_name, 'Asha');
  assert.equal(asha.quiz_id, out.lessons.find((l) => l.title === 'ARTICLES 2').id);
  assert.equal(asha.taken_on, '2023-01-05');
  assert.equal(asha.time_taken_raw, '5.7');
  assert.equal(binu.quiz_id, null);
  assert.equal(binu.taken_on, null);
});

test('allPractice imports every quiz as practice', () => {
  const out = transform({ ...fixture(), allPractice: true });
  assert.ok(out.quizzes.every((q) => !q.ranked && q.allow_offline));
  assert.deepEqual(out.report.rankedQuizzes, []);
});

test('running twice gives identical ids', () => {
  assert.deepEqual(transform(fixture()), transform(fixture()));
});
