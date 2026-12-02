-- Release step times: run once in the Supabase SQL Editor (safe to run again).
--  release_step_minutes: about how many minutes each Release workflow step takes, per step (the same for every book).
--  step_key is the step's key in the Catalog Editor's Release workflow (wfKey: payhip_live, distribution, ...).
--  The workflow adds up the unfinished steps that have a time ("About 2 h 15 min left (5 steps)"); a step with no row
--  has no time yet. Right-click a step in the workflow > "Set time for this step…" to add, change or clear one.
--  Every add, change and removal is in change_log, so undo_change / undo_transaction can reverse it.
--  Seeded only with measured times (2 Dec 2026); running this again never overwrites a time set since.

create table if not exists public.release_step_minutes (
  step_key   text primary key,
  minutes    integer not null check (minutes > 0),
  note       text,
  updated_at timestamptz not null default now()
);
comment on table public.release_step_minutes is 'About how many minutes each Release workflow step takes (same for every book); set from the Catalog Editor workflow. See release-step-minutes.sql.';
alter table public.release_step_minutes enable row level security;
revoke all on public.release_step_minutes from anon;
grant select, insert, update, delete on public.release_step_minutes to authenticated;
drop policy if exists team_read on public.release_step_minutes;
create policy team_read on public.release_step_minutes for select using (public.team_role() is not null);
drop policy if exists team_write on public.release_step_minutes;
create policy team_write on public.release_step_minutes for all
  using (public.team_role() = any (array['owner', 'editor']))
  with check (public.team_role() = any (array['owner', 'editor']));
drop trigger if exists release_step_minutes_log on public.release_step_minutes;
create trigger release_step_minutes_log after insert or update or delete on public.release_step_minutes
  for each row execute function public.log_change('step_key');
drop trigger if exists release_step_minutes_touch on public.release_step_minutes;
create trigger release_step_minutes_touch before update on public.release_step_minutes
  for each row execute function public.touch_updated_at();
drop trigger if exists release_step_minutes_no_truncate on public.release_step_minutes;
create trigger release_step_minutes_no_truncate before truncate on public.release_step_minutes
  for each statement execute function public.guard_truncate();

-- Measured times only. Every other step stays without a time until it is measured.
insert into public.release_step_minutes (step_key, minutes, note) values
  ('payhip_live', 35, 'Measured: the Payhip product for an eBook, about 35 min a book.'),
  ('distribution', 80, 'Measured (rough, 2 books): distributing to the 7 other distributors, about 80 min a book in total.')
on conflict (step_key) do nothing;
