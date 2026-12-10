#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
: "${SUPABASE_DB_URL:?Set SUPABASE_DB_URL to the new Supabase Postgres connection string}"
: "${TOD_BACKUP_KEY:?Set TOD_BACKUP_KEY to the private backup key supplied by the project owner}"
: "${SUPABASE_PROJECT_REF:?Set SUPABASE_PROJECT_REF to the new Supabase project ref}"
: "${SUPABASE_ACCESS_TOKEN:?Set SUPABASE_ACCESS_TOKEN before deploying the Edge Function}"
: "${GEMINI_API_KEY:?Set GEMINI_API_KEY before deploying the Edge Function}"
psql "$SUPABASE_DB_URL" -v ON_ERROR_STOP=1 -f "$ROOT/supabase/backup/schema.sql"
psql "$SUPABASE_DB_URL" -v ON_ERROR_STOP=1 -v backup_key="$TOD_BACKUP_KEY" -f "$ROOT/supabase/backup/restore-data.sql"
supabase login --token "$SUPABASE_ACCESS_TOKEN"
supabase functions deploy prepare-prompt --project-ref "$SUPABASE_PROJECT_REF" --no-verify-jwt
supabase secrets set GEMINI_API_KEY="$GEMINI_API_KEY" --project-ref "$SUPABASE_PROJECT_REF"
echo "Todduo backend schema, data, and prepare-prompt function installed."
