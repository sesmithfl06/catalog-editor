-- Short books that went wide anyway (2026-12-01)
-- A book under the "wide_release_min_words" setting was always treated as Payhip-only, so "Find store links for
-- shown books" never listed its Amazon, Apple, Barnes & Noble, Kobo, Google Play or Books2Read eBook links
-- (example: Jabir's Very Special Christmas Gift, 4,601 words, which has a Books2Read universal link).
-- Now a short book counts as wide when it has a Pub date (the wide release date) and its Amazon eBook ASIN isn't
-- "n/a", or once any of those eBook links holds a real value (not blank, not "n/a"). Older short books whose
-- Amazon eBook is "n/a" stay Payhip-only.
-- Only store_gaps changes; store_link_blanks reads below_wide_minimum from it.

create or replace view public.store_gaps with (security_invoker = true) as
 WITH s AS (
         SELECT store_links.file_name,
            max(store_links.link_or_id) FILTER (WHERE store_links.store = 'Amazon'::text AND store_links.format = 'eBook'::text AND store_links.link_type = 'ASIN'::text) AS amazon_ebook_asin,
            max(store_links.link_or_id) FILTER (WHERE store_links.store = 'Apple'::text AND store_links.format = 'eBook'::text) AS apple_id,
            max(store_links.link_or_id) FILTER (WHERE store_links.store = 'Barnes & Noble'::text AND store_links.format = 'eBook'::text) AS bn_ebook_url,
            max(store_links.link_or_id) FILTER (WHERE store_links.store = 'Kobo'::text AND store_links.format = 'eBook'::text) AS kobo_ebook_url,
            max(store_links.link_or_id) FILTER (WHERE store_links.store = 'Google Play'::text AND store_links.format = 'eBook'::text) AS google_play_url,
            max(store_links.link_or_id) FILTER (WHERE store_links.store = 'Payhip'::text AND store_links.format = 'eBook'::text) AS payhip_ebook_url,
            max(store_links.link_or_id) FILTER (WHERE store_links.store = 'Books2Read'::text AND store_links.link_type = 'Universal Link'::text) AS books2read_link,
            max(store_links.link_or_id) FILTER (WHERE store_links.store = 'Amazon'::text AND store_links.format = 'Paperback'::text AND store_links.link_type = 'ASIN'::text) AS amazon_paperback_asin,
            max(store_links.link_or_id) FILTER (WHERE store_links.store = 'Barnes & Noble'::text AND store_links.format = 'Paperback'::text) AS bn_paperback_url,
            max(store_links.link_or_id) FILTER (WHERE store_links.store = 'Payhip'::text AND store_links.format = 'Paperback'::text) AS payhip_paperback_url,
            bool_or(store_links.format = 'eBook'::text AND store_links.store = ANY (ARRAY['Amazon'::text, 'Apple'::text, 'Barnes & Noble'::text, 'Kobo'::text, 'Google Play'::text, 'Books2Read'::text])
                    AND store_links.link_type <> 'Custom Link'::text AND NOT needs_value(store_links.link_or_id)
                    AND lower(btrim(store_links.link_or_id)) <> 'n/a'::text) AS has_wide_link
           FROM store_links
          GROUP BY store_links.file_name
        ), f AS (
         SELECT formats.file_name,
            bool_or(formats.format = 'Paperback'::text AND NOT COALESCE(formats.not_offered, false) AND COALESCE(lower(btrim(formats.isbn)), ''::text) <> 'n/a'::text) AS has_paperback,
            max(COALESCE(NULLIF(btrim(formats.isbn), ''::text), NULLIF(btrim(formats.amazon_isbn), ''::text), NULLIF(btrim(formats.bn_isbn), ''::text))) FILTER (WHERE formats.format = 'Paperback'::text) AS paperback_isbn
           FROM formats
          GROUP BY formats.file_name
        ), j AS (
         SELECT e.sheet_order,
            e.file_name,
            e.title,
            e.language,
            e.publication_date,
            e.not_released_reason,
            COALESCE(e.kindle_unlimited, false) AS in_kindle_unlimited,
            e.word_count < COALESCE(( SELECT NULLIF(btrim(x.value), ''::text)::integer AS "nullif"
                   FROM settings x
                  WHERE x.key = 'wide_release_min_words'::text), 0) AND NOT COALESCE(s.has_wide_link, false)
              AND NOT (e.publication_date IS NOT NULL AND COALESCE(lower(btrim(s.amazon_ebook_asin)), ''::text) <> 'n/a'::text) AS below_wide_minimum,
            COALESCE(f.has_paperback, false) AS has_paperback,
            s.amazon_ebook_asin,
            s.apple_id,
            s.bn_ebook_url,
            s.kobo_ebook_url,
            s.google_play_url,
            s.payhip_ebook_url,
            s.books2read_link,
            f.paperback_isbn,
            s.amazon_paperback_asin,
            s.bn_paperback_url,
            s.payhip_paperback_url
           FROM edition_info e
             LEFT JOIN s USING (file_name)
             LEFT JOIN f USING (file_name)
          WHERE NOT (e.publication_date IS NULL AND e.collection_publication IS NOT NULL) AND NOT COALESCE(e.anthology_only, false)
        ), m AS (
         SELECT j.sheet_order,
            j.file_name,
            j.title,
            j.language,
            j.publication_date,
            j.not_released_reason,
            j.in_kindle_unlimited,
            j.below_wide_minimum,
            j.has_paperback,
            j.amazon_ebook_asin,
            j.apple_id,
            j.bn_ebook_url,
            j.kobo_ebook_url,
            j.google_play_url,
            j.payhip_ebook_url,
            j.books2read_link,
            j.paperback_isbn,
            j.amazon_paperback_asin,
            j.bn_paperback_url,
            j.payhip_paperback_url,
            (needs_value(j.amazon_ebook_asin) AND is_expected(j.language, 'Amazon'::text, 'eBook'::text, 'ASIN'::text) AND NOT j.below_wide_minimum)::integer + (needs_value(j.apple_id) AND is_expected(j.language, 'Apple'::text, 'eBook'::text, 'ID'::text) AND NOT j.in_kindle_unlimited AND NOT j.below_wide_minimum)::integer + (needs_value(j.bn_ebook_url) AND is_expected(j.language, 'Barnes & Noble'::text, 'eBook'::text, 'URL'::text) AND NOT j.in_kindle_unlimited AND NOT j.below_wide_minimum)::integer + (needs_value(j.kobo_ebook_url) AND is_expected(j.language, 'Kobo'::text, 'eBook'::text, 'URL'::text) AND NOT j.in_kindle_unlimited AND NOT j.below_wide_minimum)::integer + (needs_value(j.google_play_url) AND is_expected(j.language, 'Google Play'::text, 'eBook'::text, 'URL'::text) AND NOT j.in_kindle_unlimited AND NOT j.below_wide_minimum)::integer + (needs_value(j.payhip_ebook_url) AND is_expected(j.language, 'Payhip'::text, 'eBook'::text, 'URL'::text) AND NOT j.in_kindle_unlimited)::integer + (needs_value(j.books2read_link) AND is_expected(j.language, 'Books2Read'::text, 'eBook'::text, 'Universal Link'::text) AND NOT j.in_kindle_unlimited AND NOT j.below_wide_minimum)::integer +
                CASE
                    WHEN j.has_paperback THEN needs_value(j.paperback_isbn)::integer + (needs_value(j.amazon_paperback_asin) AND is_expected(j.language, 'Amazon'::text, 'Paperback'::text, 'ASIN'::text))::integer + (needs_value(j.bn_paperback_url) AND is_expected(j.language, 'Barnes & Noble'::text, 'Paperback'::text, 'URL'::text))::integer + (needs_value(j.payhip_paperback_url) AND is_expected(j.language, 'Payhip'::text, 'Paperback'::text, 'URL'::text))::integer
                    ELSE 0
                END AS items_missing
           FROM j
        )
 SELECT sheet_order,
    file_name,
    title,
    language,
    publication_date,
    not_released_reason,
    in_kindle_unlimited,
    below_wide_minimum,
    has_paperback,
    amazon_ebook_asin,
    apple_id,
    bn_ebook_url,
    kobo_ebook_url,
    google_play_url,
    payhip_ebook_url,
    books2read_link,
    paperback_isbn,
    amazon_paperback_asin,
    bn_paperback_url,
    payhip_paperback_url,
    items_missing,
        CASE
            WHEN not_released_reason IS NOT NULL THEN 'not released'::text
            WHEN publication_date <= CURRENT_DATE THEN 'published'::text
            ELSE 'upcoming'::text
        END AS release_status
   FROM m
  WHERE items_missing > 0;
