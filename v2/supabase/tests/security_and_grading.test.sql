-- Run with: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(34);

-- ---------------------------------------------------------------------------
-- Fixtures (created as the superuser, bypassing row-level security)
-- ---------------------------------------------------------------------------
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'admin@test.local', '{"full_name":"Admin"}'),
  ('00000000-0000-0000-0000-00000000000b', 'asha@test.local', '{"full_name":"Asha"}'),
  ('00000000-0000-0000-0000-00000000000c', 'binu@test.local', '{"name":"Binu"}');

update public.profiles set role = 'admin' where id = '00000000-0000-0000-0000-00000000000a';

insert into public.courses (id, title, is_free, published) values
  ('10000000-0000-0000-0000-000000000001', 'LDC', true, true),
  ('10000000-0000-0000-0000-000000000002', 'Draft course', true, false),
  ('10000000-0000-0000-0000-000000000003', 'Paid course', false, true);

insert into public.sections (id, course_id, parent_id, title) values
  ('20000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', null, 'English'),
  ('20000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000001',
   '20000000-0000-0000-0000-000000000001', 'Articles');

insert into public.lessons (id, course_id, section_id, kind, title) values
  ('30000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001',
   '20000000-0000-0000-0000-000000000002', 'quiz', 'Practice quiz'),
  ('30000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000001',
   '20000000-0000-0000-0000-000000000002', 'quiz', 'Ranked test'),
  ('30000000-0000-0000-0000-000000000003', '10000000-0000-0000-0000-000000000003',
   null, 'quiz', 'Paid quiz');

insert into public.quizzes (lesson_id, duration_seconds, ranked, allow_offline, show_answers) values
  ('30000000-0000-0000-0000-000000000001', 600, false, true, true),
  ('30000000-0000-0000-0000-000000000002', 600, true, false, false),
  ('30000000-0000-0000-0000-000000000003', null, false, true, true);

-- Four questions per quiz; option 1 is always correct.
insert into public.questions (id, quiz_id, section_label, body, position)
select
  ('4000000' || z || '-0000-0000-0000-00000000000' || n)::uuid,
  ('30000000-0000-0000-0000-00000000000' || z)::uuid,
  case when n <= 2 then 'A' else 'B' end,
  'Question ' || n,
  n
from generate_series(1, 3) z, generate_series(1, 4) n;

insert into public.options (id, question_id, body, position)
select
  ('5000000' || z || '-0000-0000-000' || n || '-00000000000' || o)::uuid,
  ('4000000' || z || '-0000-0000-0000-00000000000' || n)::uuid,
  'Option ' || o,
  o
from generate_series(1, 3) z, generate_series(1, 4) n, generate_series(1, 4) o;

insert into public.answer_keys (question_id, correct_option_id, explanation)
select
  ('4000000' || z || '-0000-0000-0000-00000000000' || n)::uuid,
  ('5000000' || z || '-0000-0000-000' || n || '-000000000001')::uuid,
  'Because'
from generate_series(1, 3) z, generate_series(1, 4) n;

-- Helpers to act as a given user.
create function pg_temp.act_as(p_user uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- Sign-up trigger
-- ---------------------------------------------------------------------------
select is(
  (select count(*)::int from public.profiles where id::text like '00000000-0000-0000-0000-00000000000_'),
  3, 'a profile is created for every new user');
select is(
  (select full_name from public.profiles where id = '00000000-0000-0000-0000-00000000000c'),
  'Binu', 'the profile name falls back to the "name" claim (Google sign-in)');

-- ---------------------------------------------------------------------------
-- Not signed in: nothing
-- ---------------------------------------------------------------------------
set local role anon;
select throws_ok('select * from public.courses', '42501', null, 'anonymous visitors cannot read courses');
select throws_ok(
  $$select public.quiz_bundle('30000000-0000-0000-0000-000000000001')$$,
  '42501', null, 'anonymous visitors cannot call quiz_bundle');
reset role;

-- ---------------------------------------------------------------------------
-- Student: reading content
-- ---------------------------------------------------------------------------
select pg_temp.act_as('00000000-0000-0000-0000-00000000000b');

-- Count only this test's courses, so the test also passes on a database that has content.
select is(
  (select count(*)::int from public.courses where id::text like '10000000-0000-0000-0000-00000000000_'),
  2, 'students see only published courses');
select is((select count(*)::int from public.profiles), 1, 'students see only their own profile');
select is(
  (select count(*)::int from public.answer_keys k join public.questions q on q.id = k.question_id
   where q.quiz_id = '30000000-0000-0000-0000-000000000001'),
  4, 'students can read answers of a practice quiz');
select is(
  (select count(*)::int from public.answer_keys k join public.questions q on q.id = k.question_id
   where q.quiz_id = '30000000-0000-0000-0000-000000000002'),
  0, 'students cannot read answers of a ranked test');
select is(
  (select count(*)::int from public.questions where quiz_id = '30000000-0000-0000-0000-000000000002'),
  4, 'students can read the questions of a ranked test');
select is(
  (select count(*)::int from public.questions where quiz_id = '30000000-0000-0000-0000-000000000003'),
  0, 'students cannot read questions of a paid course without an entitlement');
select is(
  (select count(*)::int from public.lessons where course_id = '10000000-0000-0000-0000-000000000003'),
  1, 'students can see the outline of a paid course');
select ok(
  (select bool_and(q ->> 'correct_option_id' is null)
   from jsonb_array_elements(public.quiz_bundle('30000000-0000-0000-0000-000000000002') -> 'questions') q),
  'quiz_bundle of a ranked test carries no answers');
select ok(
  (select bool_and(q ->> 'correct_option_id' is not null)
   from jsonb_array_elements(public.quiz_bundle('30000000-0000-0000-0000-000000000001') -> 'questions') q),
  'quiz_bundle of a practice quiz carries answers');

-- ---------------------------------------------------------------------------
-- Student: cannot write content, attempts or roles
-- ---------------------------------------------------------------------------
select throws_ok(
  $$insert into public.courses (title) values ('Hacked')$$,
  '42501', null, 'students cannot create courses');
update public.questions set body = 'hacked';
select is(
  (select count(*)::int from public.questions where body = 'hacked'),
  0, 'students cannot edit questions');
select throws_ok(
  $$insert into public.attempts (user_id, quiz_id, mode, client_attempt_id, started_at, score)
    values ('00000000-0000-0000-0000-00000000000b', '30000000-0000-0000-0000-000000000001',
            'practice', gen_random_uuid(), now(), 100)$$,
  '42501', null, 'students cannot insert attempts directly');
select throws_ok(
  $$update public.profiles set role = 'admin' where id = '00000000-0000-0000-0000-00000000000b'$$,
  '42501', null, 'students cannot make themselves admin');
select throws_ok(
  $$select public.admin_save_quiz('30000000-0000-0000-0000-000000000001', '{}', '[]')$$,
  '42501', null, 'students cannot call admin_save_quiz');

-- ---------------------------------------------------------------------------
-- Practice attempt: 2 correct, 1 wrong, 1 skipped => 2 - 0.33 = 1.67
-- ---------------------------------------------------------------------------
select is(
  (public.submit_attempt(
    '30000000-0000-0000-0000-000000000001',
    'aaaaaaaa-0000-0000-0000-000000000001',
    '[{"question_id":"40000001-0000-0000-0000-000000000001","option_id":"50000001-0000-0000-0001-000000000001"},
      {"question_id":"40000001-0000-0000-0000-000000000002","option_id":"50000001-0000-0000-0002-000000000001"},
      {"question_id":"40000001-0000-0000-0000-000000000003","option_id":"50000001-0000-0000-0003-000000000002"},
      {"question_id":"99999999-0000-0000-0000-000000000000","option_id":"50000001-0000-0000-0003-000000000001"}]',
    now() - interval '5 minutes', 300) ->> 'score')::numeric,
  1.67, 'practice attempt is scored with negative marking');

select results_eq(
  $$select correct_count, wrong_count, skipped_count, total_count, duration_seconds, counts_for_rank
    from public.attempts where client_attempt_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$,
  $$values (2, 1, 1, 4, 300, false)$$,
  'counts are stored and a practice attempt is not ranked');

select is(
  (public.submit_attempt(
    '30000000-0000-0000-0000-000000000001',
    'aaaaaaaa-0000-0000-0000-000000000001',
    '[]', now(), 1) ->> 'score')::numeric,
  1.67, 'submitting the same attempt again returns the first result');
select is(
  (select count(*)::int from public.attempts where quiz_id = '30000000-0000-0000-0000-000000000001'),
  1, 're-submitting does not create a second attempt');

select is(
  (select status::text from public.lesson_progress
   where lesson_id = '30000000-0000-0000-0000-000000000001'),
  'completed', 'submitting a quiz marks the lesson completed');
select results_eq(
  $$select total_lessons, completed_lessons from public.course_progress
    where course_id = '10000000-0000-0000-0000-000000000001'$$,
  $$values (2, 1)$$, 'course progress counts completed lessons');

select is(
  jsonb_array_length(public.attempt_result(
    (select id from public.attempts where client_attempt_id = 'aaaaaaaa-0000-0000-0000-000000000001')
  ) -> 'sections'),
  2, 'the result has a per-section breakdown');

-- ---------------------------------------------------------------------------
-- Ranked test
-- ---------------------------------------------------------------------------
select throws_ok(
  $$select public.submit_attempt('30000000-0000-0000-0000-000000000002',
      'aaaaaaaa-0000-0000-0000-000000000002', '[]')$$,
  '22023', null, 'a ranked test cannot be submitted without being started');

select is(
  public.start_attempt('30000000-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000002')
    ->> 'client_attempt_id',
  'aaaaaaaa-0000-0000-0000-000000000002', 'start_attempt opens a ranked attempt');
select is(
  public.start_attempt('30000000-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-00000000000f')
    ->> 'client_attempt_id',
  'aaaaaaaa-0000-0000-0000-000000000002', 'starting again resumes the open attempt');

-- All four correct.
select ok(
  not (public.submit_attempt(
    '30000000-0000-0000-0000-000000000002',
    'aaaaaaaa-0000-0000-0000-000000000002',
    '[{"question_id":"40000002-0000-0000-0000-000000000001","option_id":"50000002-0000-0000-0001-000000000001"},
      {"question_id":"40000002-0000-0000-0000-000000000002","option_id":"50000002-0000-0000-0002-000000000001"},
      {"question_id":"40000002-0000-0000-0000-000000000003","option_id":"50000002-0000-0000-0003-000000000001"},
      {"question_id":"40000002-0000-0000-0000-000000000004","option_id":"50000002-0000-0000-0004-000000000001"}]'
  ) ? 'answers'),
  'the review is withheld when the quiz hides answers');

select results_eq(
  $$select score, counts_for_rank from public.attempts
    where client_attempt_id = 'aaaaaaaa-0000-0000-0000-000000000002'$$,
  $$values (4.00::numeric, true)$$, 'the first ranked attempt counts for the leaderboard');

-- Second ranked attempt by the same student does not count.
select public.start_attempt('30000000-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000003');
select public.submit_attempt('30000000-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000003', '[]');
select is(
  (select counts_for_rank from public.attempts
   where client_attempt_id = 'aaaaaaaa-0000-0000-0000-000000000003'),
  false, 'a second ranked attempt does not count');

-- ---------------------------------------------------------------------------
-- Another student
-- ---------------------------------------------------------------------------
reset role;
select pg_temp.act_as('00000000-0000-0000-0000-00000000000c');

select is((select count(*)::int from public.attempts), 0, 'students cannot see other students'' attempts');
select results_eq(
  $$select rank, full_name, score, is_me from public.quiz_leaderboard('30000000-0000-0000-0000-000000000002')$$,
  $$values (1::bigint, 'Asha', 4.00::numeric, false)$$,
  'the leaderboard shows ranked attempts by name');

-- ---------------------------------------------------------------------------
-- Admin
-- ---------------------------------------------------------------------------
reset role;
select pg_temp.act_as('00000000-0000-0000-0000-00000000000a');

select is(
  jsonb_array_length(public.admin_save_quiz(
    '30000000-0000-0000-0000-000000000001',
    '{"duration_seconds": 900, "description": "Updated"}',
    '[{"id":"40000001-0000-0000-0000-000000000001","section_label":"A","body":"Edited question",
       "options":[{"id":"50000001-0000-0000-0001-000000000001","body":"One","is_correct":false},
                  {"id":"50000001-0000-0000-0001-000000000002","body":"Two","is_correct":true}]},
      {"section_label":"B","body":"Brand new","explanation":"New one",
       "options":[{"body":"Yes","is_correct":true},{"body":"No"}]}]'
  ) -> 'questions'),
  2, 'admin_save_quiz replaces the question list (edit one, add one, drop three)');

select * from finish();
rollback;
