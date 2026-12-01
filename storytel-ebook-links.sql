-- 1 Dec 2026: Find store links also asks for the Storytel eBook link of every wide-release book
-- (not Kindle Unlimited, not below the wide-release minimum). Storytel audiobook links were already asked for.
-- Adds one row to store_link_blanks' second list, keeping the rest of the view exactly as it is.
do $$
declare d text;
begin
  d := pg_get_viewdef('public.store_link_blanks'::regclass, true);
  if position($q$('Storytel'::text, 'eBook'::text$q$ in d) > 0 or position($q$('Storytel'::text,'eBook'::text$q$ in d) > 0 then
    raise notice 'Storytel eBook already there'; return;
  end if;
  d := regexp_replace(d, $r$\('Storytel'::text,\s*'Audiobook'::text,\s*'URL'::text,\s*aud\.offered\)$r$,
    $r$('Storytel'::text, 'Audiobook'::text, 'URL'::text, aud.offered), ('Storytel'::text, 'eBook'::text, 'URL'::text, NOT COALESCE(e.kindle_unlimited, false) AND (EXISTS ( SELECT 1 FROM store_gaps g2 WHERE g2.file_name = e.file_name AND (g2.release_status = ANY (ARRAY['published'::text, 'upcoming'::text])) AND NOT g2.below_wide_minimum)))$r$);
  if position($q$'Storytel'::text, 'eBook'::text$q$ in d) = 0 then raise exception 'Storytel audiobook row not found in store_link_blanks'; end if;
  execute 'create or replace view public.store_link_blanks with (security_invoker = true) as ' || d;
end $$;
