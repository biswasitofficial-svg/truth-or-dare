\set ON_ERROR_STOP on
-- Run from the repository root with:
-- psql "$SUPABASE_DB_URL" -v backup_key="$TOD_BACKUP_KEY" -f supabase/backup/restore-data.sql
BEGIN;
\i supabase/backup/encrypted-data/01_tod_rooms_01.sql
\i supabase/backup/encrypted-data/02_tod_rooms_02.sql
\i supabase/backup/encrypted-data/03_tod_rooms_03.sql
\i supabase/backup/encrypted-data/04_tod_challenges_01.sql
\i supabase/backup/encrypted-data/05_tod_messages_01.sql
\i supabase/backup/encrypted-data/06_tod_messages_02.sql
\i supabase/backup/encrypted-data/07_tod_messages_03.sql
\i supabase/backup/encrypted-data/08_tod_messages_04.sql
SELECT setval(pg_get_serial_sequence('public.tod_challenges','id'), COALESCE((SELECT max(id) FROM public.tod_challenges),1), EXISTS(SELECT 1 FROM public.tod_challenges));
SELECT setval(pg_get_serial_sequence('public.tod_messages','id'), COALESCE((SELECT max(id) FROM public.tod_messages),1), EXISTS(SELECT 1 FROM public.tod_messages));
COMMIT;
