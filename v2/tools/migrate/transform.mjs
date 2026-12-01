// Pure conversion from the old site's MongoDB documents to rows for the new schema.
// No network or disk access here, so it can be tested with plain fixtures.
//
// Old shapes (see the old repo: Controllers/Quiz.js, Youtube.js, Audio.js):
//   topics: { parent, child, type, on_off, duration, pdf_path, show_answers, description }
//     - `parent` is the dash-joined path of the containing folder; the root is "null".
//     - a folder is one doc with type "".
//     - a quiz / youtube / audio item is TWO docs: a listing doc {parent: P, child: NAME, type}
//       and a marker doc {parent: "P-NAME", child: "null" | "youtube" | "audio"} holding settings.
//   papers: { name: "P-NAME" uppercased, questions_and_answers_list: [{question, correct, section, options}] }
//   user_results: { name, score, correct, wrong, na, date, quiz_name, time_taken }

import { createHash } from 'node:crypto';

const NAMESPACE = 'mathspartner-legacy';
const ROOT = 'null';
const MARKER_CHILD = { quiz: 'null', youtube: 'youtube', audio: 'audio' };
export const FALLBACK_COURSE_TITLE = 'GENERAL';

/** Stable id for a legacy thing, so running the import twice updates rows instead of duplicating them. */
export function legacyId(...parts) {
  const hex = createHash('sha1').update([NAMESPACE, ...parts].join('\u0000')).digest('hex');
  const variant = ((parseInt(hex.slice(16, 18), 16) & 0x3f) | 0x80).toString(16).padStart(2, '0');
  return [
    hex.slice(0, 8),
    hex.slice(8, 12),
    '5' + hex.slice(13, 16),
    variant + hex.slice(18, 20),
    hex.slice(20, 32),
  ].join('-');
}

const joinPath = (parent, child) => (parent === ROOT ? child : `${parent}-${child}`);

/**
 * The old site stored whatever src its parser pulled from a pasted embed code, usually the
 * whole embed URL ("https://www.youtube.com/embed/<id>"). Returns the 11-character video id.
 */
export function youtubeId(value) {
  const text = String(value ?? '').trim();
  if (/^[A-Za-z0-9_-]{11}$/.test(text)) return text;
  const match = text.match(/(?:youtu\.be\/|youtube(?:-nocookie)?\.com\/(?:embed\/|shorts\/|live\/|watch\?(?:[^"\s]*&)?v=))([A-Za-z0-9_-]{11})/);
  return match ? match[1] : null;
}
const isTrue = (value) => value === true || value === 'true';
const norm = (value) => String(value ?? '').replace(/\s+/g, ' ').trim();
const byName = (a, b) => a.localeCompare(b, 'en', { numeric: true, sensitivity: 'base' });

const ENTITIES = { '&amp;': '&', '&lt;': '<', '&gt;': '>', '&quot;': '"', '&#39;': "'", '&nbsp;': ' ' };
const decodeEntities = (text) => text.replace(/&(amp|lt|gt|quot|#39|nbsp);/g, (m) => ENTITIES[m]);

/**
 * Finds which option is the correct one. The old site stored the correct option's text and
 * compared it against the option's rendered HTML, so try the exact text first and then a
 * version with HTML entities decoded and whitespace collapsed.
 * Returns { index, problem } where problem is null, 'duplicate-options' or 'no-match'.
 */
export function findCorrectOption(options, correct) {
  const passes = [
    (text) => String(text ?? ''),
    (text) => norm(text),
    (text) => norm(decodeEntities(String(text ?? ''))).toLowerCase(),
  ];
  for (const pass of passes) {
    const wanted = pass(correct);
    if (wanted === '') continue;
    const hits = options.map((o, i) => (pass(o) === wanted ? i : -1)).filter((i) => i >= 0);
    if (hits.length === 1) return { index: hits[0], problem: null };
    if (hits.length > 1) return { index: hits[0], problem: 'duplicate-options' };
  }
  return { index: -1, problem: 'no-match' };
}

/**
 * @param {{topics: object[], papers: object[], userResults?: object[], pdfFiles?: string[]}} input
 *   pdfFiles: file names found in the old public/pdf_uploads folder.
 */
export function transform({ topics, papers, userResults = [], pdfFiles = [], allPractice = false }) {
  const out = {
    courses: [], sections: [], lessons: [], quizzes: [], questions: [], options: [],
    answerKeys: [], legacyResults: [],
    files: [],        // { source: file name in pdf_uploads, dest: storage path }
    audioLinks: [],   // { lessonId, driveFileId } for the optional Drive download
    report: {
      counts: {},
      skipped: [],            // things that could not be imported at all
      unpublished: [],        // imported but hidden until someone fixes them
      warnings: [],           // imported, worth a look
      rankedQuizzes: [],      // quizzes that were "off" on the old site
      unusedPdfFiles: [],
    },
  };
  const { report } = out;

  const paperByName = new Map(papers.map((p) => [norm(p.name).toUpperCase(), p]));
  const pdfByLowerName = new Map(pdfFiles.map((f) => [f.toLowerCase(), f]));
  const usedPdfs = new Set();

  // Split marker docs from listing docs. A marker's `parent` is the full path of its item.
  const markerByPath = new Map();
  const listing = [];
  const markerChildren = new Set(Object.values(MARKER_CHILD));
  const leafPaths = new Set(
    topics.filter((t) => t.type && t.type !== 'forbidden' && !markerChildren.has(t.child))
      .map((t) => joinPath(t.parent, t.child)),
  );
  for (const t of topics) {
    const isMarker = markerChildren.has(t.child) && (leafPaths.has(t.parent) || t.type !== '');
    if (isMarker) {
      if (markerByPath.has(t.parent)) report.warnings.push(`Two settings rows for "${t.parent}"; used the first.`);
      else markerByPath.set(t.parent, t);
    } else {
      listing.push(t);
    }
  }

  const childrenOf = new Map();
  for (const t of listing) {
    if (!childrenOf.has(t.parent)) childrenOf.set(t.parent, []);
    childrenOf.get(t.parent).push(t);
  }
  for (const list of childrenOf.values()) list.sort((a, b) => byName(a.child, b.child));

  const visited = new Set();
  let fallbackCourseId = null;
  const fallbackCourse = () => {
    if (!fallbackCourseId) {
      fallbackCourseId = legacyId('course', '__general__');
      out.courses.push({
        id: fallbackCourseId, title: FALLBACK_COURSE_TITLE, description: '',
        is_free: true, published: true, position: 0,
      });
    }
    return fallbackCourseId;
  };

  const addLesson = (topic, path, courseId, sectionId, position, hidden) => {
    const kind = topic.type;
    if (!['quiz', 'youtube', 'audio'].includes(kind)) {
      report.skipped.push(`"${path}": type "${kind}" is not supported in the new app.`);
      return;
    }
    const marker = markerByPath.get(path);
    const id = legacyId('lesson', path);
    const lesson = {
      id, course_id: courseId, section_id: sectionId, kind, title: topic.child, position,
      published: !hidden, is_preview: false,
      youtube_video_id: null, file_path: null, external_url: null, body: null,
    };

    if (kind === 'youtube') {
      const raw = norm(marker?.pdf_path || topic.pdf_path);
      const videoId = youtubeId(raw);
      if (!videoId) {
        report.skipped.push(`"${path}": YouTube item has no usable video id ("${raw}").`);
        return;
      }
      lesson.youtube_video_id = videoId;
      out.lessons.push(lesson);
      return;
    }

    if (kind === 'audio') {
      const driveId = norm(marker?.pdf_path);
      if (!driveId) {
        report.skipped.push(`"${path}": audio item has no Google Drive file id.`);
        return;
      }
      lesson.external_url = `https://drive.google.com/uc?export=download&id=${encodeURIComponent(driveId)}`;
      out.lessons.push(lesson);
      out.audioLinks.push({ lessonId: id, driveFileId: driveId });
      return;
    }

    // Quiz
    const paper = paperByName.get(norm(path).toUpperCase());
    if (!paper) {
      report.skipped.push(`"${path}": quiz has no question paper.`);
      return;
    }
    if (!marker) report.warnings.push(`"${path}": quiz has no settings row; defaults used.`);

    const problems = [];
    const list = Array.isArray(paper.questions_and_answers_list) ? paper.questions_and_answers_list : [];
    list.forEach((item, index) => {
      const number = index + 1;
      const body = String(item?.question ?? '').trim();
      const options = Array.isArray(item?.options) ? item.options.map((o) => String(o ?? '')) : [];
      if (!body) {
        problems.push(`question ${number} is empty (left out)`);
        return;
      }
      if (options.length < 2) {
        problems.push(`question ${number} has fewer than two options (left out)`);
        return;
      }
      const questionId = legacyId('question', path, String(index));
      out.questions.push({
        id: questionId, quiz_id: id, section_label: norm(item.section), body,
        image_path: null, position: number,
      });
      const optionIds = options.map((text, o) => {
        const optionId = legacyId('option', path, String(index), String(o));
        out.options.push({ id: optionId, question_id: questionId, body: text.trim(), position: o + 1 });
        return optionId;
      });
      const match = findCorrectOption(options, item.correct);
      if (match.problem === 'no-match') {
        problems.push(`question ${number}: the stored correct answer matches none of the options`);
        return;
      }
      if (match.problem === 'duplicate-options') {
        report.warnings.push(`"${path}" question ${number}: two options have the same text as the correct answer; used the first.`);
      }
      out.answerKeys.push({ question_id: questionId, correct_option_id: optionIds[match.index], explanation: '' });
    });

    if (problems.length > 0) {
      lesson.published = false;
      report.unpublished.push({ path, problems });
    }

    // On the old site "off" meant: no practice mode, only the named test that fed the results table.
    // With allPractice every quiz becomes a practice quiz; the admin can switch any to ranked later.
    const ranked = !allPractice && marker ? marker.on_off !== '' && !isTrue(marker.on_off) : false;
    if (ranked) report.rankedQuizzes.push(path);

    // Solution PDF: use the stored path, or fall back to a file named after the quiz, because
    // editing a quiz on the old site cleared the stored path and left the file behind.
    let pdfName = null;
    const stored = norm(marker?.pdf_path).split('/').pop();
    for (const candidate of [stored, `${path}.pdf`, `${path.toUpperCase()}.pdf`]) {
      if (candidate && pdfByLowerName.has(candidate.toLowerCase())) {
        pdfName = pdfByLowerName.get(candidate.toLowerCase());
        break;
      }
    }
    if (stored && !pdfName) report.warnings.push(`"${path}": solution PDF "${stored}" was not found in pdf_uploads.`);
    if (!stored && pdfName) report.warnings.push(`"${path}": re-linked solution PDF "${pdfName}" that the old site had lost track of.`);
    let solutionPath = null;
    if (pdfName) {
      solutionPath = `lessons/${id}/solution.pdf`;
      out.files.push({ source: pdfName, dest: solutionPath });
      usedPdfs.add(pdfName);
    }

    const seconds = Number(marker?.duration);
    out.lessons.push(lesson);
    out.quizzes.push({
      lesson_id: id,
      duration_seconds: Number.isFinite(seconds) && seconds > 0 ? Math.round(seconds) : null,
      negative_mark: 0.33,
      ranked,
      allow_offline: !ranked,
      show_answers: marker ? marker.show_answers === '' || isTrue(marker.show_answers) : true,
      description: String(marker?.description ?? ''),
      solution_pdf_path: solutionPath,
    });
  };

  const walk = (parentPath, courseId, sectionId, hidden) => {
    (childrenOf.get(parentPath) ?? []).forEach((topic, index) => {
      const path = joinPath(parentPath, topic.child);
      if (visited.has(path)) {
        report.warnings.push(`"${path}" appears more than once; used the first.`);
        return;
      }
      visited.add(path);
      // "forbidden" kept a folder out of the old quiz listing. At the top level it was used for
      // YOUTUBE, which the old site still showed through its own menu link, so keep those visible.
      const isHidden = hidden || (topic.type === 'forbidden' && parentPath !== ROOT);

      if (topic.type === '' || topic.type === 'forbidden' || topic.type == null) {
        if (parentPath === ROOT) {
          const id = legacyId('course', path);
          out.courses.push({
            id, title: topic.child, description: '', is_free: true, published: !isHidden, position: index + 1,
          });
          walk(path, id, null, isHidden);
        } else {
          const id = legacyId('section', path);
          out.sections.push({ id, course_id: courseId, parent_id: sectionId, title: topic.child, position: index + 1 });
          walk(path, courseId, id, isHidden);
        }
      } else {
        // An item sitting directly on the old home page has no course; give it one.
        addLesson(topic, path, courseId ?? fallbackCourse(), sectionId, index + 1, isHidden);
      }
    });
  };
  walk(ROOT, null, null, false);

  for (const t of listing) {
    if (!visited.has(joinPath(t.parent, t.child))) {
      report.skipped.push(`"${joinPath(t.parent, t.child)}": its parent folder "${t.parent}" does not exist.`);
    }
  }

  // Old results name their quiz by its full path, the same key the papers used.
  const quizIds = new Set(out.quizzes.map((q) => q.lesson_id));
  const lessonIdByPaperName = new Map();
  for (const path of visited) {
    const id = legacyId('lesson', path);
    if (quizIds.has(id)) lessonIdByPaperName.set(norm(path).toUpperCase(), id);
  }

  userResults.forEach((r, index) => {
    const name = norm(r.name);
    const quizName = norm(r.quiz_name);
    if (!name || !quizName) return;
    const toInt = (v) => (Number.isFinite(Number(v)) ? Math.round(Number(v)) : null);
    out.legacyResults.push({
      id: legacyId('result', String(r._id?.$oid ?? r._id ?? index)),
      student_name: name,
      quiz_name: quizName,
      quiz_id: lessonIdByPaperName.get(quizName.toUpperCase()) ?? null,
      score: Number.isFinite(Number(r.score)) ? Number(r.score) : null,
      correct_count: toInt(r.correct),
      wrong_count: toInt(r.wrong),
      skipped_count: toInt(r.na),
      taken_on: /^\d{4}-\d{2}-\d{2}$/.test(String(r.date)) ? r.date : null,
      time_taken_raw: r.time_taken == null ? null : String(r.time_taken),
    });
  });

  report.unusedPdfFiles = pdfFiles.filter((f) => !usedPdfs.has(f)).sort(byName);
  report.counts = {
    legacyTopicDocs: topics.length,
    legacyPapers: papers.length,
    legacyQuestions: papers.reduce((n, p) => n + (p.questions_and_answers_list?.length ?? 0), 0),
    courses: out.courses.length,
    sections: out.sections.length,
    lessons: out.lessons.length,
    quizzes: out.quizzes.length,
    youtube: out.lessons.filter((l) => l.kind === 'youtube').length,
    audio: out.lessons.filter((l) => l.kind === 'audio').length,
    questions: out.questions.length,
    answerKeys: out.answerKeys.length,
    solutionPdfs: out.files.length,
    legacyResults: out.legacyResults.length,
  };
  return out;
}
