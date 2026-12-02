# Truth or Dare ❤️

A private, two-player Truth or Dare web app for couples. Built as a static web app with Supabase RPC-backed rooms.

## Current features
- Create a six-character private room and invite a partner by link or code.
- Two players can join from separate phones.
- Players take turns choosing Truth or Dare.
- Host-only challenge editor for private Truth and Dare lists.
- Only the selected prompt is returned to the guest; challenge tables are not directly readable through the public API.
- Room access uses random browser-generated tokens; only SHA-256 token hashes are stored in the database.
- The app polls room state every 1.6 seconds so both phones stay in sync.

## Backend
Supabase project: `howlgoylhbuorzlojpaj`

Database migration: `create_secure_truth_or_dare_rooms`

Tables:
- `public.tod_rooms`
- `public.tod_challenges`

Both tables have Row Level Security enabled and direct table access revoked for browser roles. The app uses token-checking SECURITY DEFINER RPC functions for room actions. These functions are intentionally executable by the unauthenticated `anon` role because players do not need accounts; every call validates a high-entropy room token. Supabase security lint may flag public execution of SECURITY DEFINER functions; do not remove the token checks or grant direct table access.

## Deploy
This is a static site. Import this repository into Vercel and deploy with:
- Framework preset: Other
- Build command: leave empty
- Output directory: `.`

The app is configured with the Supabase project URL and publishable key. A publishable key is designed for frontend use; never put a Supabase service-role/secret key in this repository.

## Test
Open the deployed site on one phone, create a room, then open the invite link on another phone and join. Confirm turns alternate and that the guest cannot access the host's full challenge list.
