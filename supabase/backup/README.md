# Todduo Supabase backend backup

Portable backend snapshot of Todduo from the shared Supabase project.

## Included
- 3 public tables, constraints, indexes, RLS enablement, role grants and 21 public RPC functions plus the private helper `private.tod_build_followups`.
- Production data: 33 rooms, 121 chat messages and 3 challenge records.
- The `prepare-prompt` Edge Function source is in `supabase/functions/prepare-prompt/index.ts`.
- No Todduo-specific Storage buckets or Storage objects were found in the source project.

## Security
This repository is public. Production room data, room-token hashes, chat text and media attachments are encrypted with PGP symmetric AES-256 before being committed. The decryption key is not stored in this repository. Keep the key supplied separately by the project owner in a password manager. Never commit it.

The Gemini API key cannot be exported from the source project and is not included. Supply your own `GEMINI_API_KEY` in the destination project.

## One-click restore through GitHub Actions
1. Create a new Supabase project in the destination Supabase account.
2. In this repository, open **Settings → Secrets and variables → Actions** and add:
   - `SUPABASE_DB_URL` — destination Postgres connection string from the Supabase Connect panel.
   - `SUPABASE_PROJECT_REF` — destination project reference.
   - `SUPABASE_ACCESS_TOKEN` — a Supabase Personal Access Token for the destination account.
   - `TOD_BACKUP_KEY` — the private decryption key supplied separately by the project owner.
   - `GEMINI_API_KEY` — your Gemini API key.
3. Open **Actions → Restore Todduo Supabase Backend → Run workflow**.
4. Type `INSTALL` into the confirmation input and run it.

The workflow restores schema and encrypted production data, deploys `prepare-prompt` with JWT verification disabled (the function validates the Todduo room token itself), and configures the Gemini secret.

## Manual restore
From the repository root, with PostgreSQL client, Supabase CLI and a logged-in Supabase account available:

```bash
export SUPABASE_DB_URL='postgresql://...'
export SUPABASE_PROJECT_REF='your-new-project-ref'
export SUPABASE_ACCESS_TOKEN='your-supabase-access-token'
export TOD_BACKUP_KEY='the-private-backup-key'
export GEMINI_API_KEY='your-gemini-api-key'
bash supabase/backup/install.sh
```

Run only against a fresh destination project. Do not use `supabase db push` for this snapshot: the existing historical migration is incremental; `schema.sql` is the self-contained baseline.

## Backup inventory
- `schema.sql`: standalone schema, policies, functions, triggers, indexes and grants.
- `encrypted-data/`: encrypted production data chunks.
- `restore-data.sql`: ordered restore script and identity-sequence repair.
- `install.sh`: manual installation helper.
