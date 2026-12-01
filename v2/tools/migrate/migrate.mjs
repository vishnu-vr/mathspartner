#!/usr/bin/env node
// One-off import of the old mathspartner.com data into Supabase.
//
//   Dry run (default, writes nothing):
//     node migrate.mjs --mongo "mongodb://..." --pdf-dir /path/to/pdf_uploads
//   From exported files instead of a live database
//   (mongoexport --jsonArray, one file per collection: topics.json, papers.json, user_results.json):
//     node migrate.mjs --json-dir ./export --pdf-dir /path/to/pdf_uploads
//   Really import (SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY in tools/migrate/.env):
//     node migrate.mjs ... --apply
//
// Options: --db <name> (default mathspartner), --report <file> (default migration-report.json),
//          --all-practice (import every quiz as a practice quiz, ignoring the old on/off switch),
//          --fetch-audio (copy Google Drive audio into Supabase Storage; needs --apply)
//
// Rows get ids derived from their old path, so running --apply again updates the same rows.
// It also overwrites edits made to those rows in the new admin panel: run it for the cutover,
// not afterwards.

import { existsSync } from 'node:fs';
import { readFile, readdir, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { parseArgs } from 'node:util';
import { transform } from './transform.mjs';

// Settings come from tools/migrate/.env (git-ignored) unless already set in the shell.
const envFile = new URL('./.env', import.meta.url);
if (existsSync(envFile) && !process.env.SUPABASE_URL) process.loadEnvFile(envFile);

const { values: args } = parseArgs({
  options: {
    mongo: { type: 'string' },
    db: { type: 'string', default: 'mathspartner' },
    'json-dir': { type: 'string' },
    'pdf-dir': { type: 'string' },
    report: { type: 'string', default: 'migration-report.json' },
    apply: { type: 'boolean', default: false },
    'fetch-audio': { type: 'boolean', default: false },
    'all-practice': { type: 'boolean', default: false },
  },
});

function fail(message) {
  console.error(`Error: ${message}`);
  process.exit(1);
}

async function loadLegacy() {
  if (args['json-dir']) {
    const read = async (name, required) => {
      try {
        const data = JSON.parse(await readFile(path.join(args['json-dir'], name), 'utf8'));
        if (!Array.isArray(data)) fail(`${name} must contain a JSON array (use mongoexport --jsonArray).`);
        return data;
      } catch (error) {
        if (error.code === 'ENOENT' && !required) return [];
        throw error;
      }
    };
    return {
      topics: await read('topics.json', true),
      papers: await read('papers.json', true),
      userResults: await read('user_results.json', false),
    };
  }
  if (args.mongo) {
    const { MongoClient } = await import('mongodb');
    const client = new MongoClient(args.mongo);
    try {
      await client.connect();
      const db = client.db(args.db);
      const all = (name) => db.collection(name).find({}).toArray();
      return { topics: await all('topics'), papers: await all('papers'), userResults: await all('user_results') };
    } finally {
      await client.close();
    }
  }
  fail('give either --mongo <connection string> or --json-dir <folder>.');
}

async function listPdfs() {
  if (!args['pdf-dir']) return [];
  const entries = await readdir(args['pdf-dir'], { withFileTypes: true });
  return entries.filter((e) => e.isFile() && e.name.toLowerCase().endsWith('.pdf')).map((e) => e.name);
}

function printReport(report) {
  console.log('\nCounts');
  console.table(report.counts);
  const section = (title, items, format = (x) => x) => {
    if (items.length === 0) return;
    console.log(`\n${title} (${items.length})`);
    for (const item of items.slice(0, 20)) console.log(`  - ${format(item)}`);
    if (items.length > 20) console.log(`  ... and ${items.length - 20} more (see the report file)`);
  };
  section('Not imported', report.skipped);
  section('Imported but hidden until fixed', report.unpublished, (u) => `"${u.path}": ${u.problems.join('; ')}`);
  section('Quizzes that become ranked, online-only tests (they were "off" on the old site)', report.rankedQuizzes);
  section('Warnings', report.warnings);
  section('PDF files not linked to any quiz', report.unusedPdfFiles);
}

async function upsertAll(supabase, table, rows, onConflict) {
  const size = 500;
  for (let i = 0; i < rows.length; i += size) {
    const { error } = await supabase.from(table).upsert(rows.slice(i, i + size), { onConflict });
    if (error) throw new Error(`${table}: ${error.message}`);
  }
  console.log(`  ${table}: ${rows.length}`);
}

function parentsFirst(sections) {
  const byId = new Map(sections.map((s) => [s.id, s]));
  const depth = (s) => (s.parent_id && byId.has(s.parent_id) ? 1 + depth(byId.get(s.parent_id)) : 0);
  return [...sections].sort((a, b) => depth(a) - depth(b));
}

async function apply(out) {
  const url = process.env.SUPABASE_URL;
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!url || !key) fail('--apply needs SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY: put them in tools/migrate/.env.');
  if (out.files.length > 0 && !args['pdf-dir']) fail('--pdf-dir is required to upload PDFs.');

  const { createClient } = await import('@supabase/supabase-js');
  const supabase = createClient(url, key, { auth: { persistSession: false } });

  console.log('\nWriting rows');
  await upsertAll(supabase, 'courses', out.courses, 'id');
  await upsertAll(supabase, 'sections', parentsFirst(out.sections), 'id');
  await upsertAll(supabase, 'lessons', out.lessons, 'id');
  await upsertAll(supabase, 'quizzes', out.quizzes, 'lesson_id');
  await upsertAll(supabase, 'questions', out.questions, 'id');
  await upsertAll(supabase, 'options', out.options, 'id');
  await upsertAll(supabase, 'answer_keys', out.answerKeys, 'question_id');
  await upsertAll(supabase, 'legacy_results', out.legacyResults, 'id');

  console.log('\nUploading PDFs');
  const failures = [];
  let uploaded = 0;
  for (const file of out.files) {
    const body = await readFile(path.join(args['pdf-dir'], file.source));
    const { error } = await supabase.storage.from('content')
      .upload(file.dest, body, { contentType: 'application/pdf', upsert: true });
    if (error) failures.push(`${file.source}: ${error.message}`);
    else uploaded += 1;
  }
  console.log(`  uploaded ${uploaded} of ${out.files.length}`);

  if (args['fetch-audio']) {
    console.log('\nCopying audio from Google Drive');
    let copied = 0;
    for (const { lessonId, driveFileId } of out.audioLinks) {
      try {
        const response = await fetch(`https://drive.google.com/uc?export=download&id=${encodeURIComponent(driveFileId)}`);
        const type = response.headers.get('content-type') ?? '';
        // Drive answers with an HTML page when the file is private, missing or too large to scan.
        if (!response.ok || type.startsWith('text/html')) throw new Error(`Drive did not return the file (${response.status} ${type})`);
        const extension = type.includes('mp4') ? 'm4a' : type.includes('wav') ? 'wav' : type.includes('ogg') ? 'ogg' : 'mp3';
        const dest = `lessons/${lessonId}/audio.${extension}`;
        const { error } = await supabase.storage.from('content')
          .upload(dest, Buffer.from(await response.arrayBuffer()), { contentType: type || 'audio/mpeg', upsert: true });
        if (error) throw new Error(error.message);
        const { error: updateError } = await supabase.from('lessons')
          .update({ file_path: dest, external_url: null }).eq('id', lessonId);
        if (updateError) throw new Error(updateError.message);
        copied += 1;
      } catch (error) {
        failures.push(`audio ${driveFileId}: ${error.message} (the lesson keeps its Drive link)`);
      }
    }
    console.log(`  copied ${copied} of ${out.audioLinks.length}`);
  }

  if (failures.length > 0) {
    console.log(`\nFile problems (${failures.length})`);
    for (const f of failures) console.log(`  - ${f}`);
  }
  return failures;
}

const legacy = await loadLegacy();
const pdfFiles = await listPdfs();
const out = transform({ ...legacy, pdfFiles, allPractice: args['all-practice'] });
printReport(out.report);

let fileFailures = [];
if (args.apply) {
  fileFailures = await apply(out);
} else {
  console.log('\nDry run: nothing was written. Add --apply to import.');
}

await writeFile(args.report, JSON.stringify({ ...out.report, fileFailures }, null, 2));
console.log(`\nFull report: ${path.resolve(args.report)}`);
if (fileFailures.length > 0) process.exitCode = 2;
