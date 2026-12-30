-- Les messages qui disparaissent : choisis par discussion, invisibles à l'heure dite, puis vidés avec leurs fichiers.
begin;
create or replace function pg_temp.patch(f regprocedure, a text, b text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(f);
begin
  if position(a in d) = 0 then raise exception 'patch: % ne contient pas %', f, a; end if;
  execute replace(d, a, b);
end $$;
alter table public.conversations add column vanish_days smallint check (vanish_days in (1, 7, 30, 90));
alter table public.messages add column expires_at timestamptz;
create index messages_expiring on public.messages (expires_at) where expires_at is not null and deleted_at is null;
-- L'appareil ne choisit pas la date : elle vient du réglage de la discussion, au moment de l'envoi.
select pg_temp.patch('private.prepare_message()', $a$new.deleted_at := null;$a$,
  $a$new.deleted_at := null;
  new.expires_at := (select now() + make_interval(days => c.vanish_days) from public.conversations c where c.id = new.conversation_id and c.vanish_days is not null);$a$);
-- La lecture reste réservée aux membres ; un message échu ne se lit plus, même avant d'être vidé.
do $$ declare p record; begin
  for p in select policyname from pg_policies where schemaname = 'public' and tablename = 'messages' and cmd = 'SELECT' loop
    execute format('alter policy %I on public.messages using (private.is_conversation_member(conversation_id) and (expires_at is null or expires_at > now()))', p.policyname);
  end loop;
end $$;

-- À deux, chacun peut régler. Dans un groupe, les responsables. Tout le monde le voit dans la discussion.
create function public.colombe_set_vanish(p_conversation uuid, p_days integer) returns void language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); c public.conversations; j smallint := nullif(p_days, 0);
begin
  select * into c from public.conversations where id = p_conversation for update;
  if c.id is null or not private.is_conversation_member(p_conversation) or not private.account_active(v) or (c.kind = 'group' and not private.is_group_admin(p_conversation))
    or exists (select 1 from private.new_talks where conversation_id = p_conversation) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if j is not null and j not in (1, 7, 30, 90) then raise exception 'vanish_invalid' using errcode = '22023'; end if;
  if c.vanish_days is not distinct from j then return; end if;
  update public.conversations set vanish_days = j where id = p_conversation;
  perform public.colombe_send_message(p_conversation, gen_random_uuid(), case when j is null then '⏳ Les nouveaux messages ne disparaissent plus.'
    when j = 1 then '⏳ Les nouveaux messages disparaissent après 24 heures.' else '⏳ Les nouveaux messages disparaissent après ' || j || ' jours.' end, null);
end $$;

-- Pour le serveur « colombe-disparus » : les fichiers partent d'abord, puis le texte.
-- Une discussion signalée attend que la direction ait regardé, trente jours au plus.
create function public.colombe_vanish_due() returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'path', path)), '[]'::jsonb) from (
    select m.id, m.media ->> 'path' as path from public.messages m where m.expires_at <= now() and m.deleted_at is null
      and not exists (select 1 from public.message_reports r where r.conversation_id = m.conversation_id and r.status = 'pending' and r.created_at > now() - interval '30 days')
    order by m.expires_at limit 500) x
$$;
create function public.colombe_vanish(p_ids uuid[]) returns integer language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  update public.messages set body = 'Message supprimé', deleted_at = now(), edited_at = null, reply_to = null, media = null
    where id = any (p_ids) and expires_at <= now() and deleted_at is null;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.colombe_vanish_due(), public.colombe_vanish(uuid[]), public.colombe_set_vanish(uuid, integer) from public, anon, authenticated;
grant execute on function public.colombe_vanish_due(), public.colombe_vanish(uuid[]) to service_role;
grant execute on function public.colombe_set_vanish(uuid, integer) to authenticated;
do $$ begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then return; end if;
  perform cron.schedule('colombe-disparus', '*/10 * * * *', $c$select private.call_task('colombe-disparus') where exists (select 1 from public.messages where expires_at <= now() and deleted_at is null)$c$);
end $$;
commit;
