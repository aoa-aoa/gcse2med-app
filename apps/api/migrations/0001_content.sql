-- GCSE2MED revision content: flashcards and exam-style questions.
--
-- These used to ship inside the app as JSON files. They now live in the same
-- Supabase project as the website, so the app downloads them (and keeps a copy
-- on the phone for offline use) and the content can change without an app update.
--
-- Card and question ids are the website's ids, so progress in card_progress and
-- question_attempts lines up between the app and the website.
--
-- Run once in the Supabase SQL editor (or `psql "$DATABASE_URL" -f ...`), then
-- load the rows with apps/api/seed/*.sql or `node scripts/import-content.mjs`.

create table if not exists public.content_flashcard_topics (
  subject    text not null check (subject in ('biology', 'chemistry', 'physics')),
  board      text not null check (board in ('aqa', 'edexcel', 'ocr')),
  key        text not null,
  title      text not null,
  section    text not null default '',
  spec       text not null default '',
  position   int  not null,
  primary key (subject, board, key)
);

create table if not exists public.content_flashcards (
  id          text primary key,
  subject     text not null check (subject in ('biology', 'chemistry', 'physics')),
  board       text not null check (board in ('aqa', 'edexcel', 'ocr')),
  topic       text not null,
  kind        text not null check (kind in ('flip', 'gap', 'mcq', 'match')),
  tiers       text not null,               -- 'F', 'H' or 'FH'
  courses     text not null,               -- 'c' (combined), 't' (triple) or 'ct'
  high_yield  boolean not null default false,
  -- flip
  front       text,
  back        text,
  -- gap: text with ___ for each gap; answers[i] is a string or a list of accepted spellings
  gap_text    text,
  answers     jsonb,
  -- mcq
  question    text,
  options     text[],
  correct     int,
  why         text,
  -- match: pairs is a list of [left, right]
  prompt      text,
  pairs       jsonb,
  position    int not null default 0,
  updated_at  timestamptz not null default now()
);
create index if not exists content_flashcards_subject_board on public.content_flashcards (subject, board, position);

create table if not exists public.content_question_topics (
  subject   text not null check (subject in ('maths', 'biology', 'chemistry', 'physics')),
  topic     text not null,
  position  int  not null,
  primary key (subject, topic)
);

create table if not exists public.content_questions (
  id              text primary key,
  subject         text not null check (subject in ('maths', 'biology', 'chemistry', 'physics')),
  topic           text not null,
  level           text not null check (level in ('Easy', 'Medium', 'Hard')),
  tier            text not null check (tier in ('Foundation', 'Higher')),
  skill           text not null default '',
  kind            text not null check (kind in ('mcq', 'multi', 'numeric')),
  question        text not null,
  options         text[],
  answer_indexes  int[],              -- mcq: one index; multi: every right index
  answer_value    double precision,   -- numeric
  tolerance       double precision not null default 0,
  unit            text not null default '',
  prefix          text not null default '',
  answer_display  text,
  fractions       boolean not null default false,
  diagram         text,               -- an <svg> drawing, when the question has one
  explanation     text not null default '',
  separate_only   boolean not null default false,  -- separate (triple) science only
  position        int not null default 0,
  updated_at      timestamptz not null default now()
);
create index if not exists content_questions_subject on public.content_questions (subject, position);

-- Signed-in students and tutors can read the content. Only the service role
-- (the import script, or the dashboard) can change it.
alter table public.content_flashcard_topics enable row level security;
alter table public.content_flashcards       enable row level security;
alter table public.content_question_topics  enable row level security;
alter table public.content_questions        enable row level security;

drop policy if exists "content readable when signed in" on public.content_flashcard_topics;
drop policy if exists "content readable when signed in" on public.content_flashcards;
drop policy if exists "content readable when signed in" on public.content_question_topics;
drop policy if exists "content readable when signed in" on public.content_questions;

create policy "content readable when signed in" on public.content_flashcard_topics for select to authenticated using (true);
create policy "content readable when signed in" on public.content_flashcards       for select to authenticated using (true);
create policy "content readable when signed in" on public.content_question_topics  for select to authenticated using (true);
create policy "content readable when signed in" on public.content_questions        for select to authenticated using (true);

-- One number the app checks before downloading: it only fetches the content
-- again when this changes.
create or replace function public.content_version()
returns text
language sql
stable
security invoker
set search_path = public
as $$
  select concat_ws('|',
    (select count(*) || ':' || coalesce(max(updated_at)::text, '') from public.content_flashcards),
    (select count(*) || ':' || coalesce(max(updated_at)::text, '') from public.content_questions),
    (select count(*) from public.content_flashcard_topics),
    (select count(*) from public.content_question_topics)
  );
$$;
grant execute on function public.content_version() to authenticated;
