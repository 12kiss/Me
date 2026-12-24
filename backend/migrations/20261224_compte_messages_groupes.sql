-- COLOMBE 0.2.0 : compte, présence, messages modifiables, groupes, tableau de bord.
-- N'efface aucune donnée existante. Toutes les écritures sensibles passent par des fonctions.

-- 1. État du compte ---------------------------------------------------------
create table private.account_state (
  user_id uuid primary key references auth.users(id) on delete cascade,
  state text not null default 'active' check (state in ('active','paused','deleting','deleted')),
  delete_after timestamptz,
  delete_reason text check (char_length(delete_reason) <= 300),
  show_presence boolean not null default true,
  read_receipts boolean not null default true,
  country_code text references public.countries(code),
  last_seen_at timestamptz,
  updated_at timestamptz not null default now(),
  check ((state = 'deleting') = (delete_after is not null))
);
alter table private.account_state enable row level security;
revoke all on private.account_state from public, anon, authenticated;

alter table public.profiles add column username text
  check (username ~ '^[a-z0-9]([a-z0-9.]{3,28})[a-z0-9]$' and username !~ '\.\.');
create unique index profiles_username_key on public.profiles (username);

-- Le registre de l'école garde le nom de l'élève après la suppression de son compte.
alter table public.school_memberships add column registry_name text;

create function private.account_active(p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select state = 'active' from private.account_state where user_id = p_user), true)
$$;

create function private.blocked_between(p_a uuid, p_b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.user_blocks
    where (blocker_id = p_a and blocked_id = p_b) or (blocker_id = p_b and blocked_id = p_a))
$$;

create function private.shares_conversation(p_other uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.conversation_members a
    join public.conversation_members b on b.conversation_id = a.conversation_id
    where a.user_id = (select auth.uid()) and b.user_id = p_other)
$$;

-- Vrai si la personne vient de prouver son identité (mot de passe ou code TOTP).
-- Si la double authentification est active, elle est exigée.
create function private.recently_verified() returns boolean
language sql stable security definer set search_path = '' as $$
  with j as (select nullif(current_setting('request.jwt.claims', true), '')::jsonb as c)
  select coalesce((select bool_or((a ->> 'timestamp')::bigint > extract(epoch from now() - interval '15 minutes'))
      from j, jsonb_array_elements(case when jsonb_typeof(j.c -> 'amr') = 'array' then j.c -> 'amr' else '[]'::jsonb end) a
      where a ->> 'method' in ('password','totp','otp','oauth')), false)
    and (not exists (select 1 from auth.mfa_factors f
        where f.user_id = (select auth.uid()) and f.status::text = 'verified')
      or private.admin_aal2())
$$;

create function private.require_user() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := (select auth.uid());
begin
  if v is null then raise exception 'Connexion requise.' using errcode = '42501'; end if;
  return v;
end $$;

create function private.ensure_state(p_user uuid) returns void
language sql security definer set search_path = '' as $$
  insert into private.account_state (user_id) values (p_user) on conflict do nothing
$$;

create function public.colombe_my_account() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); s private.account_state;
begin
  select * into s from private.account_state where user_id = v;
  return jsonb_build_object(
    'state', coalesce(s.state, 'active'), 'delete_after', s.delete_after,
    'show_presence', coalesce(s.show_presence, true), 'read_receipts', coalesce(s.read_receipts, true),
    'country_code', s.country_code,
    'username', (select username from public.profiles where id = v));
end $$;

create function public.colombe_set_username(p_username text) returns text
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); n text := lower(btrim(coalesce(p_username, '')));
begin
  if n !~ '^[a-z0-9]([a-z0-9.]{3,28})[a-z0-9]$' or n ~ '\.\.' then
    raise exception 'username_invalid' using errcode = '22023';
  end if;
  if n in ('admin','administrateur','colombe','colombe.ia','support','securite','ecole','direction') then
    raise exception 'username_taken' using errcode = '23505';
  end if;
  begin
    update public.profiles set username = n where id = v;
  exception when unique_violation then
    raise exception 'username_taken' using errcode = '23505';
  end;
  return n;
end $$;

create function public.colombe_set_privacy(p_show_presence boolean, p_read_receipts boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  perform private.ensure_state(v);
  update private.account_state set show_presence = coalesce(p_show_presence, show_presence),
    read_receipts = coalesce(p_read_receipts, read_receipts), updated_at = now() where user_id = v;
end $$;

create function public.colombe_set_country(p_code text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if p_code is not null and not exists (select 1 from public.countries where code = p_code) then
    raise exception 'country_unknown' using errcode = '22023';
  end if;
  perform private.ensure_state(v);
  update private.account_state set country_code = p_code, updated_at = now() where user_id = v;
end $$;

create function public.colombe_pause_account(p_pause boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  perform private.ensure_state(v);
  update private.account_state set state = case when p_pause then 'paused' else 'active' end, updated_at = now()
    where user_id = v and state in ('active','paused');
  if not found then raise exception 'account_not_active' using errcode = '22023'; end if;
end $$;

create function public.colombe_request_deletion(p_reason text default null) returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); fin timestamptz := now() + interval '30 days';
begin
  if not private.recently_verified() then
    raise exception 'reauthentication_needed' using errcode = '42501';
  end if;
  if exists (select 1 from private.colombe_platform_admins where user_id = v) then
    raise exception 'platform_admin' using errcode = '42501';
  end if;
  if exists (select 1 from public.school_memberships m where m.user_id = v and m.role = 'admin'
      and not exists (select 1 from public.school_memberships o where o.school_id = m.school_id
        and o.role = 'admin' and o.user_id <> v and private.account_active(o.user_id))) then
    raise exception 'last_school_admin' using errcode = '42501';
  end if;
  perform private.ensure_state(v);
  update private.account_state set state = 'deleting', delete_after = fin,
    delete_reason = left(nullif(btrim(p_reason), ''), 300), updated_at = now()
    where user_id = v and state in ('active','paused');
  if not found then
    select delete_after into fin from private.account_state where user_id = v;
  end if;
  return fin;
end $$;

create function public.colombe_cancel_deletion() returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  update private.account_state set state = 'active', delete_after = null, delete_reason = null, updated_at = now()
    where user_id = v and state = 'deleting' and delete_after > now();
  if not found then raise exception 'nothing_to_cancel' using errcode = '22023'; end if;
end $$;

-- 2. Présence et appareils ---------------------------------------------------
create function public.colombe_ping() returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  insert into private.account_state as s (user_id, last_seen_at) values (v, now())
  on conflict (user_id) do update set last_seen_at = now()
    where s.last_seen_at is null or s.last_seen_at < now() - interval '30 seconds';
end $$;

-- Réciproque : qui cache sa présence ne voit pas celle des autres.
create function public.colombe_presence(p_user uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); s private.account_state;
begin
  select * into s from private.account_state where user_id = p_user;
  if s.user_id is null or s.last_seen_at is null or s.state <> 'active' or not s.show_presence
    or not coalesce((select show_presence from private.account_state where user_id = v), true)
    or not private.shares_conversation(p_user) or private.blocked_between(v, p_user) then
    return jsonb_build_object('visible', false);
  end if;
  return jsonb_build_object('visible', true, 'online', s.last_seen_at > now() - interval '2 minutes', 'last_seen', s.last_seen_at);
end $$;

create function public.colombe_my_sessions() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user();
  moi text := nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'session_id';
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'agent', user_agent, 'current', id::text = moi,
      'last_used', greatest(created_at, updated_at, refreshed_at at time zone 'UTC')) order by (id::text = moi) desc, created_at desc)
    from auth.sessions where user_id = v), '[]'::jsonb);
end $$;

create function public.colombe_revoke_session(p_session uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  delete from auth.sessions where id = p_session and user_id = v;
end $$;

-- 3. Copie de mes données ----------------------------------------------------
create function public.colombe_export_my_data() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  return jsonb_build_object('format', 'colombe-1', 'exporte_le', now(),
    'profil', (select to_jsonb(p) from public.profiles p where id = v),
    'email', (select email from auth.users where id = v),
    'reglages', (select to_jsonb(s) - 'user_id' from private.account_state s where user_id = v),
    'conversations', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'type', c.kind, 'titre', c.title, 'depuis', m.joined_at))
      from public.conversation_members m join public.conversations c on c.id = m.conversation_id where m.user_id = v), '[]'),
    'mes_messages', coalesce((select jsonb_agg(jsonb_build_object('conversation', conversation_id, 'texte', body, 'date', created_at) order by created_at)
      from public.messages where sender_id = v and deleted_at is null), '[]'),
    'ecoles', coalesce((select jsonb_agg(jsonb_build_object('ecole', s.name, 'role', m.role)) from public.school_memberships m
      join public.schools s on s.id = m.school_id where m.user_id = v), '[]'),
    'devoirs', coalesce((select jsonb_agg(jsonb_build_object('titre', i.title, 'reponse', b.answer, 'rendu_le', b.submitted_at, 'note', b.score, 'commentaire', b.feedback))
      from public.school_submissions b join public.school_items i on i.id = b.item_id where b.student_id = v), '[]'),
    'presences', coalesce((select jsonb_agg(jsonb_build_object('jour', day, 'statut', status)) from public.school_attendance where student_id = v), '[]'),
    'personnes_bloquees', coalesce((select jsonb_agg(p.display_name) from public.user_blocks b join public.profiles p on p.id = b.blocked_id where b.blocker_id = v), '[]'));
end $$;

-- 4. Messages : réponse, modification, suppression, réactions, accusés ---------
alter table public.messages
  add column edited_at timestamptz,
  add column deleted_at timestamptz,
  add column reply_to uuid references public.messages(id) on delete set null;
create index messages_reply_to_idx on public.messages (reply_to) where reply_to is not null;

create table public.message_reactions (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  emoji text not null check (emoji in ('👍','❤️','😂','😮','😢','🙏')),
  created_at timestamptz not null default now(),
  primary key (message_id, user_id)
);
create index message_reactions_conversation_idx on public.message_reactions (conversation_id);
create index message_reactions_user_idx on public.message_reactions (user_id);
alter table public.message_reactions enable row level security;
revoke all on public.message_reactions from public, anon, authenticated;
grant select on public.message_reactions to authenticated;
create policy "members read reactions" on public.message_reactions for select to authenticated
  using (private.is_conversation_member(conversation_id));

-- Empêche un client de falsifier ces colonnes et protège les comptes fermés.
create function private.prepare_message() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.edited_at := null;
  new.deleted_at := null;
  if new.reply_to is not null and not exists (select 1 from public.messages
      where id = new.reply_to and conversation_id = new.conversation_id) then
    new.reply_to := null;
  end if;
  if not private.account_active(new.sender_id) then
    raise exception 'account_not_active' using errcode = '42501';
  end if;
  if exists (select 1 from public.conversations c join public.conversation_members m on m.conversation_id = c.id
      where c.id = new.conversation_id and c.kind = 'direct' and m.user_id <> new.sender_id
        and not private.account_active(m.user_id)) then
    raise exception 'recipient_unavailable' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger prepare_message before insert on public.messages
  for each row execute function private.prepare_message();

create function public.colombe_send_message(p_conversation_id uuid, p_client_message_id uuid, p_body text, p_reply_to uuid default null)
returns uuid language plpgsql set search_path = '' as $$
declare caller uuid := (select auth.uid()); r uuid;
begin
  if caller is null or not private.is_conversation_member(p_conversation_id) then
    raise exception 'Not authorized to send to this conversation.' using errcode = '42501';
  end if;
  if p_client_message_id is null or char_length(coalesce(p_body, '')) not between 1 and 5000 then
    raise exception 'Invalid message payload.' using errcode = '22023';
  end if;
  insert into public.messages (conversation_id, sender_id, body, client_message_id, reply_to)
    values (p_conversation_id, caller, p_body, p_client_message_id, p_reply_to)
    on conflict (sender_id, client_message_id) where client_message_id is not null do nothing
    returning id into r;
  if r is null then
    select id into r from public.messages where sender_id = caller
      and client_message_id = p_client_message_id and conversation_id = p_conversation_id;
    if r is null then raise exception 'Message identifier was already used.' using errcode = '23505'; end if;
  end if;
  return r;
end $$;

create function public.colombe_edit_message(p_id uuid, p_body text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if char_length(btrim(coalesce(p_body, ''))) not between 1 and 5000 then
    raise exception 'Invalid message payload.' using errcode = '22023';
  end if;
  update public.messages set body = btrim(p_body), edited_at = now()
    where id = p_id and sender_id = v and deleted_at is null and created_at > now() - interval '15 minutes'
      and private.is_conversation_member(conversation_id) and private.account_active(v);
  if not found then raise exception 'edit_not_allowed' using errcode = '42501'; end if;
end $$;

create function public.colombe_delete_message(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  update public.messages set body = 'Message supprimé', deleted_at = now(), edited_at = null, reply_to = null
    where id = p_id and sender_id = v and deleted_at is null and created_at > now() - interval '48 hours'
      and private.is_conversation_member(conversation_id);
  if not found then raise exception 'delete_not_allowed' using errcode = '42501'; end if;
  delete from public.message_reactions where message_id = p_id;
end $$;

create function public.colombe_react(p_message_id uuid, p_emoji text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); c uuid;
begin
  select conversation_id into c from public.messages where id = p_message_id and deleted_at is null;
  if c is null or not private.is_conversation_member(c) or not private.account_active(v) then
    raise exception 'reaction_not_allowed' using errcode = '42501';
  end if;
  if exists (select 1 from public.conversations k join public.conversation_members m on m.conversation_id = k.id
      where k.id = c and k.kind = 'direct' and m.user_id <> v and private.blocked_between(v, m.user_id)) then
    raise exception 'reaction_not_allowed' using errcode = '42501';
  end if;
  if p_emoji is null then
    delete from public.message_reactions where message_id = p_message_id and user_id = v;
  else
    insert into public.message_reactions (message_id, user_id, conversation_id, emoji) values (p_message_id, v, c, p_emoji)
      on conflict (message_id, user_id) do update set emoji = excluded.emoji, created_at = now();
  end if;
end $$;

-- Accusés de lecture : visibles seulement si les deux personnes les acceptent.
create function private.can_see_reads(p_conversation uuid, p_owner uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_conversation_member(p_conversation)
    and exists (select 1 from public.conversations where id = p_conversation and kind = 'direct')
    and coalesce((select read_receipts from private.account_state where user_id = p_owner), true)
    and coalesce((select read_receipts from private.account_state where user_id = (select auth.uid())), true)
$$;
create policy "direct members read each other cursor" on public.conversation_reads for select to authenticated
  using (private.can_see_reads(conversation_id, user_id));

-- 5. Discussions privées sans doublon, et groupes ------------------------------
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
  insert into public.conversations (kind, created_by) values ('direct', v) returning id into c;
  insert into public.conversation_members (conversation_id, user_id) values (c, v), (c, other_user_id);
  return c;
end $$;

alter table public.conversation_members add column role text not null default 'member' check (role in ('admin','member'));

create function private.is_group_admin(p_conversation uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.conversation_members m join public.conversations c on c.id = m.conversation_id
    where c.id = p_conversation and c.kind = 'group' and m.user_id = (select auth.uid()) and m.role = 'admin')
$$;

create function private.clean_group_title(p_title text) returns text
language plpgsql immutable set search_path = '' as $$
declare t text := regexp_replace(btrim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if char_length(t) not between 2 and 60 or lower(t) = 'groupe colombe' then
    raise exception 'group_title_invalid' using errcode = '22023';
  end if;
  return t;
end $$;

-- Ajoute seulement des personnes avec qui l'on parle déjà, actives et non bloquées.
create function private.add_to_group(p_conversation uuid, p_members uuid[]) returns integer
language plpgsql security definer set search_path = '' as $$
declare v uuid := (select auth.uid()); n integer;
begin
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_conversation::text, 8));
  insert into public.conversation_members (conversation_id, user_id)
    select p_conversation, u from (select distinct unnest(p_members) u) x
    where u <> v and private.shares_conversation(u) and private.account_active(u) and not private.blocked_between(v, u)
    on conflict do nothing;
  get diagnostics n = row_count;
  if (select count(*) from public.conversation_members where conversation_id = p_conversation) > 256 then
    raise exception 'group_full' using errcode = '22023';
  end if;
  return n;
end $$;

create function public.colombe_create_group(p_title text, p_members uuid[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); c uuid; t text := private.clean_group_title(p_title);
begin
  if not private.account_active(v) then raise exception 'account_not_active' using errcode = '42501'; end if;
  if (select count(*) from public.conversations where created_by = v and kind = 'group' and created_at > now() - interval '1 day') >= 10 then
    raise exception 'too_many_groups' using errcode = 'P0001';
  end if;
  insert into public.conversations (kind, title, created_by) values ('group', t, v) returning id into c;
  insert into public.conversation_members (conversation_id, user_id, role) values (c, v, 'admin');
  if private.add_to_group(c, p_members) = 0 then
    raise exception 'group_needs_members' using errcode = '22023';
  end if;
  return c;
end $$;

create function public.colombe_group_add(p_conversation uuid, p_members uuid[]) returns integer
language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_group_admin(p_conversation) then raise exception 'Forbidden' using errcode = '42501'; end if;
  return private.add_to_group(p_conversation, p_members);
end $$;

create function public.colombe_group_rename(p_conversation uuid, p_title text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_group_admin(p_conversation) then raise exception 'Forbidden' using errcode = '42501'; end if;
  update public.conversations set title = private.clean_group_title(p_title) where id = p_conversation;
end $$;

create function public.colombe_group_set_role(p_conversation uuid, p_user uuid, p_role text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_group_admin(p_conversation) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_user = (select auth.uid()) then raise exception 'use_leave' using errcode = '22023'; end if;
  update public.conversation_members set role = p_role where conversation_id = p_conversation and user_id = p_user;
end $$;

-- Retire quelqu'un, ou quitte le groupe si p_user est soi-même.
create function public.colombe_group_remove(p_conversation uuid, p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if not exists (select 1 from public.conversations where id = p_conversation and kind = 'group' and title <> 'Groupe COLOMBE') then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if p_user <> v and not private.is_group_admin(p_conversation) then raise exception 'Forbidden' using errcode = '42501'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_conversation::text, 8));
  delete from public.conversation_members where conversation_id = p_conversation and user_id = p_user;
  -- Un groupe garde toujours un responsable : le plus ancien membre prend la suite.
  if not exists (select 1 from public.conversation_members where conversation_id = p_conversation and role = 'admin') then
    update public.conversation_members set role = 'admin' where conversation_id = p_conversation
      and user_id = (select user_id from public.conversation_members where conversation_id = p_conversation order by joined_at, user_id limit 1);
  end if;
end $$;

-- 6. Tableau de bord de la direction ------------------------------------------
create function public.colombe_dashboard() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode = '42501'; end if;
  return jsonb_build_object(
    'online', (select count(*) from private.account_state where last_seen_at > now() - interval '5 minutes'),
    'today', (select count(*) from private.account_state where last_seen_at > now() - interval '24 hours'),
    'accounts', (select count(*) from auth.users u where not exists (select 1 from private.account_state s where s.user_id = u.id and s.state = 'deleted')),
    'countries', coalesce((select jsonb_agg(x) from (select c.name, count(*) as accounts,
        count(*) filter (where s.last_seen_at > now() - interval '5 minutes') as online
      from private.account_state s join public.countries c on c.code = s.country_code where s.state <> 'deleted'
      group by c.name order by 3 desc, 2 desc, 1 limit 60) x), '[]'),
    'teachers', coalesce((select jsonb_agg(x) from (
      select rank() over (order by published * 2 + graded desc) as rank, name, school, published, graded, published * 2 + graded as points
      from (select coalesce(m.registry_name, p.display_name) as name, s.name as school,
          (select count(*) from public.school_items i where i.created_by = m.user_id and i.school_id = m.school_id and i.published and i.created_at > now() - interval '30 days') as published,
          (select count(*) from public.school_submissions b where b.graded_by = m.user_id and b.school_id = m.school_id and b.graded_at > now() - interval '30 days') as graded
        from public.school_memberships m join public.profiles p on p.id = m.user_id join public.schools s on s.id = m.school_id
        where m.role = 'teacher') t order by points desc, name limit 100) x), '[]'));
end $$;

-- 7. Effacement après 30 jours (appelé seulement par le serveur) -----------------
create function public.colombe_accounts_to_purge() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select user_id from private.account_state where state = 'deleting' and delete_after <= now() order by delete_after limit 50
$$;

create function public.colombe_purge_account(p_user uuid) returns text[]
language plpgsql security definer set search_path = '' as $$
declare fichiers text[]; g record;
begin
  perform 1 from private.account_state where user_id = p_user and state = 'deleting' and delete_after <= now() for update;
  if not found then raise exception 'not_due' using errcode = '22023'; end if;
  select coalesce(array_agg(object_path), '{}') into fichiers from public.conversation_attachments where uploader_id = p_user;
  delete from public.conversation_attachments where uploader_id = p_user;
  update public.school_memberships m set registry_name = coalesce(m.registry_name, p.display_name)
    from public.profiles p where p.id = m.user_id and m.user_id = p_user;
  for g in select m.conversation_id from public.conversation_members m join public.conversations c on c.id = m.conversation_id
      where m.user_id = p_user and c.kind = 'group' loop
    delete from public.conversation_members where conversation_id = g.conversation_id and user_id = p_user;
    if exists (select 1 from public.conversations where id = g.conversation_id and title <> 'Groupe COLOMBE')
      and not exists (select 1 from public.conversation_members where conversation_id = g.conversation_id and role = 'admin') then
      update public.conversation_members set role = 'admin' where conversation_id = g.conversation_id
        and user_id = (select user_id from public.conversation_members where conversation_id = g.conversation_id order by joined_at, user_id limit 1);
    end if;
  end loop;
  delete from public.message_reactions where user_id = p_user;
  delete from public.conversation_reads where user_id = p_user;
  delete from public.user_blocks where blocker_id = p_user or blocked_id = p_user;
  delete from public.colombe_ai_usage where user_id = p_user;
  delete from public.learning_exercise_submissions where user_id = p_user;
  delete from public.school_events where user_id = p_user;
  delete from public.school_notifications where user_id = p_user;
  delete from public.school_membership_requests where user_id = p_user and status = 'pending';
  update public.profiles set display_name = 'Compte supprimé', username = null, avatar_url = null,
    avatar_design = null, status_text = null, presence_status = 'away', app_role = 'member' where id = p_user;
  update private.account_state set state = 'deleted', delete_after = null, delete_reason = null, country_code = null,
    last_seen_at = null, show_presence = false, read_receipts = false, updated_at = now() where user_id = p_user;
  return fichiers;
end $$;

-- 8. Droits : rien n'est ouvert aux visiteurs non connectés -----------------------
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('colombe_my_account','colombe_set_username','colombe_set_privacy','colombe_set_country','colombe_pause_account',
        'colombe_request_deletion','colombe_cancel_deletion','colombe_ping','colombe_presence','colombe_my_sessions','colombe_revoke_session',
        'colombe_export_my_data','colombe_send_message','colombe_edit_message','colombe_delete_message','colombe_react','create_direct_conversation',
        'colombe_create_group','colombe_group_add','colombe_group_rename','colombe_group_set_role','colombe_group_remove','colombe_dashboard') loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('colombe_accounts_to_purge','colombe_purge_account') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'private'::regnamespace
      and p.proname in ('account_active','blocked_between','shares_conversation','recently_verified','require_user','ensure_state','prepare_message',
        'is_group_admin','clean_group_title','add_to_group','can_see_reads') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;
-- Seule fonction privée utilisée par une règle de lecture.
grant execute on function private.can_see_reads(uuid, uuid) to authenticated;

do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.message_reactions, public.conversation_reads;
  end if;
end $$;
