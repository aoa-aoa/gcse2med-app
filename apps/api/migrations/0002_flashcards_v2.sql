-- Upgraded flashcards (Biology and Chemistry): chapters linked to the
-- specification, diagrams, practical and maths flags.
--
-- Diagrams ship inside the app (apps/ios/GCSE2MED/CardImages), so a card only
-- stores the picture's name. Run once, then load apps/api/seed/01, 04, 05 and 07.

alter table public.content_flashcards
  add column if not exists chapter        int  not null default 0,
  add column if not exists image          text,      -- picture shown with the card (and on the answer side)
  add column if not exists image_question text,      -- a different picture for the question side, if any
  add column if not exists image_mode     text,      -- 'mask': labels covered until answered; 'back': picture on the answer side only
  add column if not exists overlays       jsonb,     -- boxes and labels drawn on the picture, in percent of its size
  add column if not exists practical      boolean not null default false,
  add column if not exists maths          boolean not null default false;

-- One row per chapter of a topic: where it sits in the specification.
create table if not exists public.content_flashcard_chapters (
  subject        text not null check (subject in ('biology', 'chemistry', 'physics')),
  board          text not null check (board in ('aqa', 'edexcel', 'ocr')),
  topic          text not null,
  chapter        int  not null,
  spec_code      text not null,   -- e.g. 4.1.1.4 (AQA), C1.2 (OCR), 1.3 (Edexcel topic 1, part 3)
  title          text not null,
  section_code   text,            -- the heading it sits under, e.g. 4.1.1
  section_title  text,
  position       int  not null,
  primary key (subject, board, topic, chapter)
);

alter table public.content_flashcard_chapters enable row level security;
drop policy if exists "content readable when signed in" on public.content_flashcard_chapters;
create policy "content readable when signed in" on public.content_flashcard_chapters for select to authenticated using (true);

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
    (select count(*) from public.content_question_topics),
    (select count(*) from public.content_flashcard_chapters),
    'v2'
  );
$$;
grant execute on function public.content_version() to authenticated;
