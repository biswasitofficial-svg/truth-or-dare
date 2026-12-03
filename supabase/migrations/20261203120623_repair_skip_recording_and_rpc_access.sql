-- Repair turn skipping and recording compatibility.
-- Public RPC execution is intentionally limited to anon: this app uses short-lived
-- random room tokens and validates those tokens inside every SECURITY DEFINER RPC.

CREATE OR REPLACE FUNCTION public.tod_skip_turn(p_code text, p_token text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
DECLARE
  r public.tod_rooms%rowtype;
  v_hash bytea;
  v_role text;
  v_next text;
BEGIN
  IF p_code IS NULL OR p_token IS NULL THEN
    RAISE EXCEPTION 'Room access denied';
  END IF;
  v_hash := extensions.digest(convert_to(p_token, 'UTF8'), 'sha256');
  SELECT * INTO r
  FROM public.tod_rooms
  WHERE code = upper(trim(p_code))
    AND (host_token_hash = v_hash OR guest_token_hash = v_hash)
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Room access denied'; END IF;

  v_role := CASE WHEN r.host_token_hash = v_hash THEN 'host' ELSE 'guest' END;
  IF NOT r.game_started OR r.guest_name IS NULL THEN RAISE EXCEPTION 'The game is not ready'; END IF;
  IF r.phase <> 'answering' OR r.current_prompt IS NULL THEN RAISE EXCEPTION 'There is no active challenge to skip'; END IF;
  IF r.current_turn <> v_role THEN RAISE EXCEPTION 'Only the player taking this turn can skip it'; END IF;
  IF r.answer_submitted THEN RAISE EXCEPTION 'This turn has already been submitted'; END IF;

  v_next := CASE WHEN v_role = 'host' THEN 'guest' ELSE 'host' END;
  UPDATE public.tod_rooms
  SET host_skips = host_skips + CASE WHEN v_role = 'host' THEN 1 ELSE 0 END,
      guest_skips = guest_skips + CASE WHEN v_role = 'guest' THEN 1 ELSE 0 END,
      current_turn = v_next,
      round_no = round_no + CASE WHEN v_role = 'guest' THEN 1 ELSE 0 END,
      current_type = NULL, current_prompt = NULL, current_prompt_bn = NULL,
      current_answer = NULL, answer_submitted = false,
      evidence_data = NULL, evidence_mime = NULL, evidence_kind = NULL, evidence_id = NULL,
      challenge_options = '[]'::jsonb, phase = 'choose_type', updated_at = now()
  WHERE id = r.id;

  RETURN jsonb_build_object('ok', true, 'skipped_by', v_role, 'next_turn', v_next);
END
$function$;

CREATE OR REPLACE FUNCTION public.tod_upload_evidence(
  p_code text, p_token text, p_data text, p_mime text, p_kind text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
DECLARE
  r public.tod_rooms%rowtype;
  v_hash bytea;
  v_role text;
  v_id uuid;
  v_mime text;
BEGIN
  IF p_code IS NULL OR p_token IS NULL THEN RAISE EXCEPTION 'Room access denied'; END IF;
  v_hash := extensions.digest(convert_to(p_token, 'UTF8'), 'sha256');
  SELECT * INTO r
  FROM public.tod_rooms
  WHERE code = upper(trim(p_code))
    AND (host_token_hash = v_hash OR guest_token_hash = v_hash)
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Room access denied'; END IF;

  v_role := CASE WHEN r.host_token_hash = v_hash THEN 'host' ELSE 'guest' END;
  IF r.current_turn <> v_role OR r.phase <> 'answering' OR r.current_type <> 'dare' THEN
    RAISE EXCEPTION 'Evidence can only be added during your Dare turn';
  END IF;

  v_mime := lower(split_part(coalesce(p_mime, ''), ';', 1));
  IF p_kind = 'audio' AND v_mime NOT IN ('audio/webm', 'audio/mp4', 'audio/ogg') THEN
    RAISE EXCEPTION 'Unsupported audio recording format: %', v_mime;
  ELSIF p_kind = 'video' AND v_mime NOT IN ('video/webm', 'video/mp4') THEN
    RAISE EXCEPTION 'Unsupported video recording format: %', v_mime;
  ELSIF p_kind NOT IN ('audio', 'video') THEN
    RAISE EXCEPTION 'Unsupported recording type';
  END IF;

  IF p_data IS NULL OR char_length(p_data) > 3500000 OR p_data NOT LIKE 'data:%;base64,%' THEN
    RAISE EXCEPTION 'Recording is too large (maximum about 2.5 MB) or invalid';
  END IF;

  v_id := gen_random_uuid();
  UPDATE public.tod_rooms
  SET evidence_data = p_data, evidence_mime = v_mime, evidence_kind = p_kind,
      evidence_id = v_id, updated_at = now()
  WHERE id = r.id;

  RETURN jsonb_build_object('ok', true, 'kind', p_kind, 'evidence_id', v_id, 'mime', v_mime);
END
$function$;

REVOKE EXECUTE ON FUNCTION public.tod_skip_turn(text, text) FROM PUBLIC, authenticated;
GRANT EXECUTE ON FUNCTION public.tod_skip_turn(text, text) TO anon;

DO $permissions$
DECLARE fn record;
BEGIN
  FOR fn IN
    SELECT p.oid::regprocedure AS signature
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname IN (
        'tod_create_room', 'tod_join_room', 'tod_get_room', 'tod_get_challenges',
        'tod_save_challenges', 'tod_set_environment', 'tod_start_game',
        'tod_select_type', 'tod_select_prompt', 'tod_submit_answer',
        'tod_finish_turn', 'tod_upload_evidence', 'tod_get_evidence',
        'tod_send_message', 'tod_get_chat_attachment', 'tod_skip_turn'
      )
  LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, authenticated', fn.signature);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon', fn.signature);
  END LOOP;
END
$permissions$;

REVOKE EXECUTE ON FUNCTION public.tod_choose_challenge(text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.tod_next_turn(text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.rls_auto_enable() FROM PUBLIC, anon, authenticated;
