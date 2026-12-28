-- Comme Telegram : on trouve un adulte, on lui écrit tout de suite. Lui répond, ou bloque.
-- Les moins de 18 ans et ceux qui n'ont rien dit gardent la demande à accepter.
begin;
-- Une discussion ouverte par un inconnu, tant que l'autre n'a pas répondu.
create table private.new_talks (
  conversation_id uuid primary key references public.conversations(id) on delete cascade,
  starter_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create index on private.new_talks (starter_id);
alter table private.new_talks enable row level security;
revoke all on private.new_talks from public, anon, authenticated;

-- Avant une réponse, on n'est pas encore « contacts » : ni statuts, ni présence, ni groupes.
create or replace function private.has_direct(p_a uuid, p_b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.conversations c
    join public.conversation_members a on a.conversation_id = c.id and a.user_id = p_a
    join public.conversation_members b on b.conversation_id = c.id and b.user_id = p_b
    where c.kind = 'direct' and not exists (select 1 from private.new_talks n where n.conversation_id = c.id))
$$;
create function private.can_write_first(p_from uuid, p_to uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_findable(p_from) and private.is_findable(p_to) and not private.blocked_between(p_from, p_to)
    and coalesce((select accept_requests from private.account_state where user_id = p_to), true)
$$;
revoke all on function private.can_write_first(uuid, uuid) from public, anon, authenticated;

create or replace function public.create_direct_conversation(other_user_id uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); c uuid; known boolean;
begin
  if other_user_id is null or other_user_id = v then raise exception 'Destinataire invalide.'; end if;
  if not exists (select 1 from public.profiles where id = other_user_id) then raise exception 'Utilisateur introuvable.'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(least(v, other_user_id)::text || greatest(v, other_user_id)::text, 7));
  select k.id into c from public.conversations k
    join public.conversation_members a on a.conversation_id = k.id and a.user_id = v
    join public.conversation_members b on b.conversation_id = k.id and b.user_id = other_user_id
    where k.kind = 'direct'
    order by (select max(m.created_at) from public.messages m where m.conversation_id = k.id) desc nulls last, k.created_at limit 1;
  if c is not null then return c; end if;
  if not private.account_active(v) or not private.account_active(other_user_id) or private.blocked_between(v, other_user_id) then
    raise exception 'recipient_unavailable' using errcode = '42501';
  end if;
  known := private.same_school(v, other_user_id);
  if not known then
    if not private.can_write_first(v, other_user_id) then raise exception 'request_needed' using errcode = '42501'; end if;
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v::text, 9));
    if (select count(*) from private.new_talks where starter_id = v and created_at > now() - interval '24 hours') >= 20 then
      raise exception 'too_many_talks' using errcode = 'P0001';
    end if;
  end if;
  insert into public.conversations (kind, created_by) values ('direct', v) returning id into c;
  insert into public.conversation_members (conversation_id, user_id) values (c, v), (c, other_user_id);
  if not known then insert into private.new_talks (conversation_id, starter_id) values (c, v); end if;
  return c;
end $$;

-- Cinq messages écrits au plus avant une réponse, sans photo ni fichier. Répondre, c'est accepter.
create function private.guard_new_talk() returns trigger language plpgsql security definer set search_path = '' as $$
declare n private.new_talks;
begin
  select * into n from private.new_talks where conversation_id = new.conversation_id for update;
  if n.conversation_id is null then return new; end if;
  if new.sender_id <> n.starter_id then
    delete from private.new_talks where conversation_id = n.conversation_id;
    return new;
  end if;
  if new.client_message_id is not null and exists (select 1 from public.messages
    where sender_id = new.sender_id and client_message_id = new.client_message_id) then return new; end if;
  if new.media is not null or (select count(*) from public.messages where conversation_id = n.conversation_id) >= 5 then
    raise exception 'wait_reply' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger guard_new_talk before insert on public.messages for each row execute function private.guard_new_talk();
revoke all on function private.guard_new_talk() from public, anon, authenticated;

-- Un inconnu n'appelle pas avant une réponse.
create or replace function private.can_invite_to_conversation(p_conversation_id uuid, p_target_user_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and p_target_user_id is not null and private.is_conversation_member(p_conversation_id)
    and exists (select 1 from public.conversations c join public.conversation_members cm on cm.conversation_id = c.id
      where c.id = p_conversation_id and c.kind = 'direct' and cm.user_id = p_target_user_id)
    and not exists (select 1 from private.new_talks n where n.conversation_id = p_conversation_id and n.starter_id = (select auth.uid()))
    and not private.blocked_between((select auth.uid()), p_target_user_id)
    and private.account_active((select auth.uid())) and private.account_active(p_target_user_id)
$$;

create function public.colombe_talk(p_conversation uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); n private.new_talks;
begin
  if not private.is_conversation_member(p_conversation) then raise exception 'Forbidden' using errcode = '42501'; end if;
  select * into n from private.new_talks where conversation_id = p_conversation;
  return jsonb_build_object('new', n.conversation_id is not null, 'mine', coalesce(n.starter_id = v, false));
end $$;
create function public.colombe_talk_answer(p_conversation uuid, p_action text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); n private.new_talks;
begin
  if not private.is_conversation_member(p_conversation) then raise exception 'Forbidden' using errcode = '42501'; end if;
  select * into n from private.new_talks where conversation_id = p_conversation for update;
  if n.conversation_id is null or n.starter_id = v then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_action = 'accept' then
    delete from private.new_talks where conversation_id = p_conversation;
  elsif p_action in ('block', 'report') then
    insert into public.user_blocks (blocker_id, blocked_id) values (v, n.starter_id) on conflict do nothing;
    if p_action = 'report' then
      insert into public.message_reports (reporter_id, conversation_id, reported_user_id, reason)
        values (v, p_conversation, n.starter_id, 'Message d’un inconnu');
    end if;
  else
    raise exception 'invalid_action' using errcode = '22023';
  end if;
end $$;

alter table private.phone_actions drop constraint phone_actions_kind_check;
alter table private.phone_actions add constraint phone_actions_kind_check check (kind in ('mine', 'contact', 'import', 'email'));
-- L'adresse entière, exacte : rien n'est montré, et vingt essais par jour au plus.
create function public.colombe_find_email(p_email text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); e text := lower(btrim(coalesce(p_email, '')));
begin
  if e !~ '^[^\s@]+@[^\s@]+\.[a-z]{2,}$' or char_length(e) > 254 or not private.is_findable(v) then return '[]'::jsonb; end if;
  perform private.phone_limit(v, 'email', 20);
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'display_name', p.display_name, 'username', p.username, 'avatar_url', p.avatar_url,
      'avatar_design', p.avatar_design, 'relation', case when private.has_direct(v, p.id) then 'contact' when private.same_school(v, p.id) then 'school' else 'stranger' end))
    from auth.users u join public.profiles p on p.id = u.id where lower(u.email) = e and p.id <> v and private.can_write_first(v, p.id)), '[]'::jsonb);
end $$;
revoke all on function public.colombe_talk(uuid), public.colombe_talk_answer(uuid, text), public.colombe_find_email(text) from public, anon;
grant execute on function public.colombe_talk(uuid), public.colombe_talk_answer(uuid, text), public.colombe_find_email(text) to authenticated;
commit;
