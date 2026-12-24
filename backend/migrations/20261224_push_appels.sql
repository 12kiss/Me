-- COLOMBE : réveil immédiat par Firebase et sonnerie des appels.
-- Le message envoyé à Google ne contient ni nom ni texte : il dit seulement à l'appareil de vérifier.
create extension if not exists pg_net;

alter table private.notice_devices add column push_token text;
create unique index notice_devices_push_key on private.notice_devices (push_token) where push_token is not null;

-- 1. Appels en attente. Le téléphone fermé retrouve l'appel en s'ouvrant. ------------------
create table private.call_invites (
  call_id text not null check (call_id ~ '^[0-9a-f]{8,32}$'),
  callee_id uuid not null references auth.users(id) on delete cascade,
  caller_id uuid not null references auth.users(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  group_call boolean not null,
  offer jsonb not null,
  created_at timestamptz not null default now(),
  primary key (call_id, callee_id)
);
create index call_invites_callee_idx on private.call_invites (callee_id, created_at);
create index call_invites_caller_idx on private.call_invites (caller_id, created_at);
create index call_invites_conversation_idx on private.call_invites (conversation_id);
create table private.push_queue (
  user_id uuid primary key references auth.users(id) on delete cascade,
  call boolean not null default false,
  created_at timestamptz not null default now()
);
alter table private.call_invites enable row level security;
alter table private.push_queue enable row level security;
revoke all on private.call_invites, private.push_queue from public, anon, authenticated;

alter table public.notices drop constraint notices_kind_check;
alter table public.notices add constraint notices_kind_check
  check (kind in ('courses','homework','school','agenda','fees','groups','requests','calls'));

-- 2. Réveil des appareils ----------------------------------------------------------------
create function private.push_to(p_users uuid[], p_call boolean default false) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into private.push_queue as q (user_id, call)
    select distinct u, p_call from unnest(p_users) u
    where exists (select 1 from private.notice_devices d where d.user_id = u and d.push_token is not null)
    on conflict (user_id) do update set call = q.call or excluded.call, created_at = now();
  -- Un seul signal par opération, même pour toute une classe. Il part après l'enregistrement.
  if found and current_setting('colombe.push', true) is distinct from txid_current()::text then
    perform set_config('colombe.push', txid_current()::text, true);
    begin
      perform net.http_post(url := 'https://tcwztbxkuuogwjhtykyl.supabase.co/functions/v1/colombe-push', body := '{}'::jsonb);
    exception when others then
      null; -- Un message ne doit jamais échouer à cause d'une notification.
    end;
  end if;
end $$;

create function private.push_message() returns trigger
language plpgsql security definer set search_path = '' as $$
declare genre text := (select case kind when 'group' then 'groups' else 'messages' end from public.conversations where id = new.conversation_id);
begin
  perform private.push_to(array(select m.user_id from public.conversation_members m
    where m.conversation_id = new.conversation_id and m.user_id <> new.sender_id and not private.blocked_between(m.user_id, new.sender_id)
      and not exists (select 1 from private.muted_conversations q where q.user_id = m.user_id and q.conversation_id = m.conversation_id)
      and not exists (select 1 from private.notice_prefs p where p.user_id = m.user_id and genre = any (p.off))));
  return null;
end $$;
create trigger push_message after insert on public.messages for each row execute function private.push_message();

create function private.push_class_message() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.push_to(array(select x.user_id from (
      select user_id from public.school_enrollments where school_id = new.school_id and class_id = new.class_id
      union select user_id from public.school_teacher_assignments where school_id = new.school_id and class_id = new.class_id) x
    where x.user_id <> new.sender_id and private.school_active(new.school_id)
      and not exists (select 1 from private.notice_prefs p where p.user_id = x.user_id and 'groups' = any (p.off))));
  return null;
end $$;
create trigger push_class_message after insert on public.school_messages for each row execute function private.push_class_message();

create function private.push_notice() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.push_to(array(select n.user_id from nouveaux n
    where not exists (select 1 from private.notice_prefs p where p.user_id = n.user_id and n.kind = any (p.off))));
  return null;
end $$;
create trigger push_notice after insert on public.notices referencing new table as nouveaux for each statement execute function private.push_notice();

create function public.colombe_register_push(p_token text, p_push text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); h text := encode(sha256(convert_to(coalesce(p_token, ''), 'UTF8')), 'hex');
begin
  if p_push is null or char_length(p_push) not between 20 and 4096 or not exists (select 1 from private.notice_devices where token_hash = h and user_id = v) then
    raise exception 'device_invalid' using errcode = '22023';
  end if;
  update private.notice_devices set push_token = null where push_token = p_push and token_hash <> h;
  update private.notice_devices set push_token = p_push where token_hash = h and user_id = v;
end $$;

-- Réservé au serveur : prend les réveils à envoyer, une seule fois chacun.
create function public.colombe_push_claim() returns table (push_token text, call boolean)
language plpgsql security definer set search_path = '' as $$
begin
  delete from private.call_invites where created_at < now() - interval '10 minutes';
  return query with pris as (delete from private.push_queue q returning q.user_id, q.call, q.created_at)
    select d.push_token, p.call from pris p join private.notice_devices d on d.user_id = p.user_id
    where d.push_token is not null and p.created_at > now() - interval '1 hour' and private.account_active(p.user_id)
      and exists (select 1 from auth.sessions s where s.id = d.session_id and s.user_id = d.user_id);
end $$;
create function public.colombe_push_gone(p_tokens text[]) returns void
language sql security definer set search_path = '' as $$
  update private.notice_devices set push_token = null where push_token = any (p_tokens)
$$;

-- 3. Sonner, répondre, raccrocher -----------------------------------------------------------
create function public.colombe_ring(p_conversation uuid, p_call_id text, p_target uuid, p_group boolean, p_offer jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if p_target is null or p_target = v or p_call_id is null or p_call_id !~ '^[0-9a-f]{8,32}$'
    or jsonb_typeof(p_offer -> 'sdp') is distinct from 'string' or p_offer ->> 'type' is distinct from 'offer' or octet_length(p_offer::text) > 100000 then
    raise exception 'call_invalid' using errcode = '22023';
  end if;
  if p_group is null or not private.account_active(v) or not private.account_active(p_target) or private.blocked_between(v, p_target)
    or not (case when p_group then private.can_send_group_call_invite(p_conversation, p_call_id, p_target)
      else private.can_invite_to_conversation(p_conversation, p_target) end) then
    raise exception 'recipient_unavailable' using errcode = '42501';
  end if;
  if (select count(*) from private.call_invites where caller_id = v and created_at > now() - interval '10 minutes') >= 20 then
    raise exception 'too_many_calls' using errcode = 'P0001';
  end if;
  insert into private.call_invites (call_id, callee_id, caller_id, conversation_id, group_call, offer)
    values (p_call_id, p_target, v, p_conversation, p_group, jsonb_build_object('type', 'offer', 'sdp', p_offer ->> 'sdp'))
    on conflict (call_id, callee_id) do nothing;
  perform private.push_to(array[p_target], true);
end $$;

create function private.call_title(p_group boolean, p_conversation uuid, p_caller uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when p_group then coalesce((select title from public.conversations where id = p_conversation), 'Réunion') else private.person(p_caller) end
$$;

create function public.colombe_incoming_calls() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('call_id', i.call_id, 'conversation_id', i.conversation_id,
      'conversation_title', private.call_title(i.group_call, i.conversation_id, i.caller_id), 'from_user_id', i.caller_id,
      'host_user_id', i.caller_id, 'group_call', i.group_call, 'offer', i.offer) order by i.created_at desc), '[]'::jsonb)
  from private.call_invites i where i.callee_id = (select auth.uid()) and i.created_at > now() - interval '70 seconds'
    and not private.blocked_between(i.callee_id, i.caller_id)
$$;

-- La personne appelée a répondu ou refusé : ses autres appareils arrêtent de sonner.
-- L'appelant raccroche : ceux qui n'ont pas répondu voient un appel manqué.
create function public.colombe_call_done(p_call_id text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); i record;
begin
  delete from private.call_invites where call_id = p_call_id and callee_id = v;
  if found then perform private.push_to(array[v]); end if;
  for i in delete from private.call_invites where call_id = p_call_id and caller_id = v returning * loop
    perform private.notify(i.callee_id, 'calls', 'Appel manqué · ' || private.call_title(i.group_call, i.conversation_id, v), '',
      jsonb_build_object('page', 'chat', 'conversation', i.conversation_id, 'group', i.group_call,
        'title', private.call_title(i.group_call, i.conversation_id, v)) || case when i.group_call then '{}'::jsonb else jsonb_build_object('person', v) end);
    perform private.push_to(array[i.callee_id]);
  end loop;
end $$;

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
        'group', i.group_call, 'left', ceil(extract(epoch from i.created_at + interval '70 seconds' - now())))) from private.call_invites i
      where i.callee_id = d.user_id and i.created_at > now() - interval '70 seconds' and not private.blocked_between(i.callee_id, i.caller_id)), '[]'::jsonb),
    'reminders', coalesce((select jsonb_agg(to_jsonb(r) order by r.at) from private.reminders(d.user_id) r where not (r.kind = any (coupe))), '[]'::jsonb));
end $$;

-- 4. Droits ----------------------------------------------------------------------------------
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('colombe_register_push','colombe_ring','colombe_incoming_calls','colombe_call_done') loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('colombe_push_claim','colombe_push_gone') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'private'::regnamespace
      and (p.proname like 'push\_%' or p.proname = 'call_title') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;
