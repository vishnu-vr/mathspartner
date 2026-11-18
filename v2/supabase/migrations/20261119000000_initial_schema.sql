-- Maths Partner: initial schema, row-level security and trusted functions.
--
-- Security model in one paragraph:
--   * Everyone must be signed in; the `anon` role gets nothing.
--   * Students read published content. Correct answers live in `answer_keys`, which
--     students can read only for practice (non-ranked) quizzes.
--   * Students never write attempts directly. `submit_attempt` grades on the server
--     from the submitted option ids, for practice and ranked attempts alike.
--   * Admins (profiles.role = 'admin') can read and write all content.

-- ---------------------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------------------
create type public.user_role as enum ('student', 'admin');
create type public.lesson_kind as enum ('quiz', 'pdf', 'youtube', 'audio', 'note');
create type public.attempt_mode as enum ('practice', 'ranked');
create type public.progress_status as enum ('in_progress', 'completed');

-- ---------------------------------------------------------------------------
-- Generic helpers
-- ---------------------------------------------------------------------------
create function public.set_updated_at() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- Returns null instead of raising when the text is not a uuid (used by storage policies).
create function public.try_uuid(p_text text) returns uuid
language plpgsql immutable
set search_path = ''
as $$
begin
  return p_text::uuid;
exception when others then
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- Profiles
-- ---------------------------------------------------------------------------
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  full_name text not null default '',
  role public.user_role not null default 'student',
  target_exam text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger profiles_set_updated_at before update on public.profiles
  for each row execute function public.set_updated_at();

create function public.handle_new_user() returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, full_name)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name', '')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

create function public.is_admin() returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.role = 'admin'
  );
$$;

-- ---------------------------------------------------------------------------
-- Content tree: courses -> sections (any depth) -> lessons
-- ---------------------------------------------------------------------------
create table public.courses (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) > 0),
  description text not null default '',
  is_free boolean not null default true,
  published boolean not null default false,
  position integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger courses_set_updated_at before update on public.courses
  for each row execute function public.set_updated_at();

create table public.sections (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references public.courses (id) on delete cascade,
  parent_id uuid,
  title text not null check (length(trim(title)) > 0),
  position integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, course_id),
  -- A child section always belongs to its parent's course. Moving a subtree to another
  -- course is one update on its root; course_id cascades down.
  foreign key (parent_id, course_id) references public.sections (id, course_id)
    on update cascade on delete cascade,
  check (parent_id is null or parent_id <> id)
);

create index sections_course_parent_idx on public.sections (course_id, parent_id, position);

create trigger sections_set_updated_at before update on public.sections
  for each row execute function public.set_updated_at();

create function public.sections_prevent_cycle() returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_cursor uuid := new.parent_id;
  v_depth integer := 0;
begin
  while v_cursor is not null loop
    if v_cursor = new.id then
      raise exception 'a section cannot be moved inside itself' using errcode = '23514';
    end if;
    v_depth := v_depth + 1;
    if v_depth > 64 then
      raise exception 'section tree is too deep' using errcode = '23514';
    end if;
    select s.parent_id into v_cursor from public.sections s where s.id = v_cursor;
  end loop;
  return new;
end;
$$;

create trigger sections_prevent_cycle before update of parent_id on public.sections
  for each row when (new.parent_id is not null)
  execute function public.sections_prevent_cycle();

create table public.lessons (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references public.courses (id) on delete cascade,
  section_id uuid,
  kind public.lesson_kind not null,
  title text not null check (length(trim(title)) > 0),
  position integer not null default 0,
  published boolean not null default true,
  is_preview boolean not null default false,   -- readable without an entitlement in a paid course
  youtube_video_id text,                       -- kind = youtube
  file_path text,                              -- kind = pdf / audio: object path in the `content` bucket
  external_url text,                           -- kind = audio: a link, when the file is hosted elsewhere
  body text,                                   -- kind = note: markdown
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (section_id, course_id) references public.sections (id, course_id)
    on update cascade on delete cascade,
  check (kind <> 'youtube' or youtube_video_id is not null)
);

create index lessons_course_section_idx on public.lessons (course_id, section_id, position);

create trigger lessons_set_updated_at before update on public.lessons
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Quizzes
-- ---------------------------------------------------------------------------
create table public.quizzes (
  lesson_id uuid primary key references public.lessons (id) on delete cascade,
  duration_seconds integer check (duration_seconds is null or duration_seconds > 0),
  negative_mark numeric(4, 2) not null default 0.33 check (negative_mark >= 0),
  ranked boolean not null default false,        -- online only, graded on the server, on the leaderboard
  allow_offline boolean not null default true,  -- downloadable with answers
  show_answers boolean not null default true,   -- show the per-question review after submitting
  description text not null default '',
  solution_pdf_path text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),   -- bumped whenever questions change; the app uses it to refresh downloads
  check (not (ranked and allow_offline))
);

create trigger quizzes_set_updated_at before update on public.quizzes
  for each row execute function public.set_updated_at();

create table public.questions (
  id uuid primary key default gen_random_uuid(),
  quiz_id uuid not null references public.quizzes (lesson_id) on delete cascade,
  section_label text not null default '',
  body text not null check (length(trim(body)) > 0),
  image_path text,
  position integer not null default 0
);

create index questions_quiz_idx on public.questions (quiz_id, position);

create table public.options (
  id uuid primary key default gen_random_uuid(),
  question_id uuid not null references public.questions (id) on delete cascade,
  body text not null,
  position integer not null default 0,
  unique (id, question_id)
);

create index options_question_idx on public.options (question_id, position);

-- Kept apart from `options` so row-level security can hide answers without column tricks.
create table public.answer_keys (
  question_id uuid primary key references public.questions (id) on delete cascade,
  correct_option_id uuid not null,
  explanation text not null default '',
  foreign key (correct_option_id, question_id) references public.options (id, question_id)
    on delete cascade
);

-- ---------------------------------------------------------------------------
-- Student activity
-- ---------------------------------------------------------------------------
create table public.attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  quiz_id uuid not null references public.quizzes (lesson_id) on delete cascade,
  mode public.attempt_mode not null,
  client_attempt_id uuid not null,              -- generated on the device; makes re-sync safe
  started_at timestamptz not null,
  submitted_at timestamptz,
  duration_seconds integer check (duration_seconds is null or duration_seconds >= 0),
  score numeric(8, 2),
  correct_count integer,
  wrong_count integer,
  skipped_count integer,
  total_count integer,
  counts_for_rank boolean not null default false,
  created_at timestamptz not null default now(),
  unique (user_id, client_attempt_id)
);

create index attempts_user_idx on public.attempts (user_id, submitted_at desc);
create index attempts_rank_idx on public.attempts (quiz_id, score desc, duration_seconds)
  where counts_for_rank;

create table public.attempt_answers (
  attempt_id uuid not null references public.attempts (id) on delete cascade,
  question_id uuid not null references public.questions (id) on delete cascade,
  option_id uuid references public.options (id) on delete set null,   -- null = not answered
  is_correct boolean,                                                  -- null = not answered
  primary key (attempt_id, question_id)
);

create table public.lesson_progress (
  user_id uuid not null references public.profiles (id) on delete cascade,
  lesson_id uuid not null references public.lessons (id) on delete cascade,
  status public.progress_status not null default 'in_progress',
  completed_at timestamptz,
  updated_at timestamptz not null default now(),
  primary key (user_id, lesson_id)
);

create trigger lesson_progress_set_updated_at before update on public.lesson_progress
  for each row execute function public.set_updated_at();

create table public.enrollments (
  user_id uuid not null references public.profiles (id) on delete cascade,
  course_id uuid not null references public.courses (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, course_id)
);

-- Empty at launch. Paid access later = a payment handler inserting rows here.
create table public.entitlements (
  user_id uuid not null references public.profiles (id) on delete cascade,
  course_id uuid not null references public.courses (id) on delete cascade,
  source text not null default 'manual',
  granted_at timestamptz not null default now(),
  expires_at timestamptz,
  primary key (user_id, course_id)
);

create table public.announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) > 0),
  body text not null default '',
  course_id uuid references public.courses (id) on delete cascade,   -- null = everyone
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  sent_at timestamptz                                                -- set once the push has gone out
);

-- Results imported from the old site, where students only typed a name.
create table public.legacy_results (
  id uuid primary key default gen_random_uuid(),
  student_name text not null,
  quiz_name text not null,
  quiz_id uuid references public.quizzes (lesson_id) on delete set null,
  score numeric(8, 2),
  correct_count integer,
  wrong_count integer,
  skipped_count integer,
  taken_on date,
  time_taken_raw text
);

-- ---------------------------------------------------------------------------
-- Access helpers
-- ---------------------------------------------------------------------------
create function public.can_access_course(p_course_id uuid) returns boolean
language sql stable security definer
set search_path = ''
as $$
  select public.is_admin() or exists (
    select 1
    from public.courses c
    where c.id = p_course_id
      and c.published
      and (
        c.is_free
        or exists (
          select 1 from public.entitlements e
          where e.course_id = c.id
            and e.user_id = (select auth.uid())
            and (e.expires_at is null or e.expires_at > now())
        )
      )
  );
$$;

create function public.can_access_lesson(p_lesson_id uuid) returns boolean
language sql stable security definer
set search_path = ''
as $$
  select public.is_admin() or exists (
    select 1
    from public.lessons l
    join public.courses c on c.id = l.course_id
    where l.id = p_lesson_id
      and l.published
      and c.published
      and (l.is_preview or public.can_access_course(c.id))
  );
$$;

-- ---------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.courses enable row level security;
alter table public.sections enable row level security;
alter table public.lessons enable row level security;
alter table public.quizzes enable row level security;
alter table public.questions enable row level security;
alter table public.options enable row level security;
alter table public.answer_keys enable row level security;
alter table public.attempts enable row level security;
alter table public.attempt_answers enable row level security;
alter table public.lesson_progress enable row level security;
alter table public.enrollments enable row level security;
alter table public.entitlements enable row level security;
alter table public.announcements enable row level security;
alter table public.legacy_results enable row level security;

-- Explicit grants, so behaviour does not depend on the project's default privileges.
revoke all on all tables in schema public from anon, authenticated;
revoke all on all functions in schema public from public, anon, authenticated;

grant usage on schema public to authenticated, service_role;
grant all on all tables in schema public to service_role;
grant execute on all functions in schema public to service_role;

-- profiles: read your own (admins read all); change only your name and target exam.
grant select on public.profiles to authenticated;
grant update (full_name, target_exam) on public.profiles to authenticated;
create policy profiles_select on public.profiles for select to authenticated
  using (id = (select auth.uid()) or public.is_admin());
create policy profiles_update_own on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- Content: students read what is published; admins do everything.
grant select, insert, update, delete on
  public.courses, public.sections, public.lessons, public.quizzes,
  public.questions, public.options, public.answer_keys, public.announcements
  to authenticated;

create policy courses_select on public.courses for select to authenticated
  using (published or public.is_admin());
create policy courses_admin_write on public.courses for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy sections_select on public.sections for select to authenticated
  using (
    public.is_admin()
    or exists (select 1 from public.courses c where c.id = course_id and c.published)
  );
create policy sections_admin_write on public.sections for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- Lesson titles are visible for any published course (so a paid course can show its outline);
-- the content behind them is gated by can_access_lesson.
create policy lessons_select on public.lessons for select to authenticated
  using (
    public.is_admin()
    or (published and exists (select 1 from public.courses c where c.id = course_id and c.published))
  );
create policy lessons_admin_write on public.lessons for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy quizzes_select on public.quizzes for select to authenticated
  using (public.can_access_lesson(lesson_id));
create policy quizzes_admin_write on public.quizzes for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy questions_select on public.questions for select to authenticated
  using (public.can_access_lesson(quiz_id));
create policy questions_admin_write on public.questions for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy options_select on public.options for select to authenticated
  using (
    exists (
      select 1 from public.questions q
      where q.id = question_id and public.can_access_lesson(q.quiz_id)
    )
  );
create policy options_admin_write on public.options for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- Answers: admins always; students only for practice quizzes they can open.
create policy answer_keys_select on public.answer_keys for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1
      from public.questions q
      join public.quizzes z on z.lesson_id = q.quiz_id
      where q.id = question_id
        and not z.ranked
        and public.can_access_lesson(z.lesson_id)
    )
  );
create policy answer_keys_admin_write on public.answer_keys for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy announcements_select on public.announcements for select to authenticated
  using (true);
create policy announcements_admin_write on public.announcements for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- Attempts: read-only for their owner. Rows are written only by the functions below.
grant select on public.attempts to authenticated;
create policy attempts_select on public.attempts for select to authenticated
  using (user_id = (select auth.uid()) or public.is_admin());

-- attempt_answers: no direct access for students (it would reveal answers when a quiz hides
-- them). Read through attempt_result(). Admins may read for support.
grant select on public.attempt_answers to authenticated;
create policy attempt_answers_admin_select on public.attempt_answers for select to authenticated
  using (public.is_admin());

grant select, insert, update, delete on public.lesson_progress to authenticated;
create policy lesson_progress_own on public.lesson_progress for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()) and public.can_access_lesson(lesson_id));
create policy lesson_progress_admin_select on public.lesson_progress for select to authenticated
  using (public.is_admin());

grant select, insert, delete on public.enrollments to authenticated;
create policy enrollments_own on public.enrollments for all to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.courses c where c.id = course_id and c.published)
  );
create policy enrollments_admin_select on public.enrollments for select to authenticated
  using (public.is_admin());

grant select, insert, update, delete on public.entitlements to authenticated;
create policy entitlements_select on public.entitlements for select to authenticated
  using (user_id = (select auth.uid()) or public.is_admin());
create policy entitlements_admin_write on public.entitlements for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

grant select, delete on public.legacy_results to authenticated;
create policy legacy_results_admin on public.legacy_results for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- ---------------------------------------------------------------------------
-- Course progress (per signed-in user)
-- ---------------------------------------------------------------------------
create view public.course_progress with (security_invoker = true) as
select
  c.id as course_id,
  count(l.id)::integer as total_lessons,
  (count(lp.lesson_id) filter (where lp.status = 'completed'))::integer as completed_lessons
from public.courses c
left join public.lessons l on l.course_id = c.id and l.published
left join public.lesson_progress lp
  on lp.lesson_id = l.id and lp.user_id = (select auth.uid())
group by c.id;

grant select on public.course_progress to authenticated;

-- ---------------------------------------------------------------------------
-- quiz_bundle: one JSON document with everything needed to play a quiz.
-- Runs with the caller's rights, so correct answers and explanations are present only
-- when row-level security lets the caller read them (practice quizzes, or admins).
-- Used both for playing online and for "download for offline".
-- ---------------------------------------------------------------------------
create function public.quiz_bundle(p_quiz_id uuid) returns jsonb
language sql stable
set search_path = ''
as $$
  select jsonb_build_object(
    'quiz_id', z.lesson_id,
    'title', l.title,
    'duration_seconds', z.duration_seconds,
    'negative_mark', z.negative_mark,
    'ranked', z.ranked,
    'allow_offline', z.allow_offline,
    'show_answers', z.show_answers,
    'description', z.description,
    'solution_pdf_path', z.solution_pdf_path,
    'updated_at', z.updated_at,
    'questions', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', q.id,
          'section_label', q.section_label,
          'body', q.body,
          'image_path', q.image_path,
          'correct_option_id', k.correct_option_id,
          'explanation', k.explanation,
          'options', coalesce((
            select jsonb_agg(jsonb_build_object('id', o.id, 'body', o.body) order by o.position, o.id)
            from public.options o
            where o.question_id = q.id
          ), '[]'::jsonb)
        )
        order by q.position, q.id
      )
      from public.questions q
      left join public.answer_keys k on k.question_id = q.id
      where q.quiz_id = z.lesson_id
    ), '[]'::jsonb)
  )
  from public.quizzes z
  join public.lessons l on l.id = z.lesson_id
  where z.lesson_id = p_quiz_id;
$$;

-- ---------------------------------------------------------------------------
-- attempt_result: summary of a submitted attempt, with the per-question review when the
-- quiz allows it. Only the attempt's owner (or an admin) may call it.
-- ---------------------------------------------------------------------------
create function public.attempt_result(p_attempt_id uuid) returns jsonb
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_attempt public.attempts;
  v_quiz public.quizzes;
  v_result jsonb;
begin
  select a.* into v_attempt from public.attempts a where a.id = p_attempt_id;
  if not found
     or (v_attempt.user_id is distinct from (select auth.uid()) and not public.is_admin()) then
    raise exception 'attempt not found' using errcode = 'P0002';
  end if;

  select z.* into v_quiz from public.quizzes z where z.lesson_id = v_attempt.quiz_id;

  v_result := jsonb_build_object(
    'attempt_id', v_attempt.id,
    'client_attempt_id', v_attempt.client_attempt_id,
    'quiz_id', v_attempt.quiz_id,
    'mode', v_attempt.mode,
    'started_at', v_attempt.started_at,
    'submitted_at', v_attempt.submitted_at,
    'duration_seconds', v_attempt.duration_seconds,
    'score', v_attempt.score,
    'correct_count', v_attempt.correct_count,
    'wrong_count', v_attempt.wrong_count,
    'skipped_count', v_attempt.skipped_count,
    'total_count', v_attempt.total_count,
    'counts_for_rank', v_attempt.counts_for_rank,
    'show_answers', v_quiz.show_answers
  );

  if v_attempt.submitted_at is null then
    return v_result;
  end if;

  v_result := v_result || jsonb_build_object(
    'sections', coalesce((
      select jsonb_agg(s order by s ->> 'section_label')
      from (
        select jsonb_build_object(
          'section_label', q.section_label,
          'correct_count', count(*) filter (where aa.is_correct),
          'wrong_count', count(*) filter (where aa.is_correct = false),
          'skipped_count', count(*) filter (where aa.is_correct is null),
          'score', round(
            count(*) filter (where aa.is_correct)
            - count(*) filter (where aa.is_correct = false) * v_quiz.negative_mark, 2)
        ) as s
        from public.attempt_answers aa
        join public.questions q on q.id = aa.question_id
        where aa.attempt_id = v_attempt.id
        group by q.section_label
      ) grouped
    ), '[]'::jsonb)
  );

  if v_quiz.show_answers or public.is_admin() then
    v_result := v_result || jsonb_build_object(
      'answers', coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'question_id', aa.question_id,
            'selected_option_id', aa.option_id,
            'is_correct', aa.is_correct,
            'correct_option_id', k.correct_option_id,
            'explanation', k.explanation
          )
          order by q.position, q.id
        )
        from public.attempt_answers aa
        join public.questions q on q.id = aa.question_id
        left join public.answer_keys k on k.question_id = aa.question_id
        where aa.attempt_id = v_attempt.id
      ), '[]'::jsonb)
    );
  end if;

  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- start_attempt: required before a ranked test, so the server owns the clock.
-- Calling it again while an attempt is still open returns that attempt (resume).
-- ---------------------------------------------------------------------------
create function public.start_attempt(p_quiz_id uuid, p_client_attempt_id uuid) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v_user uuid := (select auth.uid());
  v_quiz public.quizzes;
  v_attempt public.attempts;
begin
  if v_user is null then
    raise exception 'not signed in' using errcode = '28000';
  end if;
  if p_client_attempt_id is null then
    raise exception 'client_attempt_id is required' using errcode = '22023';
  end if;

  select z.* into v_quiz from public.quizzes z where z.lesson_id = p_quiz_id;
  if not found or not public.can_access_lesson(p_quiz_id) then
    raise exception 'quiz not found' using errcode = 'P0002';
  end if;
  if not v_quiz.ranked then
    raise exception 'only ranked tests are started on the server' using errcode = '22023';
  end if;

  select a.* into v_attempt
  from public.attempts a
  where a.user_id = v_user and a.quiz_id = p_quiz_id and a.submitted_at is null
  order by a.started_at desc
  limit 1;

  if not found then
    insert into public.attempts (user_id, quiz_id, mode, client_attempt_id, started_at)
    values (v_user, p_quiz_id, 'ranked', p_client_attempt_id, now())
    on conflict (user_id, client_attempt_id) do nothing
    returning * into v_attempt;

    if v_attempt.id is null then
      -- Same client id sent twice: return what is already there.
      select a.* into v_attempt
      from public.attempts a
      where a.user_id = v_user and a.client_attempt_id = p_client_attempt_id;
    end if;
  end if;

  return jsonb_build_object(
    'attempt_id', v_attempt.id,
    'client_attempt_id', v_attempt.client_attempt_id,
    'started_at', v_attempt.started_at,
    'submitted_at', v_attempt.submitted_at,
    'server_now', now(),
    'duration_seconds', v_quiz.duration_seconds
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- submit_attempt: grades on the server and stores the attempt.
--   p_answers: [{"question_id": "...", "option_id": "..." | null}, ...]
-- Safe to call repeatedly with the same client_attempt_id (offline re-sync): the first
-- call wins and later calls return the stored result.
-- ---------------------------------------------------------------------------
create function public.submit_attempt(
  p_quiz_id uuid,
  p_client_attempt_id uuid,
  p_answers jsonb,
  p_started_at timestamptz default null,
  p_duration_seconds integer default null
) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v_user uuid := (select auth.uid());
  v_quiz public.quizzes;
  v_attempt public.attempts;
  v_duration integer;
  v_correct integer;
  v_wrong integer;
  v_total integer;
  v_counts boolean := false;
  c_grace_seconds constant integer := 120;
begin
  if v_user is null then
    raise exception 'not signed in' using errcode = '28000';
  end if;
  if p_client_attempt_id is null then
    raise exception 'client_attempt_id is required' using errcode = '22023';
  end if;
  if p_answers is not null and jsonb_typeof(p_answers) <> 'array' then
    raise exception 'answers must be a JSON array' using errcode = '22023';
  end if;

  select a.* into v_attempt
  from public.attempts a
  where a.user_id = v_user and a.client_attempt_id = p_client_attempt_id
  for update;

  if found and v_attempt.submitted_at is not null then
    return public.attempt_result(v_attempt.id);
  end if;
  if found and v_attempt.quiz_id <> p_quiz_id then
    raise exception 'attempt belongs to a different quiz' using errcode = '22023';
  end if;

  select z.* into v_quiz from public.quizzes z where z.lesson_id = p_quiz_id;
  if not found or not public.can_access_lesson(p_quiz_id) then
    raise exception 'quiz not found' using errcode = 'P0002';
  end if;

  if v_quiz.ranked then
    if v_attempt.id is null then
      raise exception 'ranked test was not started' using errcode = '22023';
    end if;
    -- The server's clock decides, not the device's.
    v_duration := greatest(0, ceil(extract(epoch from (now() - v_attempt.started_at)))::integer);
  else
    v_duration := greatest(0, coalesce(p_duration_seconds, 0));
    if v_quiz.duration_seconds is not null then
      v_duration := least(v_duration, v_quiz.duration_seconds);
    end if;
    insert into public.attempts (user_id, quiz_id, mode, client_attempt_id, started_at)
    values (
      v_user, p_quiz_id, 'practice', p_client_attempt_id,
      least(coalesce(p_started_at, now()), now())
    )
    returning * into v_attempt;
  end if;

  -- One row per question in the quiz. Unknown question ids are ignored, and an option that
  -- does not belong to its question counts as not answered.
  insert into public.attempt_answers (attempt_id, question_id, option_id, is_correct)
  select
    v_attempt.id,
    q.id,
    o.id,
    case when o.id is null then null else o.id = k.correct_option_id end
  from public.questions q
  join public.answer_keys k on k.question_id = q.id
  left join (
    select distinct on ((e ->> 'question_id'))
      public.try_uuid(e ->> 'question_id') as question_id,
      public.try_uuid(e ->> 'option_id') as option_id
    from jsonb_array_elements(coalesce(p_answers, '[]'::jsonb)) e
    where jsonb_typeof(e) = 'object'
    order by (e ->> 'question_id')
  ) s on s.question_id = q.id
  left join public.options o on o.id = s.option_id and o.question_id = q.id
  where q.quiz_id = p_quiz_id;

  select
    count(*) filter (where aa.is_correct),
    count(*) filter (where aa.is_correct = false),
    count(*)
  into v_correct, v_wrong, v_total
  from public.attempt_answers aa
  where aa.attempt_id = v_attempt.id;

  if v_quiz.ranked then
    -- Only a student's first submitted ranked attempt, finished in time, is ranked.
    v_counts :=
      (v_quiz.duration_seconds is null or v_duration <= v_quiz.duration_seconds + c_grace_seconds)
      and not exists (
        select 1 from public.attempts a
        where a.user_id = v_user
          and a.quiz_id = p_quiz_id
          and a.mode = 'ranked'
          and a.submitted_at is not null
      );
  end if;

  update public.attempts a set
    submitted_at = now(),
    duration_seconds = v_duration,
    correct_count = v_correct,
    wrong_count = v_wrong,
    skipped_count = v_total - v_correct - v_wrong,
    total_count = v_total,
    score = round(v_correct - v_wrong * v_quiz.negative_mark, 2),
    counts_for_rank = v_counts
  where a.id = v_attempt.id;

  insert into public.lesson_progress (user_id, lesson_id, status, completed_at)
  values (v_user, p_quiz_id, 'completed', now())
  on conflict (user_id, lesson_id) do update
    set status = 'completed',
        completed_at = coalesce(public.lesson_progress.completed_at, excluded.completed_at);

  return public.attempt_result(v_attempt.id);
end;
$$;

-- ---------------------------------------------------------------------------
-- quiz_leaderboard: ranked attempts only; exposes names and scores, nothing else.
-- ---------------------------------------------------------------------------
create function public.quiz_leaderboard(p_quiz_id uuid, p_limit integer default 100)
returns table (
  rank bigint,
  user_id uuid,
  full_name text,
  score numeric,
  duration_seconds integer,
  submitted_at timestamptz,
  is_me boolean
)
language sql stable security definer
set search_path = ''
as $$
  select
    rank() over (order by a.score desc, a.duration_seconds asc) as rank,
    a.user_id,
    p.full_name,
    a.score,
    a.duration_seconds,
    a.submitted_at,
    a.user_id = (select auth.uid()) as is_me
  from public.attempts a
  join public.profiles p on p.id = a.user_id
  where a.quiz_id = p_quiz_id
    and a.counts_for_rank
    and public.can_access_lesson(p_quiz_id)
  order by a.score desc, a.duration_seconds asc, a.submitted_at asc
  limit greatest(1, least(coalesce(p_limit, 100), 500));
$$;

-- ---------------------------------------------------------------------------
-- admin_save_quiz: saves quiz settings and the whole question list in one transaction.
--   p_settings:  {duration_seconds, negative_mark, ranked, allow_offline, show_answers,
--                 description, solution_pdf_path}   (missing keys keep their current value)
--   p_questions: [{id?, section_label, body, explanation, image_path,
--                  options: [{id?, body, is_correct}]}]
-- Questions and options that carry an id are updated in place, so past attempts keep
-- pointing at them; ones missing from the list are deleted. Order in the array is the
-- display order.
-- ---------------------------------------------------------------------------
create function public.admin_save_quiz(p_lesson_id uuid, p_settings jsonb, p_questions jsonb)
returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v_settings jsonb := coalesce(p_settings, '{}'::jsonb);
  v_q jsonb;
  v_o jsonb;
  v_q_pos integer;
  v_o_pos integer;
  v_question_id uuid;
  v_option_id uuid;
  v_correct_option_id uuid;
  v_correct_seen integer;
  v_kept_questions uuid[] := '{}';
  v_kept_options uuid[];
begin
  if not public.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  if not exists (select 1 from public.lessons l where l.id = p_lesson_id and l.kind = 'quiz') then
    raise exception 'quiz lesson not found' using errcode = 'P0002';
  end if;
  if p_questions is null or jsonb_typeof(p_questions) <> 'array' then
    raise exception 'questions must be a JSON array' using errcode = '22023';
  end if;

  insert into public.quizzes (lesson_id) values (p_lesson_id)
  on conflict (lesson_id) do nothing;

  update public.quizzes z set
    duration_seconds = case when v_settings ? 'duration_seconds'
      then (v_settings ->> 'duration_seconds')::integer else z.duration_seconds end,
    negative_mark = coalesce((v_settings ->> 'negative_mark')::numeric, z.negative_mark),
    ranked = coalesce((v_settings ->> 'ranked')::boolean, z.ranked),
    allow_offline = coalesce((v_settings ->> 'allow_offline')::boolean, z.allow_offline),
    show_answers = coalesce((v_settings ->> 'show_answers')::boolean, z.show_answers),
    description = coalesce(v_settings ->> 'description', z.description),
    solution_pdf_path = case when v_settings ? 'solution_pdf_path'
      then nullif(v_settings ->> 'solution_pdf_path', '') else z.solution_pdf_path end,
    updated_at = now()
  where z.lesson_id = p_lesson_id;

  for v_q, v_q_pos in
    select value, ordinality::integer from jsonb_array_elements(p_questions) with ordinality
  loop
    if jsonb_typeof(v_q -> 'options') is distinct from 'array'
       or jsonb_array_length(v_q -> 'options') < 2 then
      raise exception 'question % needs at least two options', v_q_pos using errcode = '22023';
    end if;

    v_question_id := public.try_uuid(v_q ->> 'id');
    if v_question_id is not null then
      update public.questions q set
        section_label = coalesce(v_q ->> 'section_label', ''),
        body = v_q ->> 'body',
        image_path = nullif(v_q ->> 'image_path', ''),
        position = v_q_pos
      where q.id = v_question_id and q.quiz_id = p_lesson_id;
      if not found then
        raise exception 'question % does not belong to this quiz', v_q_pos using errcode = '22023';
      end if;
    else
      insert into public.questions (quiz_id, section_label, body, image_path, position)
      values (
        p_lesson_id, coalesce(v_q ->> 'section_label', ''), v_q ->> 'body',
        nullif(v_q ->> 'image_path', ''), v_q_pos
      )
      returning id into v_question_id;
    end if;
    v_kept_questions := v_kept_questions || v_question_id;

    v_kept_options := '{}';
    v_correct_option_id := null;
    v_correct_seen := 0;

    for v_o, v_o_pos in
      select value, ordinality::integer from jsonb_array_elements(v_q -> 'options') with ordinality
    loop
      v_option_id := public.try_uuid(v_o ->> 'id');
      if v_option_id is not null then
        update public.options o set body = coalesce(v_o ->> 'body', ''), position = v_o_pos
        where o.id = v_option_id and o.question_id = v_question_id;
        if not found then
          raise exception 'an option of question % does not belong to it', v_q_pos
            using errcode = '22023';
        end if;
      else
        insert into public.options (question_id, body, position)
        values (v_question_id, coalesce(v_o ->> 'body', ''), v_o_pos)
        returning id into v_option_id;
      end if;
      v_kept_options := v_kept_options || v_option_id;

      if coalesce((v_o ->> 'is_correct')::boolean, false) then
        v_correct_option_id := v_option_id;
        v_correct_seen := v_correct_seen + 1;
      end if;
    end loop;

    if v_correct_seen <> 1 then
      raise exception 'question % must have exactly one correct option', v_q_pos
        using errcode = '22023';
    end if;

    insert into public.answer_keys (question_id, correct_option_id, explanation)
    values (v_question_id, v_correct_option_id, coalesce(v_q ->> 'explanation', ''))
    on conflict (question_id) do update
      set correct_option_id = excluded.correct_option_id,
          explanation = excluded.explanation;

    delete from public.options o
    where o.question_id = v_question_id and not (o.id = any (v_kept_options));
  end loop;

  delete from public.questions q
  where q.quiz_id = p_lesson_id and not (q.id = any (v_kept_questions));

  return public.quiz_bundle(p_lesson_id);
end;
$$;

-- Function privileges (revoked from everyone above).
grant execute on function
  public.is_admin(),
  public.can_access_course(uuid),
  public.can_access_lesson(uuid),
  public.try_uuid(text),
  public.quiz_bundle(uuid),
  public.attempt_result(uuid),
  public.start_attempt(uuid, uuid),
  public.submit_attempt(uuid, uuid, jsonb, timestamptz, integer),
  public.quiz_leaderboard(uuid, integer),
  public.admin_save_quiz(uuid, jsonb, jsonb)
  to authenticated, service_role;

-- New functions should not be callable by everyone by default.
alter default privileges in schema public revoke execute on functions from public, anon;

-- ---------------------------------------------------------------------------
-- File storage: one private bucket. Objects live at lessons/<lesson_id>/<file name>.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('content', 'content', false)
on conflict (id) do nothing;

create policy content_read on storage.objects for select to authenticated
  using (
    bucket_id = 'content'
    and (
      public.is_admin()
      or (
        (storage.foldername(name))[1] = 'lessons'
        and public.can_access_lesson(public.try_uuid((storage.foldername(name))[2]))
      )
    )
  );

create policy content_admin_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'content' and public.is_admin());
create policy content_admin_update on storage.objects for update to authenticated
  using (bucket_id = 'content' and public.is_admin())
  with check (bucket_id = 'content' and public.is_admin());
create policy content_admin_delete on storage.objects for delete to authenticated
  using (bucket_id = 'content' and public.is_admin());
