-- rare-columns.sql (1 Dec 2026)
-- Things only some books have are normal columns on editions, marked in field_registry.only_when_applies, so a blank
-- there means "doesn't apply to this book" (checks and the Catalog Editor's Blanks skip it):
--   subtitle                                   (was edition_subtitles.subtitle)
--   award, award_badge                         (was edition_awards.award, .badge)
--   subscription_publication, collection_publication (was edition_release_notes)
--   english_source_<field>, 14 fields          (was english_source_text: the English columns of a translated row)
-- The old table names stay as views over editions (reads and writes both work) until every app reads editions;
-- then drop them (drop view …; drop function public.rare_columns_view_write(), public.rare_columns_set(text, jsonb)).
-- Already run in Supabase on 1 Dec 2026. Not safe to run twice.

-- 1. the mark
alter table public.field_registry add column if not exists only_when_applies boolean not null default false;
comment on column public.field_registry.only_when_applies is
  'Only some books have this column (subtitle, award, the English columns of a translated row…). A blank means it does not apply to that book, so checks and the Catalog Editor''s Blanks skip it.';

-- 2. the columns
alter table public.editions
  add column subtitle text,
  add column award text,
  add column award_badge text,
  add column subscription_publication date,
  add column collection_publication date,
  add column english_source_title text,
  add column english_source_subtitle text,
  add column english_source_series_synopsis text,
  add column english_source_long_synopsis text,
  add column english_source_medium_synopsis text,
  add column english_source_short_synopsis text,
  add column english_source_archived_short_synopsis text,
  add column english_source_loglines text,
  add column english_source_keywords text,
  add column english_source_excerpts text,
  add column english_source_reviews text,
  add column english_source_end_of_story_promo text,
  add column english_source_copyright_page_genres text,
  add column english_source_publication_date date;
comment on column public.editions.subtitle is 'Real subtitle (e.g. featuring a novella). Only the few editions that have one.';
comment on column public.editions.award is 'Award text, for the editions that have one. Shared with Notion (both ways).';
comment on column public.editions.award_badge is 'The award''s short badge text, for the editions that have one.';
comment on column public.editions.subscription_publication is 'Payhip (subscription) release date of a Dragon Box book. Books outside the Dragon Box have none.';
comment on column public.editions.collection_publication is 'Date the story was published in a collection (or only in a collection).';
do $c$
declare f text;
begin
  foreach f in array array['title', 'subtitle', 'series_synopsis', 'long_synopsis', 'medium_synopsis', 'short_synopsis', 'archived_short_synopsis',
                           'loglines', 'keywords', 'excerpts', 'reviews', 'end_of_story_promo', 'copyright_page_genres', 'publication_date'] loop
    execute format('comment on column public.editions.%I is %L', 'english_source_' || f,
      'Translated rows only: the English ' || replace(f, '_', ' ') || ' this translation was made from, when it differs from the English row today. Blank = the same as the English row.');
  end loop;
end $c$;

-- 3. copy the values (a database change: no change_log rows, no Notion queue, updated_at kept)
do $copy$
begin
  perform set_config('app.system_change', 'on', true);
  perform set_config('app.notion_autoqueue', 'off', true);
  update public.editions e set subtitle = s.subtitle from public.edition_subtitles s where s.file_name = e.file_name;
  update public.editions e set award = a.award, award_badge = a.badge from public.edition_awards a where a.file_name = e.file_name;
  update public.editions e set subscription_publication = r.subscription_publication, collection_publication = r.collection_publication
    from public.edition_release_notes r where r.file_name = e.file_name;
  update public.editions e set
      english_source_title = x.title, english_source_subtitle = x.subtitle, english_source_series_synopsis = x.series_synopsis,
      english_source_long_synopsis = x.long_synopsis, english_source_medium_synopsis = x.medium_synopsis,
      english_source_short_synopsis = x.short_synopsis, english_source_archived_short_synopsis = x.archived_short_synopsis,
      english_source_loglines = x.loglines, english_source_keywords = x.keywords, english_source_excerpts = x.excerpts,
      english_source_reviews = x.reviews, english_source_end_of_story_promo = x.end_of_story_promo,
      english_source_copyright_page_genres = x.copyright_page_genres, english_source_publication_date = x.publication_date::date
    from (select t.file_name,
                 max(t.english_text) filter (where t.field = 'title') as title,
                 max(t.english_text) filter (where t.field = 'subtitle') as subtitle,
                 max(t.english_text) filter (where t.field = 'series_synopsis') as series_synopsis,
                 max(t.english_text) filter (where t.field = 'long_synopsis') as long_synopsis,
                 max(t.english_text) filter (where t.field = 'medium_synopsis') as medium_synopsis,
                 max(t.english_text) filter (where t.field = 'short_synopsis') as short_synopsis,
                 max(t.english_text) filter (where t.field = 'archived_short_synopsis') as archived_short_synopsis,
                 max(t.english_text) filter (where t.field = 'loglines') as loglines,
                 max(t.english_text) filter (where t.field = 'keywords') as keywords,
                 max(t.english_text) filter (where t.field = 'excerpts') as excerpts,
                 max(t.english_text) filter (where t.field = 'reviews') as reviews,
                 max(t.english_text) filter (where t.field = 'end_of_story_promo') as end_of_story_promo,
                 max(t.english_text) filter (where t.field = 'copyright_page_genres') as copyright_page_genres,
                 max(t.english_text) filter (where t.field = 'publication_date') as publication_date
            from public.english_source_text t group by t.file_name) x
   where x.file_name = e.file_name;
  perform set_config('app.system_change', '', true);
  perform set_config('app.notion_autoqueue', '', true);
end $copy$;

-- 4. change_log: earlier edits of these values now point at editions, so Undo still works on them.
--    (Entries that only followed a file name rename stay as they were: the rename itself is logged on editions.)
with idmap as (
  select t.id::text as id, t.file_name, t.field from public.english_source_text t
  union
  select c.old_values ->> 'id', c.old_values ->> 'file_name', c.old_values ->> 'field'
    from public.change_log c where c.table_name = 'english_source_text' and c.action = 'DELETE')
update public.change_log c
   set table_name = 'editions', row_key = m.file_name, changed_columns = array['english_source_' || m.field],
       old_values = jsonb_build_object('english_source_' || m.field, c.old_values -> 'english_text'),
       new_values = jsonb_build_object('english_source_' || m.field, c.new_values -> 'english_text')
  from idmap m
 where c.table_name = 'english_source_text' and c.action = 'UPDATE' and 'english_text' = any(c.changed_columns) and m.id = c.row_key;

update public.change_log c
   set table_name = 'editions', row_key = c.old_values ->> 'file_name', action = 'UPDATE',
       changed_columns = array['english_source_' || (c.old_values ->> 'field')],
       old_values = jsonb_build_object('english_source_' || (c.old_values ->> 'field'), c.old_values -> 'english_text'),
       new_values = jsonb_build_object('english_source_' || (c.old_values ->> 'field'), null)
 where c.table_name = 'english_source_text' and c.action = 'DELETE' and c.old_values ->> 'english_text' is not null;

with m(t, vc, ec) as (values ('edition_subtitles', 'subtitle', 'subtitle'), ('edition_awards', 'award', 'award'),
                             ('edition_awards', 'badge', 'award_badge'),
                             ('edition_release_notes', 'subscription_publication', 'subscription_publication'),
                             ('edition_release_notes', 'collection_publication', 'collection_publication')),
ids as (select 'edition_subtitles' as t, id::text as id, file_name from public.edition_subtitles
        union all select 'edition_awards', id::text, file_name from public.edition_awards
        union all select 'edition_release_notes', id::text, file_name from public.edition_release_notes
        union all select c.table_name, c.old_values ->> 'id', c.old_values ->> 'file_name' from public.change_log c
                   where c.table_name in ('edition_subtitles', 'edition_awards', 'edition_release_notes') and c.action = 'DELETE'),
x as (select c.id, i.file_name,
             array(select m.ec from m where m.t = c.table_name and m.vc = any(c.changed_columns) order by m.ec) as cols,
             (select jsonb_object_agg(m.ec, c.old_values -> m.vc) from m where m.t = c.table_name and m.vc = any(c.changed_columns)) as o,
             (select jsonb_object_agg(m.ec, c.new_values -> m.vc) from m where m.t = c.table_name and m.vc = any(c.changed_columns)) as n
        from public.change_log c join ids i on i.t = c.table_name and i.id = c.row_key
       where c.table_name in ('edition_subtitles', 'edition_awards', 'edition_release_notes') and c.action = 'UPDATE')
update public.change_log c set table_name = 'editions', row_key = x.file_name, changed_columns = x.cols, old_values = x.o, new_values = x.n
  from x where x.id = c.id and cardinality(x.cols) > 0;

with m(t, vc, ec) as (values ('edition_subtitles', 'subtitle', 'subtitle'), ('edition_awards', 'award', 'award'),
                             ('edition_awards', 'badge', 'award_badge'),
                             ('edition_release_notes', 'subscription_publication', 'subscription_publication'),
                             ('edition_release_notes', 'collection_publication', 'collection_publication'))
update public.change_log c
   set table_name = 'editions', row_key = c.old_values ->> 'file_name', action = 'UPDATE',
       changed_columns = array(select m.ec from m where m.t = c.table_name and c.old_values ->> m.vc is not null order by m.ec),
       old_values = (select jsonb_object_agg(m.ec, c.old_values -> m.vc) from m where m.t = c.table_name and c.old_values ->> m.vc is not null),
       new_values = (select jsonb_object_agg(m.ec, 'null'::jsonb) from m where m.t = c.table_name and c.old_values ->> m.vc is not null)
 where c.table_name in ('edition_subtitles', 'edition_awards', 'edition_release_notes') and c.action = 'DELETE'
   and exists (select 1 from m where m.t = c.table_name and c.old_values ->> m.vc is not null);

-- 5. edition_info reads the new columns (same columns out, same values)
do $v$
declare d text := pg_get_viewdef('public.edition_info'::regclass, true);
begin
  d := replace(d, 'sub.subtitle,', 'e.subtitle,');
  d := replace(d, 'COALESCE(est.title, en.title)', 'COALESCE(e.english_source_title, en.title)');
  d := replace(d, 'aw.award AS awards', 'e.award AS awards');
  d := replace(d, 'aw.badge AS simplified_award', 'e.award_badge AS simplified_award');
  d := replace(d, 'rn.subscription_publication', 'e.subscription_publication');
  d := replace(d, 'rn.collection_publication', 'e.collection_publication');
  d := regexp_replace(d, 'COALESCE\(est\.subtitle, \( SELECT x\.subtitle\s+FROM edition_subtitles x\s+WHERE x\.file_name = en\.file_name\)\)',
                      'COALESCE(e.english_source_subtitle, en.subtitle)');
  d := regexp_replace(d, 'est\.publication_date::date', 'e.english_source_publication_date', 'g');
  d := regexp_replace(d, 'est\.(series_synopsis|long_synopsis|medium_synopsis|short_synopsis|loglines|keywords|excerpts|reviews|end_of_story_promo|copyright_page_genres)\M',
                      'e.english_source_\1', 'g');
  d := regexp_replace(d, '\s+LEFT JOIN edition_(subtitles sub ON sub|awards aw ON aw|release_notes rn ON rn)\.file_name = e\.file_name', '', 'g');
  d := regexp_replace(d, '\s+LEFT JOIN LATERAL \( SELECT max\(x\.english_text\).*?FROM english_source_text x\s+WHERE x\.file_name = e\.file_name\) est ON true', '');
  if d ~ '(est\.|edition_subtitles|edition_awards|edition_release_notes|english_source_text|\msub\.|\maw\.|\mrn\.)' then
    raise exception 'edition_info still reads an old table: %', d;
  end if;
  execute 'create or replace view public.edition_info as ' || d;
end $v$;

-- 6. functions that named the old tables
do $f$
declare d text;
begin
  -- dropbox_match: an anthology-only story's collection date
  d := pg_get_functiondef('public.dropbox_match()'::regprocedure);
  d := replace(d, E'    join public.edition_release_notes r on r.file_name = e.file_name\n', '');
  d := replace(d, 'a.publication_date::text = r.collection_publication::text', 'a.publication_date::text = e.collection_publication::text');
  d := replace(d, '(edition_release_notes.collection_publication)', '(editions.collection_publication)');
  if d ~ 'edition_release_notes' then raise exception 'dropbox_match still reads edition_release_notes'; end if;
  execute d;

  -- notion_autoqueue: a change to only these columns queues just that book (as their own tables did), not every edition of the story
  d := pg_get_functiondef('public.notion_autoqueue()'::regprocedure);
  if position(E'    when ''editions'' then\n      story_ids := array[o ->> ''story_id'', n ->> ''story_id''];\n      wide := tg_op = ''UPDATE'' and ''title'' = any(cols);\n' in d) = 0 then
    raise exception 'notion_autoqueue: the editions branch is not as expected';
  end if;
  d := replace(d,
    E'    when ''editions'' then\n      story_ids := array[o ->> ''story_id'', n ->> ''story_id''];\n      wide := tg_op = ''UPDATE'' and ''title'' = any(cols);\n',
    E'    when ''editions'' then\n'
    || E'      if tg_op = ''UPDATE'' and cols <@ (array[''award'', ''award_badge'', ''subtitle'', ''subscription_publication'', ''collection_publication'']\n'
    || E'           || array(select c from unnest(cols) c where c like ''english\\_source\\_%'')) then\n'
    || E'        files := array[n ->> ''file_name''];  -- a book''s own rare facts (award, dates, English source text): only that book\n'
    || E'        single := true;\n'
    || E'      else\n'
    || E'        story_ids := array[o ->> ''story_id'', n ->> ''story_id''];\n'
    || E'        wide := tg_op = ''UPDATE'' and ''title'' = any(cols);\n'
    || E'      end if;\n');
  execute d;
end $f$;

-- 7. Notion: the columns that queue a book's page
delete from public.notion_watch where table_name in ('edition_subtitles', 'edition_awards', 'edition_release_notes', 'english_source_text');
insert into public.notion_watch (table_name, column_name)
values ('editions', 'award'), ('editions', 'subscription_publication'), ('editions', 'collection_publication'),
       ('editions', 'english_source_title'), ('editions', 'english_source_long_synopsis'), ('editions', 'english_source_loglines'),
       ('editions', 'english_source_keywords'), ('editions', 'english_source_excerpts'), ('editions', 'english_source_copyright_page_genres'),
       ('editions', 'english_source_publication_date')
on conflict do nothing;

-- 8. Payhip footer snapshot: rebuild when the badge or the release dates change
drop trigger if exists site_snapshot_mark_u on public.editions;
create trigger site_snapshot_mark_u
  after update of file_name, story_id, language, title, series, number_in_series, publication_date, paperback_pages, paperback_page_size,
                  word_count, anthology_only, award_badge, subscription_publication, collection_publication on public.editions
  for each statement execute function public.mark_site_snapshot();

-- 9. the old tables become views over editions; writes to them go to the editions columns
drop table public.edition_subtitles;
drop table public.edition_awards;
drop table public.edition_release_notes;
drop table public.english_source_text;

create or replace function public.rare_columns_set(p_file text, p_vals jsonb)
returns boolean language plpgsql set search_path to 'public' as $$
-- Sets some editions columns of one book from {column: value}. false = no such book.
declare sets text; cnt int;
begin
  if p_vals is null or p_vals = '{}'::jsonb then return exists (select 1 from public.editions where file_name = p_file); end if;
  select string_agg(format('%I = r.%I', k, k), ', ') into sets from jsonb_object_keys(p_vals) k;
  execute format('update public.editions t set %s from jsonb_populate_record(null::public.editions, $1) r where t.file_name = $2', sets)
    using p_vals, p_file;
  get diagnostics cnt = row_count;
  return cnt > 0;
end $$;

create or replace function public.rare_columns_view_write()
returns trigger language plpgsql set search_path to 'public' as $$
-- Writes to the old table names (now views) go to the editions columns, so apps not yet updated keep working.
declare
  o jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  n jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  m jsonb;
  seto jsonb := '{}'; setn jsonb := '{}';
  k text;
begin
  if tg_table_name = 'english_source_text' then
    if o is not null then seto := jsonb_build_object('english_source_' || (o ->> 'field'), null); end if;
    if n is not null then
      if coalesce(n ->> 'field', '') not in ('title', 'subtitle', 'series_synopsis', 'long_synopsis', 'medium_synopsis', 'short_synopsis',
          'archived_short_synopsis', 'loglines', 'keywords', 'excerpts', 'reviews', 'end_of_story_promo', 'copyright_page_genres', 'publication_date') then
        raise exception 'english_source_text: "%" is not one of its fields', n ->> 'field' using errcode = '23514';
      end if;
      setn := jsonb_build_object('english_source_' || (n ->> 'field'), n -> 'english_text');
    end if;
  else
    m := case tg_table_name
           when 'edition_subtitles' then '{"subtitle": "subtitle"}'
           when 'edition_awards' then '{"award": "award", "badge": "award_badge"}'
           when 'edition_release_notes' then '{"subscription_publication": "subscription_publication", "collection_publication": "collection_publication"}'
         end::jsonb;
    for k in select jsonb_object_keys(m) loop
      if o is not null then seto := seto || jsonb_build_object(m ->> k, null); end if;
      -- adding a row only sets what it gives (it never blanks a value the book already has)
      if n is not null and (tg_op = 'UPDATE' or jsonb_typeof(n -> k) <> 'null') then setn := setn || jsonb_build_object(m ->> k, n -> k); end if;
    end loop;
  end if;
  if o is not null and (n is null or (o ->> 'file_name') is distinct from (n ->> 'file_name') or (o ->> 'field') is distinct from (n ->> 'field')) then
    perform public.rare_columns_set(o ->> 'file_name', seto);
  end if;
  if n is not null and not public.rare_columns_set(n ->> 'file_name', setn) then
    raise exception 'No edition with file name %', n ->> 'file_name' using errcode = '23503';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;

create view public.edition_subtitles with (security_invoker = true) as
  select e.file_name, e.subtitle, e.created_at, e.updated_at from public.editions e where e.subtitle is not null;
create view public.edition_awards with (security_invoker = true) as
  select e.file_name, e.award, e.award_badge as badge, e.created_at, e.updated_at from public.editions e
   where e.award is not null or e.award_badge is not null;
create view public.edition_release_notes with (security_invoker = true) as
  select e.file_name, e.subscription_publication, e.collection_publication, e.created_at, e.updated_at from public.editions e
   where e.subscription_publication is not null or e.collection_publication is not null;
create view public.english_source_text with (security_invoker = true) as
  select e.file_name, x.field, x.english_text, e.created_at, e.updated_at
    from public.editions e
   cross join lateral (values ('title', e.english_source_title), ('subtitle', e.english_source_subtitle),
                              ('series_synopsis', e.english_source_series_synopsis), ('long_synopsis', e.english_source_long_synopsis),
                              ('medium_synopsis', e.english_source_medium_synopsis), ('short_synopsis', e.english_source_short_synopsis),
                              ('archived_short_synopsis', e.english_source_archived_short_synopsis), ('loglines', e.english_source_loglines),
                              ('keywords', e.english_source_keywords), ('excerpts', e.english_source_excerpts), ('reviews', e.english_source_reviews),
                              ('end_of_story_promo', e.english_source_end_of_story_promo),
                              ('copyright_page_genres', e.english_source_copyright_page_genres),
                              ('publication_date', e.english_source_publication_date::text)) x(field, english_text)
   where x.english_text is not null;

create trigger edition_subtitles_write instead of insert or update or delete on public.edition_subtitles
  for each row execute function public.rare_columns_view_write();
create trigger edition_awards_write instead of insert or update or delete on public.edition_awards
  for each row execute function public.rare_columns_view_write();
create trigger edition_release_notes_write instead of insert or update or delete on public.edition_release_notes
  for each row execute function public.rare_columns_view_write();
create trigger english_source_text_write instead of insert or update or delete on public.english_source_text
  for each row execute function public.rare_columns_view_write();

comment on view public.edition_subtitles is 'Old name, kept working until every app reads editions.subtitle. Writes go to editions.';
comment on view public.edition_awards is 'Old name, kept working until every app reads editions.award / award_badge. Writes go to editions.';
comment on view public.edition_release_notes is 'Old name, kept working until every app reads editions.subscription_publication / collection_publication. Writes go to editions.';
comment on view public.english_source_text is 'Old name, kept working until every app reads editions.english_source_<field>. Writes go to editions.';

revoke all on function public.rare_columns_set(text, jsonb) from public, anon;
revoke all on function public.rare_columns_view_write() from public, anon;
grant execute on function public.rare_columns_set(text, jsonb) to authenticated, service_role;
revoke all on public.edition_subtitles, public.edition_awards, public.edition_release_notes, public.english_source_text from anon;
grant select, insert, update, delete on public.edition_subtitles, public.edition_awards, public.edition_release_notes, public.english_source_text
  to authenticated, service_role;

-- 10. field_registry: the moved columns, with the mark
update public.field_registry set table_name = 'editions', only_when_applies = true
 where (table_name, column_name) in (('edition_subtitles', 'subtitle'), ('edition_awards', 'award'),
                                     ('edition_release_notes', 'subscription_publication'), ('edition_release_notes', 'collection_publication'));
update public.field_registry set table_name = 'editions', column_name = 'award_badge', only_when_applies = true
 where table_name = 'edition_awards' and column_name = 'badge';
delete from public.field_registry where table_name in ('edition_subtitles', 'edition_awards', 'edition_release_notes', 'english_source_text');
insert into public.field_registry (table_name, column_name, sort_order, label, group_name, side, filled_by, in_notion, only_when_applies, description)
select 'editions', 'english_source_' || f, 189,
       case when f = 'title' then 'English source title' else 'English ' || replace(f, '_', ' ') end,
       'Translation', 'Laurelle (book side)', 'You', false, true,
       'Translated rows only: the English this translation was made from, when it differs from the English row today. Blank = the same as the English row.'
  from unnest(array['title', 'subtitle', 'series_synopsis', 'long_synopsis', 'medium_synopsis', 'short_synopsis', 'archived_short_synopsis',
                    'loglines', 'keywords', 'excerpts', 'reviews', 'end_of_story_promo', 'copyright_page_genres', 'publication_date']) f
on conflict (table_name, column_name) do update set only_when_applies = true;
