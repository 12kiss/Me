-- COLOMBE : sondages, message reçu, texte d'avant modification, transcription des vocaux.
-- N'efface et ne change aucun message existant.

-- 1. Texte d'avant modification ----------------------------------------------
create table private.message_edits (
  id bigint generated always as identity primary key,
  message_id uuid not null references public.messages(id) on delete cascade,
  body text not null,
  written_at timestamptz not null
);
create index message_edits_message_idx on private.message_edits (message_id, id);

-- 2. Transcription : écrite une fois, relue par les membres ---------------------
create table private.voice_transcripts (
  message_id uuid primary key references public.messages(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 20000),
  created_at timestamptz not null default now()
);

-- 3. Votes : une personne, un choix --------------------------------------------
create table public.poll_votes (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  choice smallint not null check (choice between 0 and 5),
  created_at timestamptz not null default now(),
  primary key (message_id, user_id)
);
create index poll_votes_conversation_idx on public.poll_votes (conversation_id);
create index poll_votes_user_idx on public.poll_votes (user_id);

-- 4. Reçu : jusqu'où les messages d'une discussion privée sont arrivés ------------
create table public.conversation_deliveries (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  last_delivered_at timestamptz not null,
  primary key (conversation_id, user_id)
);
create index conversation_deliveries_user_idx on public.conversation_deliveries (user_id);

alter table private.message_edits enable row level security;
alter table private.voice_transcripts enable row level security;
alter table public.poll_votes enable row level security;
alter table public.conversation_deliveries enable row level security;
revoke all on private.message_edits, private.voice_transcripts, public.poll_votes, public.conversation_deliveries
  from public, anon, authenticated;
grant select on public.poll_votes, public.conversation_deliveries to authenticated;
create policy "members read votes" on public.poll_votes for select to authenticated
  using (private.is_conversation_member(conversation_id));
-- Même règle que « lu » : visible seulement si les deux personnes l'acceptent.
create policy "direct members read deliveries" on public.conversation_deliveries for select to authenticated
  using (user_id = (select auth.uid()) or private.can_see_reads(conversation_id, user_id));

-- Garde le texte d'avant ; efface toutes les traces d'un message supprimé.
create function private.keep_message_trace() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.deleted_at is not null then
    delete from private.message_edits where message_id = new.id;
    delete from private.voice_transcripts where message_id = new.id;
    delete from public.poll_votes where message_id = new.id;
  elsif new.body is distinct from old.body and new.edited_at is not null then
    insert into private.message_edits (message_id, body, written_at)
      values (new.id, old.body, coalesce(old.edited_at, old.created_at));
  end if;
  if old.media is not null and new.media is null then
    delete from private.voice_transcripts where message_id = new.id;
  end if;
  return null;
end $$;
create trigger keep_message_trace after update on public.messages
  for each row execute function private.keep_message_trace();

create function public.colombe_message_history(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if not exists (select 1 from public.messages m where m.id = p_id and m.deleted_at is null
      and private.is_conversation_member(m.conversation_id)) then
    raise exception 'history_not_allowed' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('body', x.body, 'at', x.written_at) order by x.id)
    from (select * from private.message_edits where message_id = p_id order by id desc limit 20) x), '[]'::jsonb);
end $$;

create function public.colombe_transcript(p_id uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  return (select t.body from private.voice_transcripts t join public.messages m on m.id = t.message_id
    where m.id = p_id and m.deleted_at is null and private.is_conversation_member(m.conversation_id));
end $$;

-- Appelée seulement par la fonction serveur qui transcrit.
create function public.colombe_save_transcript(p_id uuid, p_text text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into private.voice_transcripts (message_id, body)
    select m.id, left(btrim(p_text), 20000) from public.messages m
    where m.id = p_id and m.deleted_at is null and m.media ->> 'kind' = 'voice' and btrim(coalesce(p_text, '')) <> ''
    on conflict do nothing;
end $$;

create function public.colombe_send_poll(p_conversation_id uuid, p_client_message_id uuid, p_question text, p_options text[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); r uuid; q text := btrim(coalesce(p_question, '')); o text[];
begin
  if not private.is_conversation_member(p_conversation_id) then
    raise exception 'Not authorized to send to this conversation.' using errcode = '42501';
  end if;
  select array_agg(btrim(x) order by i) into o from unnest(p_options) with ordinality as u(x, i) where btrim(coalesce(x, '')) <> '';
  if p_client_message_id is null or char_length(q) not between 1 and 300 or coalesce(cardinality(o), 0) not between 2 and 6
    or exists (select 1 from unnest(o) x where char_length(x) > 80)
    or (select count(distinct lower(x)) from unnest(o) x) <> cardinality(o) then
    raise exception 'poll_invalid' using errcode = '22023';
  end if;
  select id into r from public.messages where sender_id = v and client_message_id = p_client_message_id and conversation_id = p_conversation_id;
  if r is not null then return r; end if;
  perform set_config('colombe.media', p_client_message_id::text, true);
  insert into public.messages (conversation_id, sender_id, body, client_message_id, media)
    values (p_conversation_id, v, '📊 ' || q, p_client_message_id, jsonb_build_object('kind', 'poll', 'options', to_jsonb(o)))
    returning id into r;
  perform set_config('colombe.media', '', true);
  return r;
end $$;

-- Voter, changer d'avis, ou retirer son vote (null).
create function public.colombe_vote(p_message_id uuid, p_choice integer) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); m public.messages;
begin
  select * into m from public.messages where id = p_message_id and deleted_at is null and media ->> 'kind' = 'poll';
  if m.id is null or not private.is_conversation_member(m.conversation_id) or not private.account_active(v)
    or exists (select 1 from public.conversations k join public.conversation_members c on c.conversation_id = k.id
      where k.id = m.conversation_id and k.kind = 'direct' and c.user_id <> v and private.blocked_between(v, c.user_id)) then
    raise exception 'vote_not_allowed' using errcode = '42501';
  end if;
  if p_choice is null then
    delete from public.poll_votes where message_id = m.id and user_id = v;
  elsif p_choice < 0 or p_choice >= jsonb_array_length(m.media -> 'options') then
    raise exception 'vote_invalid' using errcode = '22023';
  else
    insert into public.poll_votes (message_id, user_id, conversation_id, choice) values (m.id, v, m.conversation_id, p_choice)
      on conflict (message_id, user_id) do update set choice = excluded.choice, created_at = now();
  end if;
end $$;

-- L'appareil dit : « tout ce qui m'est destiné est arrivé ». N'écrit que s'il y a du nouveau.
create function public.colombe_mark_delivered() returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  insert into public.conversation_deliveries as d (conversation_id, user_id, last_delivered_at)
    select c.id, v, l.created_at from public.conversation_members k
      join public.conversations c on c.id = k.conversation_id and c.kind = 'direct'
      cross join lateral (select m.created_at from public.messages m where m.conversation_id = c.id and m.sender_id <> v
        order by m.created_at desc limit 1) l
      where k.user_id = v
    on conflict (conversation_id, user_id) do update set last_delivered_at = excluded.last_delivered_at
      where d.last_delivered_at < excluded.last_delivered_at;
end $$;

-- Un sondage n'a pas de fichier : il ne doit pas entrer dans le ménage des fichiers.
create or replace function public.colombe_media_to_clean() returns setof text
language sql stable security definer set search_path = '' as $$
  select m.media ->> 'path' from public.messages m
  where m.sender_id = (select auth.uid()) and m.media is not null and m.media ? 'path' and not (m.media ? 'gone')
    and (m.created_at < now() - interval '30 days'
      or (m.created_at < now() - interval '48 hours' and not exists (
        select 1 from public.conversation_members c where c.conversation_id = m.conversation_id and c.user_id <> m.sender_id
          and not exists (select 1 from private.media_receipts r where r.message_id = m.id and r.user_id = c.user_id))))
  order by m.created_at limit 100
$$;

-- Un compte effacé ne laisse ni vote, ni ancien texte.
create function private.forget_message_traces() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from private.message_edits e using public.messages m where m.id = e.message_id and m.sender_id = new.user_id;
  delete from public.poll_votes where user_id = new.user_id;
  delete from public.conversation_deliveries where user_id = new.user_id;
  return null;
end $$;
create trigger forget_message_traces after update of state on private.account_state
  for each row when (new.state = 'deleted') execute function private.forget_message_traces();

do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('colombe_message_history','colombe_transcript','colombe_save_transcript','colombe_send_poll',
        'colombe_vote','colombe_mark_delivered','colombe_media_to_clean') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    if f::text like '%colombe_save_transcript%' then
      execute format('grant execute on function %s to service_role', f);
    else
      execute format('grant execute on function %s to authenticated', f);
    end if;
  end loop;
  revoke all on function private.keep_message_trace(), private.forget_message_traces() from public, anon, authenticated;
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.poll_votes, public.conversation_deliveries;
  end if;
end $$;
