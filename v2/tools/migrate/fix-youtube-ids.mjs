#!/usr/bin/env node
// One-off repair: lessons imported before the importer learned to extract YouTube ids hold the
// whole embed URL ("https://www.youtube.com/embed/<id>"). Rewrites them to the bare id.
// Reads SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY from tools/migrate/.env unless already set.
// Dry run by default; add --apply to write.
import { existsSync } from 'node:fs';
import { createClient } from '@supabase/supabase-js';
import { youtubeId } from './transform.mjs';

const envFile = new URL('./.env', import.meta.url);
if (existsSync(envFile) && !process.env.SUPABASE_URL) process.loadEnvFile(envFile);
const { SUPABASE_URL: url, SUPABASE_SERVICE_ROLE_KEY: key } = process.env;
if (!url || !key) throw new Error('SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are needed');
const apply = process.argv.includes('--apply');

const supabase = createClient(url, key, { auth: { persistSession: false } });
const { data, error } = await supabase.from('lessons').select('id, title, youtube_video_id').eq('kind', 'youtube');
if (error) throw error;

let fixed = 0;
const unusable = [];
for (const lesson of data) {
  const id = youtubeId(lesson.youtube_video_id);
  if (!id) { unusable.push(`${lesson.title}: ${lesson.youtube_video_id}`); continue; }
  if (id === lesson.youtube_video_id) continue;
  fixed += 1;
  if (apply) {
    const { error: e } = await supabase.from('lessons').update({ youtube_video_id: id }).eq('id', lesson.id);
    if (e) throw e;
  }
}
console.log(`${url}: ${data.length} video lessons, ${fixed} ${apply ? 'fixed' : 'would be fixed'}, ${unusable.length} unusable`);
for (const u of unusable) console.log(`  unusable: ${u}`);
