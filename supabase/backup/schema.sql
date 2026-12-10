-- TOD backend schema backup. Apply to a fresh Supabase project.
BEGIN;
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
CREATE TABLE IF NOT EXISTS public.tod_rooms (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  code text NOT NULL,
  host_name text NOT NULL,
  guest_name text,
  host_token_hash bytea NOT NULL,
  guest_token_hash bytea,
  current_turn text DEFAULT 'host'::text NOT NULL,
  round_no integer DEFAULT 1 NOT NULL,
  current_type text,
  current_prompt text,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  environment text DEFAULT 'indoor'::text NOT NULL,
  current_prompt_bn text,
  host_truth_answers integer DEFAULT 0 NOT NULL,
  guest_truth_answers integer DEFAULT 0 NOT NULL,
  host_dares_accepted integer DEFAULT 0 NOT NULL,
  guest_dares_accepted integer DEFAULT 0 NOT NULL,
  host_dares_completed integer DEFAULT 0 NOT NULL,
  guest_dares_completed integer DEFAULT 0 NOT NULL,
  host_skips integer DEFAULT 0 NOT NULL,
  guest_skips integer DEFAULT 0 NOT NULL,
  game_started boolean DEFAULT false NOT NULL,
  phase text DEFAULT 'choose_type'::text NOT NULL,
  challenge_options jsonb DEFAULT '[]'::jsonb NOT NULL,
  current_answer text,
  answer_submitted boolean DEFAULT false NOT NULL,
  evidence_data text,
  evidence_mime text,
  evidence_kind text,
  evidence_id uuid,
  game_style text DEFAULT 'friendly'::text NOT NULL,
  game_interests text[] DEFAULT '{}'::text[] NOT NULL,
  question_history text[] DEFAULT '{}'::text[] NOT NULL,
  question_day date,
  host_game_style text,
  guest_game_style text,
  host_game_interests text[] DEFAULT '{}'::text[] NOT NULL,
  guest_game_interests text[] DEFAULT '{}'::text[] NOT NULL,
  last_reaction text,
  last_reaction_by text,
  last_reaction_round integer,
  last_reaction_at timestamp with time zone,
  followup_prompt text,
  followup_answer text,
  followup_topic text,
  followup_depth integer DEFAULT 0 NOT NULL,
  CONSTRAINT tod_rooms_code_key UNIQUE (code),
  CONSTRAINT tod_rooms_current_turn_check CHECK (current_turn = ANY (ARRAY['host'::text, 'guest'::text])),
  CONSTRAINT tod_rooms_current_type_check CHECK (current_type = ANY (ARRAY['truth'::text, 'dare'::text])),
  CONSTRAINT tod_rooms_game_style_check CHECK (game_style = ANY (ARRAY['friendly'::text, 'couple'::text])),
  CONSTRAINT tod_rooms_pkey PRIMARY KEY (id)
);

CREATE TABLE IF NOT EXISTS public.tod_challenges (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  room_id uuid NOT NULL,
  challenge_type text NOT NULL,
  prompt text NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  prompt_bn text DEFAULT ''::text NOT NULL,
  interest text DEFAULT 'everyday'::text NOT NULL,
  stage text DEFAULT 'warmup'::text NOT NULL,
  CONSTRAINT tod_challenges_challenge_type_check CHECK (challenge_type = ANY (ARRAY['truth'::text, 'dare'::text])),
  CONSTRAINT tod_challenges_pkey PRIMARY KEY (id),
  CONSTRAINT tod_challenges_prompt_check CHECK (char_length(prompt) >= 1 AND char_length(prompt) <= 500),
  CONSTRAINT tod_challenges_room_id_fkey FOREIGN KEY (room_id) REFERENCES tod_rooms(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS public.tod_messages (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  room_id uuid NOT NULL,
  sender_role text NOT NULL,
  body text NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  attachment_id uuid,
  attachment_data text,
  attachment_mime text,
  attachment_kind text,
  CONSTRAINT tod_messages_body_check CHECK (char_length(body) <= 2000 AND (char_length(body) >= 1 OR attachment_id IS NOT NULL)),
  CONSTRAINT tod_messages_pkey PRIMARY KEY (id),
  CONSTRAINT tod_messages_room_id_fkey FOREIGN KEY (room_id) REFERENCES tod_rooms(id) ON DELETE CASCADE,
  CONSTRAINT tod_messages_sender_role_check CHECK (sender_role = ANY (ARRAY['host'::text, 'guest'::text]))
);

CREATE INDEX tod_challenges_room_type_idx ON public.tod_challenges USING btree (room_id, challenge_type);
CREATE INDEX tod_messages_room_created_idx ON public.tod_messages USING btree (room_id, created_at DESC);

ALTER TABLE public.tod_challenges ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tod_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tod_rooms ENABLE ROW LEVEL SECURITY;



CREATE OR REPLACE FUNCTION public.tod_choose_challenge(p_code text, p_token text, p_type text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare r public.tod_rooms%rowtype; v_role text; v_prompt text; v_prompt_bn text; v_defaults jsonb;
begin
 if p_type not in ('truth','dare') then raise exception 'Choose Truth or Dare'; end if;
 select * into r from public.tod_rooms where code=upper(trim(p_code))
 and (host_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256') or guest_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256'));
 if not found then raise exception 'Room access denied'; end if;
 v_role:=case when r.host_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256') then 'host' else 'guest' end;
 if r.guest_name is null then raise exception 'Waiting for your partner'; end if;
 if r.current_turn<>v_role then raise exception 'Wait for your turn'; end if;
 if r.current_prompt is not null then raise exception 'Finish or skip the current challenge first'; end if;
 select prompt,prompt_bn into v_prompt,v_prompt_bn from public.tod_challenges
 where room_id=r.id and challenge_type=p_type order by random() limit 1;
 if v_prompt is null then
  if p_type='truth' then
   v_defaults:=case r.environment
    when 'outdoor' then '[{"en":"What place would you love for us to explore together?","bn":"আমরা দুজন মিলে কোন জায়গাটি ঘুরে দেখতে চাইবে?"},{"en":"What is your favourite memory of us outside?","bn":"বাইরে একসঙ্গে কাটানো আমাদের কোন স্মৃতিটি তোমার প্রিয়?"},{"en":"What little adventure should we try next?","bn":"পরেরবার আমরা কোন ছোট্ট অ্যাডভেঞ্চারটি করতে পারি?"}]'::jsonb
    when 'public' then '[{"en":"What is one thing I do that always makes you smile?","bn":"আমার কোন কাজটি তোমার মুখে সবসময় হাসি ফোটায়?"},{"en":"What was the first detail you noticed about me?","bn":"আমার কোন বিষয়টি তুমি প্রথম খেয়াল করেছিলে?"},{"en":"Which song reminds you of us?","bn":"কোন গানটি তোমাকে আমাদের কথা মনে করিয়ে দেয়?"}]'::jsonb
    else '[{"en":"What was your first impression of me?","bn":"আমাকে প্রথম দেখার পর তোমার কী ধারণা হয়েছিল?"},{"en":"When do you feel most loved?","bn":"কখন তোমার সবচেয়ে বেশি ভালোবাসা অনুভব হয়?"},{"en":"What is your favourite memory of us?","bn":"আমাদের কোন স্মৃতিটি তোমার সবচেয়ে প্রিয়?"},{"en":"What is one dream you want us to share?","bn":"আমাদের দুজনের একসঙ্গে পূরণ করতে চাওয়া একটি স্বপ্ন কী?"}]'::jsonb end;
  else
   v_defaults:=case r.environment
    when 'outdoor' then '[{"en":"Take a short walk together and tell me one thing you love about this place.","bn":"একসঙ্গে একটু হাঁটো এবং এই জায়গার তোমার ভালো লাগা একটি বিষয় বলো।"},{"en":"Find something beautiful nearby and take a cute photo together.","bn":"কাছাকাছি সুন্দর কিছু খুঁজে একসঙ্গে একটি মিষ্টি ছবি তোলো।"}]'::jsonb
    when 'public' then '[{"en":"Give me your sweetest compliment in a whisper.","bn":"ফিসফিস করে আমাকে তোমার সবচেয়ে সুন্দর প্রশংসাটি করো।"},{"en":"Make me smile without making a sound.","bn":"কোনো শব্দ না করে আমাকে হাসানোর চেষ্টা করো।"}]'::jsonb
    else '[{"en":"Give me your sweetest compliment.","bn":"আমাকে তোমার সবচেয়ে সুন্দর প্রশংসাটি করো।"},{"en":"Send me a sweet voice message.","bn":"আমাকে একটি মিষ্টি ভয়েস মেসেজ পাঠাও।"},{"en":"Dedicate a romantic song to me.","bn":"আমাকে একটি রোমান্টিক গান উৎসর্গ করো।"},{"en":"Hold my hand and tell me one thing you love about us.","bn":"আমার হাত ধরে আমাদের সম্পর্কের একটি প্রিয় দিক বলো।"}]'::jsonb end;
  end if;
  select x->>'en',x->>'bn' into v_prompt,v_prompt_bn from jsonb_array_elements(v_defaults) x order by random() limit 1;
 end if;
 update public.tod_rooms set current_type=p_type,current_prompt=v_prompt,current_prompt_bn=coalesce(v_prompt_bn,''),
 host_dares_accepted=host_dares_accepted+case when p_type='dare' and v_role='host' then 1 else 0 end,
 guest_dares_accepted=guest_dares_accepted+case when p_type='dare' and v_role='guest' then 1 else 0 end,
 updated_at=now() where id=r.id;
 return jsonb_build_object('type',p_type,'prompt',v_prompt,'prompt_bn',coalesce(v_prompt_bn,''));
end $function$


CREATE OR REPLACE FUNCTION public.tod_create_room(p_name text, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare v_code text; v_id uuid;
begin
  if p_name is null or char_length(trim(p_name)) not between 1 and 32
     or p_token is null or char_length(p_token) < 32 then
    raise exception 'Name or secure token is invalid';
  end if;
  loop
    v_code := upper(substr(md5(random()::text || clock_timestamp()::text || gen_random_uuid()::text),1,6));
    exit when not exists(select 1 from public.tod_rooms where code = v_code);
  end loop;
  insert into public.tod_rooms(code,host_name,host_token_hash)
  values(v_code,trim(p_name),extensions.digest(convert_to(p_token,'UTF8'),'sha256'))
  returning id into v_id;
  return jsonb_build_object('code',v_code,'role','host');
end $function$


CREATE OR REPLACE FUNCTION public.tod_finish_turn(p_code text, p_token text, p_outcome text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare
 r public.tod_rooms%rowtype;
 v_role text;
 v_hash bytea;
 v_actor text;
begin
 if p_outcome not in ('truth_answered','dare_completed') then
  raise exception 'Invalid result';
 end if;
 v_hash:=extensions.digest(convert_to(p_token,'UTF8'),'sha256');
 select * into r from public.tod_rooms
 where code=upper(trim(p_code))
 and (host_token_hash=v_hash or guest_token_hash=v_hash)
 for update;
 if not found then raise exception 'Room access denied'; end if;
 v_role:=case when r.host_token_hash=v_hash then 'host' else 'guest' end;
 v_actor:=r.current_turn;
 if r.phase<>'answering' or r.current_prompt is null then
  raise exception 'There is no answer to reveal';
 end if;
 if v_role=r.current_turn then
  raise exception 'Wait for your partner to reveal the answer';
 end if;
 if not r.answer_submitted or r.current_answer is null then
  raise exception 'Your partner has not submitted an answer yet';
 end if;
 if (p_outcome='truth_answered' and r.current_type<>'truth')
 or (p_outcome='dare_completed' and r.current_type<>'dare') then
  raise exception 'Result does not match challenge';
 end if;
 update public.tod_rooms set
  host_truth_answers=host_truth_answers+case when v_actor='host' and p_outcome='truth_answered' then 1 else 0 end,
  guest_truth_answers=guest_truth_answers+case when v_actor='guest' and p_outcome='truth_answered' then 1 else 0 end,
  host_dares_completed=host_dares_completed+case when v_actor='host' and p_outcome='dare_completed' then 1 else 0 end,
  guest_dares_completed=guest_dares_completed+case when v_actor='guest' and p_outcome='dare_completed' then 1 else 0 end,
  current_turn=v_role,
  round_no=round_no+case when v_actor='guest' then 1 else 0 end,
  current_type=null,current_prompt=null,current_prompt_bn=null,current_answer=null,
  answer_submitted=false,evidence_data=null,evidence_mime=null,evidence_kind=null,evidence_id=null,
  challenge_options='[]'::jsonb,phase='choose_type',updated_at=now()
 where id=r.id;
 return jsonb_build_object('ok',true,'next_turn',v_role,'revealed_player',v_actor);
end
$function$


CREATE OR REPLACE FUNCTION public.tod_get_challenges(p_code text, p_token text, p_type text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare r public.tod_rooms%rowtype; v_items jsonb;
begin
 if p_type not in ('truth','dare') then raise exception 'Invalid challenge type'; end if;
 select * into r from public.tod_rooms where code=upper(trim(p_code))
 and host_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256');
 if not found then raise exception 'Only the host can view private challenges'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('en',prompt,'bn',prompt_bn) order by id),'[]'::jsonb)
 into v_items from public.tod_challenges where room_id=r.id and challenge_type=p_type;
 return v_items;
end $function$


CREATE OR REPLACE FUNCTION public.tod_get_chat_attachment(p_code text, p_token text, p_message_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare r public.tod_rooms%rowtype;v_hash bytea;m public.tod_messages%rowtype;
begin
 v_hash:=extensions.digest(convert_to(p_token,'UTF8'),'sha256');
 select * into r from public.tod_rooms where code=upper(trim(p_code)) and (host_token_hash=v_hash or guest_token_hash=v_hash);
 if not found then raise exception 'Room access denied';end if;
 select * into m from public.tod_messages where id=p_message_id and room_id=r.id;
 if not found or m.attachment_id is null then raise exception 'Attachment not found';end if;
 return jsonb_build_object('attachment_id',m.attachment_id,'attachment_data',m.attachment_data,'attachment_mime',m.attachment_mime,'attachment_kind',m.attachment_kind);
end $function$


CREATE OR REPLACE FUNCTION public.tod_get_evidence(p_code text, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare r public.tod_rooms%rowtype; v_hash bytea;
begin
 v_hash:=extensions.digest(convert_to(p_token,'UTF8'),'sha256');
 select * into r from public.tod_rooms where code=upper(trim(p_code)) and (host_token_hash=v_hash or guest_token_hash=v_hash);
 if not found then raise exception 'Room access denied'; end if;
 if r.evidence_data is null then return jsonb_build_object('evidence_data',null); end if;
 return jsonb_build_object('evidence_id',r.evidence_id,'evidence_data',r.evidence_data,'evidence_mime',r.evidence_mime,'evidence_kind',r.evidence_kind);
end $function$


CREATE OR REPLACE FUNCTION public.tod_get_room(p_code text, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$ declare r public.tod_rooms%rowtype; v_hash bytea; v_role text; v_options jsonb:='[]'::jsonb; v_messages jsonb; begin if p_token is null then raise exception 'Access denied'; end if; v_hash:=extensions.digest(convert_to(p_token,'UTF8'),'sha256'); select * into r from public.tod_rooms where code=upper(trim(p_code)) and (host_token_hash=v_hash or guest_token_hash=v_hash); if not found then raise exception 'Room not found or access denied'; end if; v_role:=case when r.host_token_hash=v_hash then 'host' else 'guest' end; if r.phase='choose_prompt' then v_options:=r.challenge_options; end if; select coalesce(jsonb_agg(jsonb_build_object('id',q.id,'sender_role',q.sender_role,'body',q.body,'created_at',q.created_at,'attachment_id',q.attachment_id,'attachment_kind',q.attachment_kind) order by q.created_at),'[]'::jsonb) into v_messages from (select id,sender_role,body,created_at,attachment_id,attachment_kind from public.tod_messages where room_id=r.id order by created_at desc limit 40)q; return jsonb_build_object('code',r.code,'host_name',r.host_name,'guest_name',r.guest_name,'current_turn',r.current_turn,'round_no',r.round_no,'current_type',r.current_type,'current_prompt',case when r.phase='answering' then r.current_prompt else null end,'current_prompt_bn',case when r.phase='answering' then coalesce(r.current_prompt_bn,'') else '' end,'current_answer',case when r.answer_submitted then r.current_answer else null end,'answer_submitted',r.answer_submitted,'evidence_id',r.evidence_id,'evidence_kind',r.evidence_kind,'challenge_options',v_options,'phase',r.phase,'game_started',r.game_started,'environment',r.environment,'game_style',case when r.host_game_style='couple' and r.guest_game_style='couple' then 'couple' else 'friendly' end,'game_interests',to_jsonb(array(select distinct z from unnest(r.host_game_interests||r.guest_game_interests) z)),'my_game_style',case when v_role='host' then r.host_game_style else r.guest_game_style end,'my_game_interests',to_jsonb(case when v_role='host' then r.host_game_interests else r.guest_game_interests end),'host_preferences_set',r.host_game_style is not null,'guest_preferences_set',r.guest_game_style is not null,'host_game_style',r.host_game_style,'guest_game_style',r.guest_game_style,'daily_pattern',case ((r.round_no-1+extract(doy from now())::int) % 4) when 0 then 'Warm-up' when 1 then 'Curiosity' when 2 then 'Playful' else 'Deep dive' end,'role',v_role,'is_my_turn',(r.current_turn=v_role),'is_prompt_picker',(r.phase='choose_prompt' and v_role<>r.current_turn),'partner_reaction',case when r.last_reaction is not null and r.last_reaction_round=r.round_no and r.last_reaction_at>now()-interval '15 seconds' and r.last_reaction_by<>v_role and r.current_turn=v_role then jsonb_build_object('emoji',r.last_reaction,'by',r.last_reaction_by,'round',r.last_reaction_round,'at',extract(epoch from r.last_reaction_at)) else null end,'ready',(r.guest_name is not null),'messages',v_messages,'scores',jsonb_build_object('host',jsonb_build_object('truth',r.host_truth_answers,'accepted',r.host_dares_accepted,'completed',r.host_dares_completed,'skips',r.host_skips),'guest',jsonb_build_object('truth',r.guest_truth_answers,'accepted',r.guest_dares_accepted,'completed',r.guest_dares_completed,'skips',r.guest_skips)),'updated_at',r.updated_at); end $function$


CREATE OR REPLACE FUNCTION public.tod_join_room(p_code text, p_name text, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare v_id uuid;
begin
  if p_name is null or char_length(trim(p_name)) not between 1 and 32
     or p_token is null or char_length(p_token) < 32 then
    raise exception 'Name or secure token is invalid';
  end if;
  update public.tod_rooms
  set guest_name=trim(p_name), guest_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256'), updated_at=now()
  where code=upper(trim(p_code)) and guest_token_hash is null
  returning id into v_id;
  if v_id is null then raise exception 'Room not found or already has a partner'; end if;
  return jsonb_build_object('ok',true,'role','guest');
end $function$


CREATE OR REPLACE FUNCTION public.tod_next_turn(p_code text, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare r public.tod_rooms%rowtype; v_role text; v_next text;
begin
  select * into r from public.tod_rooms
  where code=upper(trim(p_code))
    and (host_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256')
      or guest_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256'));
  if not found then raise exception 'Room access denied'; end if;
  v_role := case when r.host_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256') then 'host' else 'guest' end;
  if r.current_turn <> v_role then raise exception 'Wait for your turn'; end if;
  v_next := case when v_role='host' then 'guest' else 'host' end;
  update public.tod_rooms set current_turn=v_next,
    round_no=round_no + case when v_role='guest' then 1 else 0 end,
    current_type=null,current_prompt=null,updated_at=now()
  where id=r.id;
  return jsonb_build_object('ok',true,'next_turn',v_next);
end $function$


CREATE OR REPLACE FUNCTION public.tod_rooms_context_trigger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_answer text;
 v_topic text;
begin
 if old.phase='answering'
    and old.answer_submitted is true
    and old.current_type='truth'
    and new.phase='choose_type'
    and new.current_prompt is null then
  v_answer:=lower(coalesce(old.current_answer,''));
  v_topic:=case
   when v_answer ~ '(মুভি|সিনেমা|চায়ের|চা([[:space:][:punct:]]|$)|কফি|ক্যাফে|বৃষ্টি|চাঁদনী|রাত|movie|film|tea|coffee)' then 'cozy_evening'
   when v_answer ~ '(পাশের জন|পাশের মানুষ|তার সাথে সব|বিশেষ কিছু|খেয়াল|মনোযোগ|কাছে থাকতে|পাশে|একসাথে|এক সঙ্গে|একান্ত|special|person beside|pay attention|together|beside)' then 'connection'
   when v_answer ~ '(গান|সুর|মিউজিক|গাইতে|music|song)' then 'music'
   when v_answer ~ '(ভ্রমণ|ঘুরতে|ট্রিপ|সমুদ্র|পাহাড়|travel|trip|beach|mountain)' then 'travel'
   when v_answer ~ '(খাবার|রান্না|খেতে|বিরিয়ানি|পিজ্জা|food|cook|eat)' then 'food'
   else 'everyday'
  end;
  new.followup_prompt:=old.current_prompt_bn;
  new.followup_answer:=old.current_answer;
  new.followup_topic:=v_topic;
  new.followup_depth:=case when old.followup_topic=v_topic then coalesce(old.followup_depth,0)+1 else 1 end;
 end if;
 if old.phase='choose_type' and new.phase='choose_prompt' and new.current_type='truth' then
  new.challenge_options:=private.tod_build_followups(
   new.followup_prompt,new.followup_answer,new.followup_topic,new.followup_depth,new.environment
  );
 end if;
 return new;
end;
$function$


CREATE OR REPLACE FUNCTION public.tod_save_challenges(p_code text, p_token text, p_type text, p_items jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare r public.tod_rooms%rowtype; v_count integer;
begin
 if p_type not in ('truth','dare') or jsonb_typeof(p_items)<>'array' then raise exception 'Invalid challenge list'; end if;
 select * into r from public.tod_rooms where code=upper(trim(p_code))
 and host_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256');
 if not found then raise exception 'Only the host can manage challenges'; end if;
 if jsonb_array_length(p_items)>100 then raise exception 'Maximum 100 challenges'; end if;
 if exists(select 1 from jsonb_array_elements(p_items) x
   where char_length(trim(coalesce(x->>'en',x#>>'{}',''))) not between 1 and 500
   or char_length(coalesce(x->>'bn',''))>500) then raise exception 'Each challenge needs English text (1–500 characters) and Bengali subtitle (up to 500 characters)'; end if;
 delete from public.tod_challenges where room_id=r.id and challenge_type=p_type;
 insert into public.tod_challenges(room_id,challenge_type,prompt,prompt_bn)
 select r.id,p_type,trim(coalesce(x->>'en',x#>>'{}')),coalesce(x->>'bn','')
 from jsonb_array_elements(p_items) x;
 get diagnostics v_count=row_count;
 return jsonb_build_object('saved',v_count,'type',p_type);
end $function$


CREATE OR REPLACE FUNCTION public.tod_select_prompt(p_code text, p_token text, p_index integer, p_custom_en text DEFAULT NULL::text, p_custom_bn text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare r public.tod_rooms%rowtype;v_role text;v_hash bytea;v_item jsonb;
begin
 v_hash:=extensions.digest(convert_to(p_token,'UTF8'),'sha256');
 select * into r from public.tod_rooms where code=upper(trim(p_code))
 and (host_token_hash=v_hash or guest_token_hash=v_hash) for update;
 if not found then raise exception 'Room access denied'; end if;
 v_role:=case when r.host_token_hash=v_hash then 'host' else 'guest' end;
 if not r.game_started or r.phase<>'choose_prompt' then raise exception 'There are no recommendations to choose from'; end if;
 if v_role=r.current_turn then raise exception 'The other player chooses the question'; end if;
 if p_custom_en is not null and trim(p_custom_en)<>'' then
  if (v_role='host' and r.current_turn<>'guest') or (v_role='guest' and r.current_turn<>'host') then raise exception 'Only the player choosing the challenge can send it'; end if;
  if char_length(trim(p_custom_en))>500 or char_length(coalesce(p_custom_bn,''))>500 then raise exception 'Custom question is too long'; end if;
  v_item:=jsonb_build_object('en',trim(p_custom_en),'bn',coalesce(trim(p_custom_bn),''),'custom',true);
 else
  if p_index not between 0 and 2 then raise exception 'Choose one of the three recommendations'; end if;
  v_item:=r.challenge_options->p_index;
  if v_item is null then raise exception 'That recommendation is no longer available'; end if;
 end if;
 update public.tod_rooms set current_prompt=v_item->>'en',current_prompt_bn=coalesce(v_item->>'bn',''),
 current_answer=null,answer_submitted=false,evidence_data=null,evidence_mime=null,evidence_kind=null,evidence_id=null,
 question_history=array_append(coalesce(question_history,'{}'),v_item->>'en'),
 phase='answering',updated_at=now() where id=r.id;
 return jsonb_build_object('ok',true);
end $function$


CREATE OR REPLACE FUNCTION public.tod_select_type(p_code text, p_token text, p_type text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare
 r public.tod_rooms%rowtype; v_role text; v_options jsonb; v_day date:=current_date;
 v_stage text; v_offset integer; v_interests text[];
begin
 if p_type not in ('truth','dare') then raise exception 'Choose Truth or Dare'; end if;
 select * into r from public.tod_rooms where code=upper(trim(p_code))
 and (host_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256') or guest_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256')) for update;
 if not found then raise exception 'Room access denied'; end if;
 v_role:=case when r.host_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256') then 'host' else 'guest' end;
 if not r.game_started or r.guest_name is null then raise exception 'The game is not ready'; end if;
 if r.current_turn<>v_role then raise exception 'Wait for your turn'; end if;
 if r.phase<>'choose_type' then raise exception 'Wait for the current round to finish'; end if;
 if r.question_day is distinct from v_day then
   r.question_history:='{}';
 end if;
 v_offset:=extract(doy from v_day)::int % 4;
 v_stage:=case ((r.round_no-1+v_offset)%4) when 0 then 'warmup' when 1 then 'curiosity' when 2 then 'playful' else 'deep' end;
 v_interests:=coalesce(r.game_interests,'{}');
 with bank(en,bn,interest,stage) as (
  values
  ('What kind of story, film or series can keep you hooked for hours?','কেমন গল্প, সিনেমা বা সিরিজ তোমাকে ঘণ্টার পর ঘণ্টা মুগ্ধ রাখতে পারে?','movies','warmup'),
  ('Which fictional world would you love to spend one day in?','কোন কাল্পনিক জগতে একদিন কাটাতে চাইবে?','movies','curiosity'),
  ('What makes a character instantly interesting to you?','কোন বৈশিষ্ট্য কোনো চরিত্রকে তোমার কাছে সঙ্গে সঙ্গে আকর্ষণীয় করে?','movies','playful'),
  ('If your life had a movie soundtrack, what mood would it have?','তোমার জীবনের সিনেমার সাউন্ডট্র্যাকের মুড কেমন হতো?','music','warmup'),
  ('Which song always changes your mood?','কোন গানটি তোমার মুড বদলে দিতে পারে?','music','curiosity'),
  ('What kind of music would fit our next little adventure?','আমাদের পরের ছোট্ট অ্যাডভেঞ্চারের সঙ্গে কেমন গান মানাবে?','music','playful'),
  ('What food could you happily eat every week?','কোন খাবারটি তুমি প্রতি সপ্তাহেই আনন্দ নিয়ে খেতে পারবে?','food','warmup'),
  ('If you could invent a new snack, what would be in it?','নতুন কোনো স্ন্যাকস বানালে তাতে কী কী রাখতে?','food','curiosity'),
  ('Plan a dream food tour in three stops. Where are we going?','তিনটি জায়গা নিয়ে স্বপ্নের ফুড ট্যুর সাজাও—কোথায় যাব?','food','playful'),
  ('Which place feels like your kind of escape?','কোন জায়গাটি তোমার কাছে নিজের মতো করে হারিয়ে যাওয়ার জায়গা মনে হয়?','travel','warmup'),
  ('Would you rather explore a quiet village or a buzzing city? Why?','শান্ত গ্রাম নাকি প্রাণবন্ত শহর ঘুরবে? কেন?','travel','curiosity'),
  ('Invent a tiny weekend trip with only a small bag.','একটি ছোট ব্যাগ নিয়ে ছোট্ট উইকেন্ড ট্রিপ কল্পনা করো।','travel','playful'),
  ('Which game do you never get tired of?','কোন গেমটি খেলতে কখনো বিরক্ত হও না?','gaming','warmup'),
  ('If we made a two-player game, what would its funniest rule be?','আমরা দুজন মিলে গেম বানালে সবচেয়ে মজার নিয়মটি কী হতো?','gaming','playful'),
  ('What skill would you unlock if life had game levels?','জীবন যদি গেমের লেভেল হতো, কোন স্কিলটি আনলক করতে?','gaming','deep'),
  ('Which sport or activity would you like to try just once?','কোন খেলাধুলা বা অ্যাক্টিভিটি অন্তত একবার চেষ্টা করতে চাও?','sports','warmup'),
  ('What makes a team genuinely fun to be part of?','কোন বিষয় একটি টিমের অংশ হওয়াকে সত্যিই আনন্দের করে?','sports','deep'),
  ('Show me a silly celebration for an imaginary victory.','কল্পনার কোনো জয়ের জন্য মজার একটি সেলিব্রেশন দেখাও।','sports','playful'),
  ('What is something you love making or creating?','কী তৈরি বা বানাতে তোমার সবচেয়ে ভালো লাগে?','creative','warmup'),
  ('If you could learn one creative skill overnight, what would it be?','এক রাতেই একটি সৃজনশীল দক্ষতা শিখতে পারলে কোনটি শিখতে?','creative','curiosity'),
  ('Make up a two-line story using three random objects nearby.','কাছের তিনটি এলোমেলো জিনিস দিয়ে দুই লাইনের গল্প বানাও।','creative','playful'),
  ('What small thing makes an ordinary day better for you?','কোন ছোট্ট বিষয়টি তোমার সাধারণ দিনটাকে সুন্দর করে?','everyday','warmup'),
  ('What is something you would like to get better at this month?','এই মাসে কোন বিষয়ে আরও ভালো হতে চাও?','everyday','curiosity'),
  ('Describe your ideal no-pressure day from morning to night.','কোনো চাপ ছাড়া তোমার আদর্শ দিনটি সকাল থেকে রাত পর্যন্ত বর্ণনা করো।','everyday','deep'),
  ('What is one thing you wish people asked you about more often?','মানুষ তোমাকে কোন বিষয়টি নিয়ে আরও বেশি প্রশ্ন করুক বলে চাও?','everyday','deep'),
  ('What is a tiny adventure you would say yes to today?','আজই কোন ছোট্ট অ্যাডভেঞ্চারে রাজি হয়ে যাবে?','everyday','playful'),
  ('What makes a conversation feel natural and easy for you?','কোন বিষয় কথোপকথনকে তোমার কাছে স্বাভাবিক ও সহজ করে তোলে?','everyday','deep'),
  ('What kind of memory do you want to make this year?','এই বছর কেমন স্মৃতি তৈরি করতে চাও?','everyday','deep'),
  ('If we could swap hobbies for an hour, what would you teach me?','এক ঘণ্টার জন্য শখ বদল করলে আমাকে কী শেখাবে?','everyday','curiosity'),
  ('What is a harmless unpopular opinion you will defend?','কোন নিরীহ আনপপুলার মতামতের পক্ষে তুমি দাঁড়াবে?','everyday','playful'),
  ('What is a place nearby you have always wanted to explore?','কাছাকাছি কোন জায়গাটি সবসময় ঘুরে দেখতে চেয়েছ?','travel','curiosity'),
  ('What is a simple thing you are surprisingly good at?','কোন সহজ বিষয়টিতে তুমি অবাক করার মতো ভালো?','everyday','playful'),
  ('What is a dream you have not had the chance to try yet?','এখনো চেষ্টা করার সুযোগ হয়নি—এমন কোন স্বপ্ন আছে?','everyday','deep'),
  ('What would your perfect celebration look and sound like?','তোমার আদর্শ উদযাপন দেখতে ও শুনতে কেমন হবে?','everyday','curiosity'),
  ('What is one thing you would like us to discover together?','আমরা একসঙ্গে নতুন করে কোন বিষয়টি আবিষ্কার করতে পারি?','everyday','deep')
 ),
 couple(en,bn,interest,stage) as (
  values
  ('What kind of date feels most like you?','কেমন ডেট তোমার ব্যক্তিত্বের সঙ্গে সবচেয়ে বেশি মানায়?','everyday','warmup'),
  ('Which song would you choose for a slow, happy moment together?','একসঙ্গে শান্ত সুন্দর মুহূর্তের জন্য কোন গান বেছে নেবে?','music','curiosity'),
  ('What little ritual would make ordinary days feel special?','কোন ছোট্ট অভ্যাস সাধারণ দিনগুলোকে বিশেষ করে তুলবে?','everyday','deep'),
  ('Plan a surprise date using only things already nearby.','কাছের জিনিস দিয়েই একটি সারপ্রাইজ ডেটের পরিকল্পনা করো।','creative','playful'),
  ('What kind of adventure would you love to share?','কেমন অ্যাডভেঞ্চার একসঙ্গে ভাগ করে নিতে চাইবে?','travel','curiosity'),
  ('What makes you feel truly listened to?','কোন বিষয় তোমাকে সত্যিই মন দিয়ে শোনা হচ্ছে বলে অনুভব করায়?','everyday','deep'),
  ('Choose a film for a cozy evening together—what is it?','একসঙ্গে আরামদায়ক সন্ধ্যার জন্য কোন সিনেমাটি বেছে নেবে?','movies','warmup'),
  ('Create a two-person bucket-list idea in ten seconds.','দশ সেকেন্ডে দুজনের একটি বাকেট-লিস্ট আইডিয়া তৈরি করো।','everyday','playful'),
  ('What is one new thing you would enjoy learning together?','একসঙ্গে নতুন কী শিখতে তোমার ভালো লাগবে?','creative','curiosity'),
  ('What kind of small gesture feels meaningful to you?','কেমন ছোট্ট আচরণ তোমার কাছে অর্থবহ মনে হয়?','everyday','deep'),
  ('Build a dream weekend trip for the two of you.','দুজনের জন্য স্বপ্নের উইকেন্ড ট্রিপ সাজাও।','travel','playful'),
  ('What food would you pick for a perfect shared meal?','একসঙ্গে আদর্শ খাবারের জন্য কী বেছে নেবে?','food','warmup')
 ),
 dares(en,bn,interest,stage) as (
  values
  ('Do your best impression of a movie character for ten seconds.','দশ সেকেন্ড কোনো সিনেমার চরিত্রের অনুকরণ করো।','movies','playful'),
  ('Hum a song and let the other person guess it.','একটি গানের সুর গুনগুন করো, অন্যজন অনুমান করুক।','music','warmup'),
  ('Invent a funny food review for something nearby.','কাছের কোনো কিছুর জন্য মজার ফুড রিভিউ বানাও।','food','playful'),
  ('Give a ten-second travel guide to your dream destination.','স্বপ্নের গন্তব্য নিয়ে দশ সেকেন্ডের ট্রাভেল গাইড দাও।','travel','curiosity'),
  ('Describe your favourite game like an excited sports commentator.','নিজের প্রিয় গেমটি উত্তেজিত ধারাভাষ্যকারের মতো বর্ণনা করো।','gaming','playful'),
  ('Celebrate an imaginary sports win in your own style.','নিজের মতো করে কল্পনার একটি স্পোর্টস জয় উদযাপন করো।','sports','playful'),
  ('Draw a tiny doodle of your current mood in twenty seconds.','বিশ সেকেন্ডে বর্তমান মুডের ছোট্ট ছবি আঁকো।','creative','warmup'),
  ('Make up a new handshake together.','একসঙ্গে নতুন একটি হ্যান্ডশেক বানাও।','everyday','playful'),
  ('Tell a short story using the words moon, mango and bicycle.','চাঁদ, আম ও সাইকেল শব্দ দিয়ে ছোট্ট গল্প বলো।','creative','playful'),
  ('Share a song recommendation and explain it in one sentence.','একটি গান সাজেস্ট করো এবং এক বাক্যে কারণ বলো।','music','curiosity'),
  ('Teach the other player one tiny trick or useful skill.','অন্য খেলোয়াড়কে ছোট্ট একটি কৌশল বা কাজে লাগে এমন দক্ষতা শেখাও।','everyday','curiosity'),
  ('Give a dramatic trailer voice-over for your day so far.','আজকের দিনটি নিয়ে নাটকীয় ট্রেলার ভয়েস-ওভার দাও।','everyday','playful')
 )
 , source as (
  select prompt en,prompt_bn bn,interest,stage,0 priority from public.tod_challenges where room_id=r.id and challenge_type=p_type
  union all
  select en,bn,interest,stage,case when r.game_style='couple' then 2 else 1 end from bank where p_type='truth'
  union all
  select en,bn,interest,stage,1 from couple where p_type='truth' and r.game_style='couple'
  union all
  select en,bn,interest,stage,1 from dares where p_type='dare'
 ),
 eligible as (
  select * from source
  where not (en=any(coalesce(r.question_history,'{}')))
    and (cardinality(v_interests)=0 or interest=any(v_interests) or priority=0)
 ),
 ranked as (
  select *,row_number() over(order by priority,
   case when interest=any(v_interests) then 0 else 1 end,
   case when stage=v_stage then 0 else 1 end,
   md5(en||v_day::text||r.round_no::text)) rn from eligible
 )
 select coalesce(jsonb_agg(jsonb_build_object('en',en,'bn',coalesce(bn,'')) order by rn),'[]'::jsonb)
 into v_options from ranked where rn<=3;

 if jsonb_array_length(v_options)<3 then
   update public.tod_rooms set question_history='{}',question_day=v_day where id=r.id;
   r.question_history:='{}';
   with source as (
    select prompt en,prompt_bn bn,0 priority from public.tod_challenges where room_id=r.id and challenge_type=p_type
    union all
    select en,bn,1 from (values
     ('What is one new thing you would like to try this week?','এই সপ্তাহে নতুন কী চেষ্টা করতে চাও?'),
     ('What always makes you laugh unexpectedly?','কোন বিষয়টি তোমাকে অপ্রত্যাশিতভাবে হাসায়?'),
     ('Invent a fun plan for the next free hour.','পরের অবসর এক ঘণ্টার জন্য মজার পরিকল্পনা বানাও।'),
     ('What would make today feel like a little win?','আজকের দিনটিকে ছোট্ট জয় মনে করাবে কী?')
    ) x(en,bn)
   )
   select coalesce(jsonb_agg(jsonb_build_object('en',en,'bn',coalesce(bn,''))),'[]'::jsonb)
   into v_options from (select * from source order by priority,md5(en||v_day::text||r.round_no::text) limit 3) q;
 end if;
 if jsonb_array_length(v_options)<3 then raise exception 'Could not prepare three recommendations'; end if;
 update public.tod_rooms set current_type=p_type,phase='choose_prompt',challenge_options=v_options,
 current_prompt=null,current_prompt_bn=null,question_day=v_day,updated_at=now() where id=r.id;
 return jsonb_build_object('ok',true,'daily_pattern',v_stage);
end $function$


CREATE OR REPLACE FUNCTION public.tod_send_message(p_code text, p_token text, p_body text DEFAULT NULL::text, p_attachment_data text DEFAULT NULL::text, p_attachment_mime text DEFAULT NULL::text, p_attachment_kind text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare r public.tod_rooms%rowtype;v_hash bytea;v_role text;v_id uuid;
begin
 v_hash:=extensions.digest(convert_to(p_token,'UTF8'),'sha256');
 select * into r from public.tod_rooms where code=upper(trim(p_code)) and (host_token_hash=v_hash or guest_token_hash=v_hash);
 if not found then raise exception 'Room access denied';end if;
 v_role:=case when r.host_token_hash=v_hash then 'host' else 'guest' end;
 if (coalesce(trim(p_body),'')='') and p_attachment_data is null then raise exception 'Write a message or attach media';end if;
 if char_length(coalesce(p_body,''))>2000 then raise exception 'Message is too long';end if;
 if p_attachment_data is not null then
  if p_attachment_kind not in ('image','video','audio') or p_attachment_mime not in ('image/jpeg','image/png','image/webp','video/mp4','video/webm','audio/webm','audio/mp4','audio/mpeg','audio/ogg') then raise exception 'Unsupported attachment format';end if;
  if char_length(p_attachment_data)>3500000 or p_attachment_data not like 'data:%;base64,%' then raise exception 'Attachment too large (maximum about 2.5 MB) or invalid';end if;
  v_id:=gen_random_uuid();
 end if;
 insert into public.tod_messages(room_id,sender_role,body,attachment_id,attachment_data,attachment_mime,attachment_kind)
 values(r.id,v_role,coalesce(trim(p_body),''),v_id,p_attachment_data,p_attachment_mime,p_attachment_kind);
 return jsonb_build_object('ok',true,'attachment_id',v_id);
end $function$


CREATE OR REPLACE FUNCTION public.tod_send_reaction(p_code text, p_token text, p_reaction text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare r public.tod_rooms%rowtype; v_hash bytea; v_role text;
begin
 if p_token is null then raise exception 'Access denied'; end if;
 if p_reaction is null or p_reaction not in ('👎','👍','❤️') then raise exception 'Invalid reaction'; end if;
 v_hash:=extensions.digest(convert_to(p_token,'UTF8'),'sha256');
 select * into r from public.tod_rooms where code=upper(trim(p_code))
 and (host_token_hash=v_hash or guest_token_hash=v_hash) for update;
 if not found then raise exception 'Room not found or access denied'; end if;
 v_role:=case when r.host_token_hash=v_hash then 'host' else 'guest' end;
 if r.phase<>'answering' or not r.answer_submitted or v_role=r.current_turn then
  raise exception 'You can react only after your partner shares an answer';
 end if;
 update public.tod_rooms set last_reaction=p_reaction,last_reaction_by=v_role,
 last_reaction_round=r.round_no,last_reaction_at=now(),updated_at=now() where id=r.id;
 return jsonb_build_object('ok',true);
end $function$


CREATE OR REPLACE FUNCTION public.tod_set_environment(p_code text, p_token text, p_environment text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare r public.tod_rooms%rowtype;
begin
 if p_environment not in ('indoor','outdoor','public') then raise exception 'Choose a valid environment'; end if;
 update public.tod_rooms set environment=p_environment,updated_at=now()
 where code=upper(trim(p_code)) and host_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256')
 returning * into r;
 if not found then raise exception 'Only the host can change the environment'; end if;
 return jsonb_build_object('ok',true,'environment',r.environment);
end $function$


CREATE OR REPLACE FUNCTION public.tod_set_preferences(p_code text, p_token text, p_style text, p_interests text[] DEFAULT '{}'::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare v_hash bytea;v_id uuid;v_role text;v_clean text[];
begin
 if p_style not in ('friendly','couple') then raise exception 'Choose a game style'; end if;
 v_hash:=extensions.digest(convert_to(p_token,'UTF8'),'sha256');
 select id,case when host_token_hash=v_hash then 'host' else 'guest' end
 into v_id,v_role from public.tod_rooms
 where code=upper(trim(p_code)) and (host_token_hash=v_hash or guest_token_hash=v_hash)
 and not game_started for update;
 if not found then raise exception 'Room not found, access denied, or game already started'; end if;
 select coalesce(array_agg(x),'{}') into v_clean from (
  select distinct x from unnest(coalesce(p_interests,'{}')) x
  where x=any(array['movies','music','food','travel','gaming','sports','creative','everyday'])
  limit 3
 ) s;
 if v_role='host' then
  update public.tod_rooms set host_game_style=p_style,host_game_interests=v_clean,
   game_style=case when p_style='couple' and guest_game_style='couple' then 'couple' else 'friendly' end,
   game_interests=(select coalesce(array_agg(distinct z),'{}') from unnest(v_clean||guest_game_interests) z),
   updated_at=now() where id=v_id;
 else
  update public.tod_rooms set guest_game_style=p_style,guest_game_interests=v_clean,
   game_style=case when p_style='couple' and host_game_style='couple' then 'couple' else 'friendly' end,
   game_interests=(select coalesce(array_agg(distinct z),'{}') from unnest(v_clean||host_game_interests) z),
   updated_at=now() where id=v_id;
 end if;
 return jsonb_build_object('ok',true,'role',v_role);
end $function$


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

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Room access denied';
  END IF;

  v_role := CASE WHEN r.host_token_hash = v_hash THEN 'host' ELSE 'guest' END;
  IF NOT r.game_started OR r.guest_name IS NULL THEN
    RAISE EXCEPTION 'The game is not ready';
  END IF;
  IF r.phase <> 'answering' OR r.current_prompt IS NULL THEN
    RAISE EXCEPTION 'There is no active challenge to skip';
  END IF;
  IF r.current_turn <> v_role THEN
    RAISE EXCEPTION 'Only the player taking this turn can skip it';
  END IF;
  IF r.answer_submitted THEN
    RAISE EXCEPTION 'This turn has already been submitted';
  END IF;

  v_next := CASE WHEN v_role = 'host' THEN 'guest' ELSE 'host' END;

  UPDATE public.tod_rooms
  SET host_skips = host_skips + CASE WHEN v_role = 'host' THEN 1 ELSE 0 END,
      guest_skips = guest_skips + CASE WHEN v_role = 'guest' THEN 1 ELSE 0 END,
      current_turn = v_next,
      round_no = round_no + CASE WHEN v_role = 'guest' THEN 1 ELSE 0 END,
      current_type = NULL,
      current_prompt = NULL,
      current_prompt_bn = NULL,
      current_answer = NULL,
      answer_submitted = false,
      evidence_data = NULL,
      evidence_mime = NULL,
      evidence_kind = NULL,
      evidence_id = NULL,
      challenge_options = '[]'::jsonb,
      phase = 'choose_type',
      updated_at = now()
  WHERE id = r.id;

  RETURN jsonb_build_object('ok', true, 'skipped_by', v_role, 'next_turn', v_next);
END
$function$


CREATE OR REPLACE FUNCTION public.tod_start_game(p_code text, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare
 r public.tod_rooms%rowtype;
 v_first_turn text;
begin
 select * into r from public.tod_rooms
 where code=upper(trim(p_code))
 and (host_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256') or guest_token_hash=extensions.digest(convert_to(p_token,'UTF8'),'sha256'))
 for update;
 if not found then raise exception 'Room not found or access denied'; end if;
 if r.guest_name is null then raise exception 'Waiting for your partner'; end if; if r.host_game_style is null or r.guest_game_style is null then raise exception 'Both players must choose a game style and save their interests first'; end if;
 if r.game_started then raise exception 'The game has already started'; end if;
 v_first_turn:=case when random()<0.5 then 'host' else 'guest' end;
 update public.tod_rooms set game_started=true,phase='choose_type',
 current_turn=v_first_turn,current_type=null,current_prompt=null,current_prompt_bn=null,
 challenge_options='[]'::jsonb,updated_at=now() where id=r.id;
 return jsonb_build_object('ok',true,'first_turn',v_first_turn);
end
$function$


CREATE OR REPLACE FUNCTION public.tod_submit_answer(p_code text, p_token text, p_answer text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare r public.tod_rooms%rowtype; v_hash bytea; v_role text;
begin
 v_hash:=extensions.digest(convert_to(p_token,'UTF8'),'sha256');
 select * into r from public.tod_rooms where code=upper(trim(p_code)) and (host_token_hash=v_hash or guest_token_hash=v_hash) for update;
 if not found then raise exception 'Room access denied'; end if;
 v_role:=case when r.host_token_hash=v_hash then 'host' else 'guest' end;
 if r.current_turn<>v_role or r.phase<>'answering' then raise exception 'It is not your answer turn'; end if;
 if p_answer is null or char_length(trim(p_answer)) not between 1 and 3000 then raise exception 'Write an answer first'; end if;
 update public.tod_rooms set current_answer=trim(p_answer),answer_submitted=true,updated_at=now() where id=r.id;
 return jsonb_build_object('ok',true);
end $function$


CREATE OR REPLACE FUNCTION public.tod_upload_evidence(p_code text, p_token text, p_data text, p_mime text, p_kind text)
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
  IF p_code IS NULL OR p_token IS NULL THEN
    RAISE EXCEPTION 'Room access denied';
  END IF;

  v_hash := extensions.digest(convert_to(p_token, 'UTF8'), 'sha256');
  SELECT * INTO r
  FROM public.tod_rooms
  WHERE code = upper(trim(p_code))
    AND (host_token_hash = v_hash OR guest_token_hash = v_hash)
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Room access denied';
  END IF;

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

  IF p_data IS NULL
     OR char_length(p_data) > 3500000
     OR p_data NOT LIKE 'data:%;base64,%' THEN
    RAISE EXCEPTION 'Recording is too large (maximum about 2.5 MB) or invalid';
  END IF;

  v_id := gen_random_uuid();
  UPDATE public.tod_rooms
  SET evidence_data = p_data,
      evidence_mime = v_mime,
      evidence_kind = p_kind,
      evidence_id = v_id,
      updated_at = now()
  WHERE id = r.id;

  RETURN jsonb_build_object('ok', true, 'kind', p_kind, 'evidence_id', v_id, 'mime', v_mime);
END
$function$


CREATE TRIGGER tod_rooms_context_adapt BEFORE UPDATE ON tod_rooms FOR EACH ROW EXECUTE FUNCTION tod_rooms_context_trigger();

GRANT DELETE ON TABLE public.tod_challenges TO service_role;
GRANT INSERT ON TABLE public.tod_challenges TO service_role;
GRANT MAINTAIN ON TABLE public.tod_challenges TO service_role;
GRANT REFERENCES ON TABLE public.tod_challenges TO service_role;
GRANT SELECT ON TABLE public.tod_challenges TO service_role;
GRANT TRIGGER ON TABLE public.tod_challenges TO service_role;
GRANT TRUNCATE ON TABLE public.tod_challenges TO service_role;
GRANT UPDATE ON TABLE public.tod_challenges TO service_role;
GRANT DELETE ON TABLE public.tod_messages TO service_role;
GRANT INSERT ON TABLE public.tod_messages TO service_role;
GRANT MAINTAIN ON TABLE public.tod_messages TO service_role;
GRANT REFERENCES ON TABLE public.tod_messages TO service_role;
GRANT SELECT ON TABLE public.tod_messages TO service_role;
GRANT TRIGGER ON TABLE public.tod_messages TO service_role;
GRANT TRUNCATE ON TABLE public.tod_messages TO service_role;
GRANT UPDATE ON TABLE public.tod_messages TO service_role;
GRANT DELETE ON TABLE public.tod_rooms TO service_role;
GRANT INSERT ON TABLE public.tod_rooms TO service_role;
GRANT MAINTAIN ON TABLE public.tod_rooms TO service_role;
GRANT REFERENCES ON TABLE public.tod_rooms TO service_role;
GRANT SELECT ON TABLE public.tod_rooms TO service_role;
GRANT TRIGGER ON TABLE public.tod_rooms TO service_role;
GRANT TRUNCATE ON TABLE public.tod_rooms TO service_role;
GRANT UPDATE ON TABLE public.tod_rooms TO service_role;

GRANT EXECUTE ON FUNCTION tod_choose_challenge(text,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_create_room(text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_create_room(text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_finish_turn(text,text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_finish_turn(text,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_get_challenges(text,text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_get_challenges(text,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_get_chat_attachment(text,text,bigint) TO anon;
GRANT EXECUTE ON FUNCTION tod_get_chat_attachment(text,text,bigint) TO service_role;
GRANT EXECUTE ON FUNCTION tod_get_evidence(text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_get_evidence(text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_get_room(text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_get_room(text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION tod_get_room(text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_join_room(text,text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_join_room(text,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_next_turn(text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_rooms_context_trigger() TO service_role;
GRANT EXECUTE ON FUNCTION tod_save_challenges(text,text,text,jsonb) TO anon;
GRANT EXECUTE ON FUNCTION tod_save_challenges(text,text,text,jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION tod_select_prompt(text,text,integer,text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_select_prompt(text,text,integer,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION tod_select_prompt(text,text,integer,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_select_type(text,text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_select_type(text,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION tod_select_type(text,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_send_message(text,text,text,text,text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_send_message(text,text,text,text,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_send_reaction(text,text,text) TO PUBLIC;
GRANT EXECUTE ON FUNCTION tod_send_reaction(text,text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_send_reaction(text,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION tod_send_reaction(text,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_set_environment(text,text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_set_environment(text,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_set_preferences(text,text,text,text[]) TO PUBLIC;
GRANT EXECUTE ON FUNCTION tod_set_preferences(text,text,text,text[]) TO anon;
GRANT EXECUTE ON FUNCTION tod_set_preferences(text,text,text,text[]) TO authenticated;
GRANT EXECUTE ON FUNCTION tod_set_preferences(text,text,text,text[]) TO service_role;
GRANT EXECUTE ON FUNCTION tod_skip_turn(text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_skip_turn(text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_start_game(text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_start_game(text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_submit_answer(text,text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_submit_answer(text,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION tod_upload_evidence(text,text,text,text,text) TO anon;
GRANT EXECUTE ON FUNCTION tod_upload_evidence(text,text,text,text,text) TO service_role;
REVOKE ALL ON FUNCTION tod_choose_challenge(text,text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_create_room(text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_finish_turn(text,text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_get_challenges(text,text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_get_chat_attachment(text,text,bigint) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_get_evidence(text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_get_room(text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_join_room(text,text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_next_turn(text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_rooms_context_trigger() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_save_challenges(text,text,text,jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_select_prompt(text,text,integer,text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_select_type(text,text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_send_message(text,text,text,text,text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_send_reaction(text,text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_set_environment(text,text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_set_preferences(text,text,text,text[]) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_skip_turn(text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_start_game(text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_submit_answer(text,text,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION tod_upload_evidence(text,text,text,text,text) FROM PUBLIC, anon, authenticated, service_role;



-- Private helper required by tod_select_prompt. Keep the private schema unexposed.
CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.tod_build_followups(p_prompt text, p_answer text, p_topic text, p_depth integer, p_environment text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 v_topic text := coalesce(p_topic,'');
 v_depth integer := greatest(coalesce(p_depth,0),0);
 v_env text := coalesce(p_environment,'indoor');
 q1 text; q2 text; q3 text;
begin
 if coalesce(trim(p_answer),'')='' or v_depth=0 then
  if v_env='outdoor' then
   q1:='এই খোলা পরিবেশে এখন কোন জায়গাটায় একটু সময় কাটাতে সবচেয়ে ভালো লাগবে?';
   q2:='চারপাশে যা দেখছ, তার মধ্যে কোন জিনিসটা তোমার সবচেয়ে বেশি নজর কাড়ছে?';
   q3:='এই জায়গাটাকে মনে রাখার মতো করতে আমরা ছোট্ট কী করতে পারি?';
  elsif v_env='public' then
   q1:='এখানে আশেপাশে মানুষজন আছে—তাই দুজনের জন্য স্বাভাবিক আর সুন্দর কী করা যায়?';
   q2:='এই জায়গার কোন দিকটা তোমার ভালো লাগছে, আর কেন?';
   q3:='এখান থেকে যাওয়ার আগে দুজন মিলে কী ছোট্ট স্মৃতি বানানো যায়?';
  else
   q1:='এই ঘরের পরিবেশে এখন সবচেয়ে আরামদায়ক কী করতে ইচ্ছে করছে?';
   q2:='এখানে বসে গল্প, গান, নাকি সিনেমা—কোনটা বেশি মানাবে?';
   q3:='এই মুহূর্তটাকে একটু বিশেষ করতে ছোট্ট কী করা যায়?';
  end if;
 elsif v_topic='cozy_evening' then
  if v_depth=1 then
   q1:='সিনেমা আর চা—দুটোই উপভোগ করতে চাইবে, নাকি পাশে থাকা মানুষটার দিকেও আলাদা করে খেয়াল রাখতে?';
   q2:='চায়ের কাপে গল্প করতে বেশি ভালো লাগবে, নাকি সিনেমায় ডুবে থাকতে?';
   q3:='সিনেমাটা দুজনে মিলে বেছে নেবে, নাকি একজন আরেকজনকে সারপ্রাইজ দেবে?';
  elsif v_depth=2 then
   q1:='তাহলে পাশে থাকা মানুষটার সঙ্গে কেমন একটা বিশেষ মুহূর্ত তৈরি করতে চাইবে?';
   q2:='সেই সময়টা বেশি গল্পে কাটবে, নাকি পাশাপাশি চুপচাপ থাকলেও ভালো লাগবে?';
   q3:='সিনেমা থামিয়ে কোন বিষয়টা নিয়ে তার সঙ্গে কথা বলতে ইচ্ছে করবে?';
  else
   q1:='সেই মুহূর্তে ঠিক কী করতে ইচ্ছে করবে—গল্প, পাশাপাশি চুপচাপ থাকা, নাকি অন্য কিছু?';
   q2:='তার জন্য ছোট্ট কী করলে মুহূর্তটা আরও সুন্দর হয়ে উঠবে?';
   q3:='ওই সময় তাকে কোন কথাটা বলতে বা কোন অনুভূতিটা বোঝাতে চাইবে?';
  end if;
 elsif v_topic='connection' then
  if v_depth=1 then
   q1:='তাহলে পাশে থাকা মানুষটার সঙ্গে কোন বিশেষ মুহূর্তটা তৈরি করতে চাইবে?';
   q2:='তার সঙ্গে প্রথমে কী করতে ইচ্ছে করবে—গল্প, হাসাহাসি, নাকি একসঙ্গে কোথাও সময় কাটানো?';
   q3:='সেই মুহূর্তটা শান্ত হবে, মজার হবে, নাকি একটু রোমান্টিক?';
  elsif v_depth=2 then
   q1:='তুমি যে মুহূর্তটার কথা ভাবছ, সেখানে ঠিক কী ঘটবে?';
   q2:='সেই সময়টা কোথায় হলে তোমার সবচেয়ে ভালো লাগবে—এখানে, বাইরে, নাকি অন্য কোথাও?';
   q3:='সেই মুহূর্তে তুমি কীভাবে বুঝিয়ে দেবে যে মানুষটা তোমার কাছে গুরুত্বপূর্ণ?';
  else
   q1:='ওই মুহূর্তে তুমি কী বলতে বা করতে চাইবে—একটু খুলে বলো?';
   q2:='তার কাছ থেকে কী ধরনের প্রতিক্রিয়া পেলে মুহূর্তটা তোমার কাছে পূর্ণ মনে হবে?';
   q3:='এটার মধ্যে কোন ছোট্ট ব্যাপারটা তোমার কাছে সবচেয়ে বিশেষ?';
  end if;
 elsif v_topic='music' then
  if v_depth=1 then
   q1:='গানটা একা শুনতে ভালো লাগবে, নাকি কারও সঙ্গে এই মুহূর্তটা ভাগ করে নিতে?';
   q2:='এই মুডের সঙ্গে কোন ধরনের গান সবচেয়ে মানাবে?';
   q3:='একটা গান কাউকে শোনাতে হলে কোন গানটা বেছে নেবে?';
  else
   q1:='গানটা শোনার সময় তোমার মনে কী ধরনের দৃশ্য বা স্মৃতি আসে?';
   q2:='এই গানটা কারও সঙ্গে শেয়ার করলে তাকে কী বলতে ইচ্ছে করবে?';
   q3:='এই মুডটা ধরে রাখতে এরপর কী করতে চাইবে?';
  end if;
 elsif v_topic='travel' then
  if v_depth=1 then
   q1:='ওই জায়গায় গেলে প্রথমে কোন জিনিসটা দেখতে বা করতে চাইবে?';
   q2:='সেখানে একা যেতে ভালো লাগবে, নাকি পছন্দের কাউকে সঙ্গে নিতে?';
   q3:='সেই জায়গায় একটা দিন কাটালে দিনটা কীভাবে সাজাবে?';
  else
   q1:='সেখানে কার সঙ্গে যেতে চাইবে, আর কেন তাকেই বেছে নেবে?';
   q2:='সেই ভ্রমণের সবচেয়ে মনে রাখার মতো মুহূর্তটা কী হতে পারে?';
   q3:='ফিরে এসে কোন স্মৃতিটা সবচেয়ে বেশি মনে রাখতে চাইবে?';
  end if;
 elsif v_topic='food' then
  if v_depth=1 then
   q1:='এই খাবারটা কারও সঙ্গে ভাগ করে খেতে চাইবে, নাকি নিজের মতো উপভোগ করতে?';
   q2:='খাবারের সঙ্গে গল্প, গান, নাকি সিনেমা—কোনটা চাইবে?';
   q3:='কাউকে এই খাবার খাওয়াতে হলে কাকে আর কোথায় নিয়ে যাবে?';
  else
   q1:='একসঙ্গে খেতে বসলে কী নিয়ে কথা বলতে সবচেয়ে ভালো লাগবে?';
   q2:='এই খাবারের সঙ্গে কোন ছোট্ট আয়োজনটা মুহূর্তটাকে সুন্দর করবে?';
   q3:='পরেরবার কাকে নিয়ে এমন একটা মুহূর্ত তৈরি করতে চাইবে?';
  end if;
 else
  if v_depth=1 then
   q1:='তুমি যেটার কথা বললে, সেটার কোন দিকটা তোমার কাছে সবচেয়ে গুরুত্বপূর্ণ?';
   q2:='এটা কারও সঙ্গে ভাগ করে নিতে চাইবে, নাকি নিজের মতো করেই উপভোগ করবে?';
   q3:='এটা বাস্তবে করতে পারলে প্রথম ছোট্ট পদক্ষেপটা কী হবে?';
  elsif v_depth=2 then
   q1:='সেই অভিজ্ঞতার সবচেয়ে সুন্দর অংশটা কেমন হবে বলে মনে হয়?';
   q2:='কেউ পাশে থাকলে কীভাবে সে মুহূর্তটাকে আরও ভালো করতে পারে?';
   q3:='এটার মধ্যে কোন বিষয়টা তুমি সবচেয়ে বেশি অনুভব করতে চাইবে?';
  else
   q1:='আরও একটু নির্দিষ্ট করে বললে, ঠিক কী ঘটতে চাইবে?';
   q2:='সেই সময় তোমার কাছে সবচেয়ে গুরুত্বপূর্ণ অনুভূতিটা কী হবে?';
   q3:='এটা সত্যি হলে তুমি কীভাবে বুঝবে যে মুহূর্তটা তোমার মনের মতো হয়েছে?';
  end if;
 end if;
 return jsonb_build_array(
  jsonb_build_object('en',q1,'bn',q1,'adaptive',true,'topic',v_topic,'depth',v_depth),
  jsonb_build_object('en',q2,'bn',q2,'adaptive',true,'topic',v_topic,'depth',v_depth),
  jsonb_build_object('en',q3,'bn',q3,'adaptive',true,'topic',v_topic,'depth',v_depth)
 );
end;
$function$

REVOKE ALL ON FUNCTION private.tod_build_followups(text, text, text, integer, text) FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
