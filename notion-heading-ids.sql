-- Notion heading links. Applied in Supabase on 2026-12-01 (migration notion_pages_heading_ids). Kept here as the record; safe to run again.
-- notion_pages.heading_ids: block ids the notion-sync Edge Function saves at every sync of a book's page:
--   {"reviews": the Reviews heading, "copy": the Social Media Posts & Tweets heading,
--    "story": the Story details heading inside the "📚 From Supabase" box (the box itself when the book has no story lists;
--             the box is rebuilt at every sync, so this changes each time)}
-- The Catalog Editor adds #<block id> to notion_page_url, so right-click → "Open this book's Notion page at …" jumps there.
-- The older shared_heading_id and story_heading_id columns are no longer used (the template has no "🔄 Shared with Supabase"
-- heading, and the sync never filled them); they are left in place and can be dropped.
alter table public.notion_pages add column if not exists heading_ids jsonb;
comment on column public.notion_pages.shared_heading_id is 'Not used (the template has no Shared heading); see heading_ids.';
comment on column public.notion_pages.story_heading_id is 'Not used; see heading_ids.';
notify pgrst, 'reload schema';
