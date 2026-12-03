# Two Hearts — Truth or Dare ❤️

A minimal, private, bilingual two-player Truth or Dare experience for couples.

## Experience
- Create a private room and invite a partner by link or six-character code.
- English challenge text with a natural Bangla subtitle.
- Host-only bilingual Truth and Dare lists. The guest receives only the selected prompt, never the private list or its source.
- Indoor, outdoor, and public-place environments with matching curated fallback recommendations.
- Live turn sync, Truth answer count, accepted/completed Dare counts, and skips.
- Consent-first flow: every active challenge can be skipped.
- Final reveal compares completed dares and suggests a small gift from the other player.

## Backend
Supabase project: `howlgoylhbuorzlojpaj`

Tables: `public.tod_rooms`, `public.tod_challenges`

Room access uses random browser-generated tokens; only SHA-256 hashes are stored. Direct table access remains revoked for browser roles. Token-checking SECURITY DEFINER RPC functions expose only the current selected prompt to both players. The host-only `tod_get_challenges` function protects the full private list.

## Recommendations
The current recommendations are curated bilingual fallback prompts selected for the chosen environment. A live generative AI provider is not configured yet; do not describe this version as AI-generated.

## Deploy
Static site, Vercel Framework Preset: Other. Build command empty; output directory `.`.
The Supabase publishable key is intended for frontend use. Never add a service-role or secret key to browser code.

## Test
Create a room on one device and join from a second device. Verify turn changes, English/Bangla prompt sync, and that the guest cannot read host challenge lists.
