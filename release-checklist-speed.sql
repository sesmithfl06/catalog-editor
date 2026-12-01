-- 1 Dec 2026: release_checklist_for was slow for one book (1.5 s): its "in (select file_name from b)" filters made
-- new_book_passes and store_link_blanks work out every book in progress. They now filter by an array of b's
-- file names, which the views can use (0.35 s). Run once; it rewrites the live function in place.
do $$
declare d text;
begin
  d := pg_get_functiondef('public.release_checklist_for'::regproc);
  if position('fl as (select' in d) > 0 then raise notice 'already done'; return; end if;
  d := replace(d, 'in (select file_name from b)', '= any((select fl.a from fl)::text[])');
  d := replace(d, E'),\npasses as (', E'),\nfl as (select coalesce(array_agg(file_name), ''{}''::text[]) as a from b),\npasses as (');
  if position('fl as (select' in d) = 0 then raise exception 'fl not added'; end if;
  execute d;
end $$;
