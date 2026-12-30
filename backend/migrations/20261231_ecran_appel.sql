-- L'écran d'appel du téléphone verrouillé : il sait si l'appel est en vidéo, et peut refuser application fermée.
begin;
create or replace function public.colombe_device_sync(p_token text, p_seen timestamptz default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare d private.notice_devices; coupe text[]; depuis timestamptz;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return '{"stop": true}'; end if;
  select * into d from private.notice_devices where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') for update;
  if not found or not exists (select 1 from auth.sessions where id = d.session_id and user_id = d.user_id) or not private.account_active(d.user_id) then
    return '{"stop": true}';
  end if;
  depuis := greatest(d.seen_at, case when p_seen is not null then least(p_seen, now()) end, now() - interval '7 days');
  update private.notice_devices set seen_at = depuis where token_hash = d.token_hash;
  delete from public.notices where user_id = d.user_id and created_at < now() - interval '60 days';
  coupe := coalesce((select off from private.notice_prefs where user_id = d.user_id), '{}');
  return jsonb_build_object('now', now() - interval '5 seconds', 'user', d.user_id,
    'unread', (select count(*) from public.notices where user_id = d.user_id and read_at is null),
    'notices', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'kind', n.kind, 'title', n.title, 'body', n.body, 'target', n.target) order by n.id)
      from (select * from public.notices where user_id = d.user_id and created_at > depuis and read_at is null and not (kind = any (coupe)) order by id desc limit 30) n), '[]'::jsonb),
    'chats', private.unread_chats(d.user_id, depuis, coupe),
    'calls', coalesce((select jsonb_agg(jsonb_build_object('id', i.call_id, 'title', private.call_title(i.group_call, i.conversation_id, i.caller_id),
        'group', i.group_call, 'video', position('m=video' in coalesce(i.offer ->> 'sdp', '')) > 0,
        'left', ceil(extract(epoch from i.created_at + interval '70 seconds' - now())))) from private.call_invites i
      where i.callee_id = d.user_id and i.created_at > now() - interval '70 seconds' and not private.blocked_between(i.callee_id, i.caller_id)), '[]'::jsonb),
    'reminders', coalesce((select jsonb_agg(to_jsonb(r) order by r.at) from private.reminders(d.user_id) r where not (r.kind = any (coupe))), '[]'::jsonb));
end $$;

-- Avec le jeton de l'appareil seulement, comme colombe_device_rang : la session n'est jamais lue écran fermé.
create function public.colombe_device_refuse(p_token text, p_call text) returns void
language plpgsql security definer set search_path = '' as $$
declare d private.notice_devices;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' or p_call is null or length(p_call) > 100 then return; end if;
  select * into d from private.notice_devices where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
  if not found or not private.account_active(d.user_id) or not exists (select 1 from auth.sessions where id = d.session_id and user_id = d.user_id) then return; end if;
  perform 1 from private.call_invites where call_id = p_call and callee_id = d.user_id for update;
  if not found then return; end if;
  -- D'abord le refus : retirer l'invitation sans session compterait comme un appel manqué.
  update private.call_log set status = 'refused', seen_at = now()
    where call_id = p_call and callee_id = d.user_id and status in ('ringing', 'answered') and created_at > now() - interval '10 minutes';
  delete from private.call_invites where call_id = p_call and callee_id = d.user_id;
  -- Ses autres appareils arrêtent de sonner.
  perform private.push_to(array[d.user_id]);
end $$;
revoke all on function public.colombe_device_refuse(text, text) from public;
grant execute on function public.colombe_device_refuse(text, text) to anon, authenticated;
commit;
