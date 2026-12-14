-- READ ONLY. Run on the legacy source using an authorized administrative SQL session.
-- Returns aggregate counts and integrity matches, never raw customer records or secrets.
-- All rows must match immediately before migration; any change requires a fresh snapshot.
WITH latest AS (SELECT snapshot_id FROM cafe_private_archive.rss_cafe_migration_snapshot ORDER BY captured_at DESC LIMIT 1),snapshot AS (SELECT source_table,row_count,checksum FROM cafe_private_archive.rss_cafe_migration_snapshot WHERE snapshot_id=(SELECT snapshot_id FROM latest)),live AS (SELECT 'products'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.products t
UNION ALL
SELECT 'orders'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.orders t
UNION ALL
SELECT 'order_items'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.order_items t
UNION ALL
SELECT 'cafe_combos'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.cafe_combos t
UNION ALL
SELECT 'cafe_order_lines'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.cafe_order_lines t
UNION ALL
SELECT 'cafe_settings'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.cafe_settings t
UNION ALL
SELECT 'cafe_expenses'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.cafe_expenses t
UNION ALL
SELECT 'cafe_stock_movements'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.cafe_stock_movements t
UNION ALL
SELECT 'daily_counters'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.daily_counters t
UNION ALL
SELECT 'marmitex_weeks'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.marmitex_weeks t
UNION ALL
SELECT 'marmitex_items'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.marmitex_items t
UNION ALL
SELECT 'marmitex_orders'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.marmitex_orders t
UNION ALL
SELECT 'marmitex_order_lines'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.marmitex_order_lines t
UNION ALL
SELECT 'marmitex_cafe_retiradas'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.marmitex_cafe_retiradas t
UNION ALL
SELECT 'staff_roles'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.staff_roles t
UNION ALL
SELECT 'stripe_events'::text AS source_table,count(*)::bigint AS row_count,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb)::text) AS checksum FROM public.stripe_events t) SELECT coalesce(live.source_table,snapshot.source_table) AS source_table,live.row_count AS live_rows,snapshot.row_count AS backup_rows,coalesce(live.checksum=snapshot.checksum,false) AS unchanged FROM live FULL JOIN snapshot USING(source_table) ORDER BY 1;
