-- COLOMBE 0.2.1 : protection des élèves. Un inconnu doit envoyer une demande avant d'écrire.
-- Les membres d'une même école se parlent directement. Les discussions existantes continuent.

alter table private.account_state add column accept_requests boolean not null default true;

create table private.contact_requests (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null references auth.users(id) on delete cascade,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  message text not null check (char_length(message) between 1 and 200),
  status text not null default 'pending' check (status in ('pending','accepted','declined')),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  check (requester_id <> recipient_id)
);
create unique index contact_requests_pending_key on private.contact_requests (requester_id, recipient_id) where status = 'pending';
create index contact_requests_recipient_idx on private.contact_requests (recipient_id, status);
alter table private.contact_requests enable row level security;
revoke all on private.contact_requests from public, anon, authenticated;

-- 1. Qui connaît qui -----------------------------------------------------------
create function private.same_school(p_a uuid, p_b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_memberships a join public.school_memberships b on b.school_id = a.school_id
    where a.user_id = p_a and b.user_id = p_b)
$$;

create function private.has_direct(p_a uuid, p_b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.conversations c
    join public.conversation_members a on a.conversation_id = c.id and a.user_id = p_a
    join public.conversation_members b on b.conversation_id = c.id and b.user_id = p_b
    where c.kind = 'direct')
$$;

create function private.are_contacts(p_a uuid, p_b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.has_direct(p_a, p_b) or private.same_school(p_a, p_b)
$$;

-- Le « Groupe COLOMBE » réunit tous les comptes : il sert aux annonces de la direction.
create function private.is_official_group(p_conversation uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.conversations where id = p_conversation and kind = 'group' and title = 'Groupe COLOMBE')
$$;

create function private.is_direction(p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.colombe_platform_admins where user_id = p_user)
$$;

create function private.can_see_profile(p_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  with moi as (select (select auth.uid()) as id)
  select p_id = m.id
    or private.are_contacts(m.id, p_id)
    or private.is_direction(m.id)
    or exists (select 1 from public.conversation_members a join public.conversation_members b on b.conversation_id = a.conversation_id
      where a.user_id = m.id and b.user_id = p_id and not private.is_official_group(a.conversation_id))
    or exists (select 1 from public.user_blocks where blocker_id = m.id and blocked_id = p_id)
    or exists (select 1 from public.school_membership_requests r join public.school_memberships s on s.school_id = r.school_id
      where r.user_id = p_id and r.status = 'pending' and s.user_id = m.id and s.role = 'admin')
    or exists (select 1 from public.learning_exercise_submissions b join public.learning_exercises e on e.id = b.exercise_id
      where b.user_id = p_id and e.created_by = m.id)
  from moi m where m.id is not null
$$;
drop policy "profiles visible to signed-in users" on public.profiles;
create policy "profiles visible to people who know each other" on public.profiles for select to authenticated
  using ((select auth.uid()) = id or private.can_see_profile(id));

create function private.can_see_member(p_conversation uuid, p_member uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_conversation_member(p_conversation)
    and (p_member = (select auth.uid()) or not private.is_official_group(p_conversation) or private.is_direction((select auth.uid())))
$$;
drop policy "members see conversation membership" on public.conversation_members;
create policy "members see conversation membership" on public.conversation_members for select to authenticated
  using (private.can_see_member(conversation_id, user_id));

-- Les discussions se créent seulement par create_direct_conversation, qui applique la règle.
drop policy "users create direct conversations" on public.conversations;
drop policy "creators add direct conversation members" on public.conversation_members;

-- 2. Demandes de discussion ------------------------------------------------------
create or replace function public.create_direct_conversation(other_user_id uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); c uuid;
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
  if not private.same_school(v, other_user_id) then
    raise exception 'request_needed' using errcode = '42501';
  end if;
  insert into public.conversations (kind, created_by) values ('direct', v) returning id into c;
  insert into public.conversation_members (conversation_id, user_id) values (c, v), (c, other_user_id);
  return c;
end $$;

create function private.open_request(p_request uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare r private.contact_requests; c uuid;
begin
  select * into r from private.contact_requests where id = p_request;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(least(r.requester_id, r.recipient_id)::text || greatest(r.requester_id, r.recipient_id)::text, 7));
  select k.id into c from public.conversations k
    join public.conversation_members a on a.conversation_id = k.id and a.user_id = r.requester_id
    join public.conversation_members b on b.conversation_id = k.id and b.user_id = r.recipient_id
    where k.kind = 'direct' order by k.created_at limit 1;
  if c is null then
    insert into public.conversations (kind, created_by) values ('direct', r.requester_id) returning id into c;
    insert into public.conversation_members (conversation_id, user_id) values (c, r.requester_id), (c, r.recipient_id);
  end if;
  insert into public.messages (conversation_id, sender_id, body) values (c, r.requester_id, r.message);
  update private.contact_requests set status = 'accepted', decided_at = now()
    where status = 'pending' and ((requester_id = r.requester_id and recipient_id = r.recipient_id)
      or (requester_id = r.recipient_id and recipient_id = r.requester_id));
  return c;
end $$;

-- Répond 'direct' si l'on peut déjà se parler, 'accepted' si l'autre avait aussi demandé, sinon 'sent'.
-- Un refus, un blocage ou un compte fermé donne aussi 'sent' : l'inconnu n'apprend rien.
create function public.colombe_request_contact(p_user uuid, p_message text) returns text
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); t text := regexp_replace(btrim(coalesce(p_message, '')), '\s+', ' ', 'g'); r uuid;
begin
  if not private.account_active(v) then raise exception 'account_not_active' using errcode = '42501'; end if;
  if p_user is null or p_user = v then raise exception 'Destinataire invalide.' using errcode = '22023'; end if;
  if char_length(t) not between 1 and 200 then raise exception 'request_message_invalid' using errcode = '22023'; end if;
  if t ~* '(https?:|www\.|@|\.(com|net|org|me|io|cd|fr)\M)' or regexp_replace(t, '[\s.\-()]', '', 'g') ~ '\d{7,}' then
    raise exception 'request_no_links' using errcode = '22023';
  end if;
  if private.are_contacts(v, p_user) then return 'direct'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v::text, 9));
  if (select count(*) from private.contact_requests where requester_id = v and created_at > now() - interval '24 hours') >= 10 then
    raise exception 'too_many_requests' using errcode = 'P0001';
  end if;
  if not private.account_active(p_user) or private.blocked_between(v, p_user)
    or not exists (select 1 from public.profiles where id = p_user)
    or not coalesce((select accept_requests from private.account_state where user_id = p_user), true) then
    return 'sent';
  end if;
  select id into r from private.contact_requests where requester_id = p_user and recipient_id = v and status = 'pending';
  if r is not null then
    perform private.open_request(r);
    return 'accepted';
  end if;
  if exists (select 1 from private.contact_requests where requester_id = v and recipient_id = p_user
      and (status = 'pending' or created_at > now() - interval '30 days')) then
    return 'sent';
  end if;
  insert into private.contact_requests (requester_id, recipient_id, message) values (v, p_user, t);
  return 'sent';
end $$;

create function public.colombe_contact_requests() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'name', p.display_name, 'username', p.username,
      'message', r.message, 'created_at', r.created_at) order by r.created_at desc)
    from private.contact_requests r join public.profiles p on p.id = r.requester_id
    where r.recipient_id = v and r.status = 'pending' and private.account_active(r.requester_id)
      and not private.blocked_between(v, r.requester_id)), '[]'::jsonb);
end $$;

-- p_action : 'accept', 'decline' ou 'report' (refuse, bloque et prévient la direction).
create function public.colombe_answer_request(p_id uuid, p_action text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); r private.contact_requests;
begin
  select * into r from private.contact_requests where id = p_id and recipient_id = v and status = 'pending' for update;
  if r.id is null then raise exception 'request_closed' using errcode = '22023'; end if;
  if p_action = 'accept' then
    if not private.account_active(v) or not private.account_active(r.requester_id) or private.blocked_between(v, r.requester_id) then
      raise exception 'recipient_unavailable' using errcode = '42501';
    end if;
    return private.open_request(p_id);
  elsif p_action in ('decline','report') then
    update private.contact_requests set status = 'declined', decided_at = now() where id = p_id;
    if p_action = 'report' then
      insert into public.user_blocks (blocker_id, blocked_id) values (v, r.requester_id) on conflict do nothing;
      insert into public.message_reports (reporter_id, conversation_id, reported_user_id, reason)
        values (v, null, r.requester_id, 'Demande de discussion : ' || r.message);
    end if;
    return null;
  end if;
  raise exception 'invalid_action' using errcode = '22023';
end $$;

alter table public.message_reports alter column conversation_id drop not null;
alter table public.message_reports add column reported_user_id uuid references auth.users(id) on delete set null;
alter table public.message_reports add constraint message_reports_target check (conversation_id is not null or reported_user_id is not null);

create function public.colombe_set_contact_requests(p_accept boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if p_accept is null then raise exception 'invalid_action' using errcode = '22023'; end if;
  perform private.ensure_state(v);
  update private.account_state set accept_requests = p_accept, updated_at = now() where user_id = v;
end $$;

create or replace function public.colombe_my_account() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); s private.account_state;
begin
  select * into s from private.account_state where user_id = v;
  return jsonb_build_object(
    'state', coalesce(s.state, 'active'), 'delete_after', s.delete_after,
    'show_presence', coalesce(s.show_presence, true), 'read_receipts', coalesce(s.read_receipts, true),
    'accept_requests', coalesce(s.accept_requests, true),
    'country_code', s.country_code,
    'username', (select username from public.profiles where id = v));
end $$;

-- 3. Recherche : mes contacts et mon école par nom ; un inconnu seulement par son nom d'utilisateur exact.
create function public.colombe_find_people(p_query text default '') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); q text := lower(btrim(coalesce(p_query, ''))); u text := ltrim(q, '@');
begin
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.relation = 'stranger', lower(x.display_name)) from (
    select p.id, p.display_name, p.username, p.avatar_url, p.avatar_design,
      case when private.has_direct(v, p.id) then 'contact' when private.same_school(v, p.id) then 'school' else 'stranger' end as relation
    from public.profiles p
    where p.id <> v and private.account_active(p.id) and not private.blocked_between(v, p.id)
      and ((private.are_contacts(v, p.id) and (q = '' or strpos(lower(p.display_name), q) > 0 or strpos(coalesce(p.username, ''), u) > 0))
        or (char_length(u) >= 5 and p.username = u
          and coalesce((select accept_requests from private.account_state where user_id = p.id), true)))
    order by lower(p.display_name) limit 300) x), '[]'::jsonb);
end $$;

-- 4. Groupes, présence, appels et annonces -----------------------------------------
create or replace function private.add_to_group(p_conversation uuid, p_members uuid[]) returns integer
language plpgsql security definer set search_path = '' as $$
declare v uuid := (select auth.uid()); n integer;
begin
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_conversation::text, 8));
  insert into public.conversation_members (conversation_id, user_id)
    select p_conversation, u from (select distinct unnest(p_members) u) x
    where u <> v and private.are_contacts(v, u) and private.account_active(u) and not private.blocked_between(v, u)
    on conflict do nothing;
  get diagnostics n = row_count;
  if (select count(*) from public.conversation_members where conversation_id = p_conversation) > 256 then
    raise exception 'group_full' using errcode = '22023';
  end if;
  return n;
end $$;

create or replace function private.shares_conversation(p_other uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.are_contacts((select auth.uid()), p_other)
$$;

-- Une personne bloquée ou un compte arrêté ne peut plus appeler.
create or replace function private.can_invite_to_conversation(p_conversation_id uuid, p_target_user_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and p_target_user_id is not null
    and private.is_conversation_member(p_conversation_id)
    and exists (select 1 from public.conversations c join public.conversation_members cm on cm.conversation_id = c.id
      where c.id = p_conversation_id and c.kind = 'direct' and cm.user_id = p_target_user_id)
    and not private.blocked_between((select auth.uid()), p_target_user_id)
    and private.account_active((select auth.uid())) and private.account_active(p_target_user_id)
$$;

create function private.guard_official_group() returns trigger
language plpgsql security definer set search_path = '' as $$
declare auteur uuid := coalesce((select auth.uid()), case when tg_table_name = 'messages' then (to_jsonb(new) ->> 'sender_id')::uuid end);
begin
  if private.is_official_group(new.conversation_id) and auteur is not null and not private.is_direction(auteur) then
    raise exception 'announcements_only' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger guard_official_group before insert on public.messages for each row execute function private.guard_official_group();
create trigger guard_official_group before insert on public.conversation_attachments for each row execute function private.guard_official_group();
create trigger guard_official_group before insert on public.group_call_sessions for each row execute function private.guard_official_group();

create function private.guard_call_participant() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.conversation_members where conversation_id = new.conversation_id and user_id = new.user_id) then
    raise exception 'participant_not_in_group' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger guard_call_participant before insert or update on public.group_call_participants for each row execute function private.guard_call_participant();

create function public.colombe_can_post(p_conversation uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_conversation_member(p_conversation)
    and (not private.is_official_group(p_conversation) or private.is_direction((select auth.uid())))
$$;

-- Les demandes disparaissent avec le compte effacé.
create function private.forget_requests() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from private.contact_requests where requester_id = new.user_id or recipient_id = new.user_id;
  return new;
end $$;
create trigger forget_requests after update of state on private.account_state
  for each row when (new.state = 'deleted') execute function private.forget_requests();

-- 5. Droits ----------------------------------------------------------------------
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('create_direct_conversation','colombe_request_contact','colombe_contact_requests','colombe_answer_request',
        'colombe_set_contact_requests','colombe_my_account','colombe_find_people','colombe_can_post') loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'private'::regnamespace
      and p.proname in ('same_school','has_direct','are_contacts','is_official_group','is_direction','can_see_profile','can_see_member',
        'open_request','guard_official_group','guard_call_participant','forget_requests') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;
-- Fonctions utilisées par les règles de lecture.
grant execute on function private.can_see_profile(uuid), private.can_see_member(uuid, uuid) to authenticated;
