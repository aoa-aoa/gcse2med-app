-- Things students write themselves: their past papers and spec checklist.
-- One row per kind, as text, so they follow the account to a new phone.
-- Needs the website's accounts migration first (it uses profiles). Safe to run twice.

begin;

create table if not exists public.student_data (
  user_id     uuid not null references public.profiles(id) on delete cascade,
  key         text not null check (key in ('papers', 'spec-checklist')),
  value       text not null check (length(value) <= 500000),
  updated_at  timestamptz not null default now(),
  primary key (user_id, key)
);

alter table public.student_data enable row level security;

drop policy if exists "students keep their own data" on public.student_data;
create policy "students keep their own data" on public.student_data
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

revoke all on public.student_data from anon;
grant select, insert, update, delete on public.student_data to authenticated;

commit;
