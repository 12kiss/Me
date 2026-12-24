-- COLOMBE : photos et messages vocaux dans les discussions.
-- Le serveur vérifie le fichier réellement stocké ; le téléphone ne fait que proposer.

update storage.buckets set allowed_mime_types = array(select distinct unnest(allowed_mime_types
  || array['audio/mp4','audio/x-m4a','audio/aac','audio/mpeg','audio/webm','audio/wav']))
  where id = 'colombe-files';

alter table public.messages add column media jsonb;

-- Un fichier est lisible par la discussion seulement s'il y a été partagé, et plus après sa suppression.
drop policy "members read private COLOMBE files" on storage.objects;
create policy "members read private COLOMBE files" on storage.objects for select to authenticated using (
  bucket_id = 'colombe-files' and (
    ((storage.foldername(name))[1] = 'courses' and exists (select 1 from public.learning_resources r where r.object_path = objects.name and r.published))
    or case when (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      then private.is_conversation_member(((storage.foldername(name))[1])::uuid)
        and ((storage.foldername(name))[2] = (select auth.uid())::text
          or exists (select 1 from public.conversation_attachments a where a.object_path = objects.name))
      else false end));

-- Seul colombe_send_media peut remplir la colonne media.
create or replace function private.prepare_message() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.edited_at := null;
  new.deleted_at := null;
  if new.media is not null and current_setting('colombe.media', true) is distinct from new.client_message_id::text then
    new.media := null;
  end if;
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

create function public.colombe_send_media(p_conversation_id uuid, p_client_message_id uuid, p_path text, p_kind text,
  p_caption text default '', p_duration_ms integer default null, p_wave integer[] default null,
  p_width integer default null, p_height integer default null, p_reply_to uuid default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); r uuid; f jsonb; taille bigint; mime text; m jsonb; legende text := btrim(coalesce(p_caption, ''));
begin
  if not private.is_conversation_member(p_conversation_id) then
    raise exception 'Not authorized to send to this conversation.' using errcode = '42501';
  end if;
  if p_client_message_id is null or p_kind is null or p_kind not in ('photo','voice') or char_length(legende) > 1000 then
    raise exception 'Invalid message payload.' using errcode = '22023';
  end if;
  select id into r from public.messages where sender_id = v and client_message_id = p_client_message_id and conversation_id = p_conversation_id;
  if r is not null then return r; end if;
  if p_path is null or array_length(string_to_array(p_path, '/'), 1) <> 3
    or split_part(p_path, '/', 1) <> p_conversation_id::text or split_part(p_path, '/', 2) <> v::text then
    raise exception 'media_not_found' using errcode = '22023';
  end if;
  select metadata into f from storage.objects where bucket_id = 'colombe-files' and name = p_path;
  taille := (f ->> 'size')::bigint;
  mime := split_part(coalesce(f ->> 'mimetype', ''), ';', 1);
  if taille is null then raise exception 'media_not_found' using errcode = '22023'; end if;
  if (p_kind = 'photo' and (mime not in ('image/jpeg','image/png','image/webp') or taille > 5242880))
    or (p_kind = 'voice' and (mime not in ('audio/mp4','audio/x-m4a','audio/aac','audio/mpeg','audio/webm','audio/wav') or taille > 10485760)) then
    raise exception 'media_not_allowed' using errcode = '22023';
  end if;
  if (select coalesce(sum(size_bytes), 0) from public.conversation_attachments where uploader_id = v and created_at > now() - interval '24 hours') + taille > 104857600 then
    raise exception 'media_daily_limit' using errcode = 'P0001';
  end if;
  if p_kind = 'photo' then
    m := jsonb_build_object('kind', 'photo', 'path', p_path, 'size', taille,
      'width', least(greatest(coalesce(p_width, 1), 1), 10000), 'height', least(greatest(coalesce(p_height, 1), 1), 10000));
  else
    if p_duration_ms is null or p_duration_ms not between 500 and 305000 then
      raise exception 'media_not_allowed' using errcode = '22023';
    end if;
    m := jsonb_build_object('kind', 'voice', 'path', p_path, 'size', taille, 'duration_ms', p_duration_ms,
      'wave', coalesce((select jsonb_agg(least(greatest(coalesce(w, 0), 0), 100) order by i) from unnest(p_wave) with ordinality as x(w, i) where i <= 48), '[]'::jsonb));
  end if;
  perform set_config('colombe.media', p_client_message_id::text, true);
  insert into public.messages (conversation_id, sender_id, body, client_message_id, reply_to, media)
    values (p_conversation_id, v, case when legende <> '' then legende when p_kind = 'photo' then '📷 Photo' else '🎤 Message vocal' end,
      p_client_message_id, p_reply_to, m) returning id into r;
  perform set_config('colombe.media', '', true);
  insert into public.conversation_attachments (conversation_id, uploader_id, object_path, file_name, content_type, size_bytes)
    values (p_conversation_id, v, p_path, case when p_kind = 'photo' then 'Photo.jpg' else 'Message vocal' end, mime, taille);
  return r;
end $$;

-- Un vocal ou une photo sans légende ne se « modifie » pas en texte.
create or replace function public.colombe_edit_message(p_id uuid, p_body text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if char_length(btrim(coalesce(p_body, ''))) not between 1 and 5000 then
    raise exception 'Invalid message payload.' using errcode = '22023';
  end if;
  update public.messages set body = btrim(p_body), edited_at = now()
    where id = p_id and sender_id = v and deleted_at is null and created_at > now() - interval '15 minutes' and media is null
      and private.is_conversation_member(conversation_id) and private.account_active(v);
  if not found then raise exception 'edit_not_allowed' using errcode = '42501'; end if;
end $$;

-- Rend le chemin du fichier à effacer. L'accès des autres personnes est coupé tout de suite.
drop function public.colombe_delete_message(uuid);
create function public.colombe_delete_message(p_id uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); chemin text;
begin
  select media ->> 'path' into chemin from public.messages where id = p_id and sender_id = v for update;
  update public.messages set body = 'Message supprimé', deleted_at = now(), edited_at = null, reply_to = null, media = null
    where id = p_id and sender_id = v and deleted_at is null and created_at > now() - interval '48 hours'
      and private.is_conversation_member(conversation_id);
  if not found then raise exception 'delete_not_allowed' using errcode = '42501'; end if;
  delete from public.message_reactions where message_id = p_id;
  if chemin is not null then
    delete from public.conversation_attachments where object_path = chemin and uploader_id = v;
  end if;
  return chemin;
end $$;

-- Signaler un message précis à la direction.
create function public.colombe_report_message(p_id uuid, p_reason text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); m public.messages;
begin
  select * into m from public.messages where id = p_id;
  if m.id is null or m.sender_id = v or not private.is_conversation_member(m.conversation_id) then
    raise exception 'report_not_allowed' using errcode = '42501';
  end if;
  if (select count(*) from public.message_reports where reporter_id = v and created_at > now() - interval '24 hours') >= 30 then
    raise exception 'too_many_reports' using errcode = 'P0001';
  end if;
  insert into public.message_reports (reporter_id, conversation_id, reported_user_id, reason)
    values (v, m.conversation_id, m.sender_id, left(coalesce(nullif(btrim(p_reason), ''), 'Message signalé') || ' — « ' || left(m.body, 300) || ' »', 1000));
end $$;

-- Les fichiers vivent dans l'appareil de chacun. Le serveur garde une copie de passage :
-- effacée 48 heures après l'envoi si tout le monde l'a reçue, et dans tous les cas après 30 jours.
create table private.media_receipts (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  received_at timestamptz not null default now(),
  primary key (message_id, user_id)
);
create index media_receipts_user_idx on private.media_receipts (user_id);
alter table private.media_receipts enable row level security;
revoke all on private.media_receipts from public, anon, authenticated;
create index messages_media_idx on public.messages (sender_id, created_at) where media is not null;

create function public.colombe_media_received(p_message uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  insert into private.media_receipts (message_id, user_id)
    select m.id, v from public.messages m where m.id = p_message and m.media is not null and m.sender_id <> v
      and private.is_conversation_member(m.conversation_id)
    on conflict do nothing;
end $$;

-- Mes fichiers dont la copie du serveur ne sert plus.
create function public.colombe_media_to_clean() returns setof text
language sql stable security definer set search_path = '' as $$
  select m.media ->> 'path' from public.messages m
  where m.sender_id = (select auth.uid()) and m.media is not null and not (m.media ? 'gone')
    and (m.created_at < now() - interval '30 days'
      or (m.created_at < now() - interval '48 hours' and not exists (
        select 1 from public.conversation_members c where c.conversation_id = m.conversation_id and c.user_id <> m.sender_id
          and not exists (select 1 from private.media_receipts r where r.message_id = m.id and r.user_id = c.user_id))))
  order by m.created_at limit 100
$$;

-- Après l'effacement réel, prévient les appareils que la copie du serveur n'existe plus.
create function public.colombe_media_cleaned(p_paths text[]) returns integer
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); n integer;
begin
  update public.messages m set media = m.media || '{"gone": true}'::jsonb
    where m.sender_id = v and m.media ->> 'path' = any (p_paths) and not (m.media ? 'gone')
      and not exists (select 1 from storage.objects o where o.bucket_id = 'colombe-files' and o.name = m.media ->> 'path');
  get diagnostics n = row_count;
  delete from public.conversation_attachments a where a.uploader_id = v and a.object_path = any (p_paths)
    and not exists (select 1 from storage.objects o where o.bucket_id = 'colombe-files' and o.name = a.object_path);
  return n;
end $$;

-- Un compte effacé ne laisse ni photo ni vocal.
create or replace function private.forget_requests() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from private.contact_requests where requester_id = new.user_id or recipient_id = new.user_id;
  update public.messages set media = null where sender_id = new.user_id and media is not null;
  return new;
end $$;

do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('colombe_send_media','colombe_edit_message','colombe_delete_message','colombe_report_message',
        'colombe_media_received','colombe_media_to_clean','colombe_media_cleaned') loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
