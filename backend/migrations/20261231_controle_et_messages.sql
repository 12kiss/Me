-- Des documents que l'on peut contrôler, le numéro national de l'élève, les messages programmés, et les limites de l'atelier IA.
begin;
create or replace function pg_temp.patch(f regprocedure, a text, b text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(f);
begin
  if position(a in d) = 0 then raise exception 'patch: % ne contient pas %', f, a; end if;
  execute replace(d, a, b);
end $$;

-- 1. Le contrôle des bulletins et des reçus ------------------------------------------------------
create table private.school_seals (
  code text primary key,
  kind text not null check (kind in ('report','receipt')),
  object_id uuid not null,
  school_id uuid not null references public.schools(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (kind, object_id)
);
create index on private.school_seals (school_id);
alter table private.school_seals enable row level security;
revoke all on private.school_seals from public, anon, authenticated;
-- Seule une personne qui voit déjà le document reçoit son code.
create function public.colombe_seals(p_kind text, p_ids uuid[]) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if p_kind not in ('report','receipt') or coalesce(cardinality(p_ids), 0) not between 1 and 500 then raise exception 'seal_invalid' using errcode = '22023'; end if;
  insert into private.school_seals (code, kind, object_id, school_id)
    select upper(left(replace(gen_random_uuid()::text, '-', ''), 24)), p_kind, x.id, x.school_id from (
      select c.id, c.school_id from public.school_report_cards c where p_kind = 'report' and c.id = any (p_ids) and c.published and (
        private.school_role(c.school_id, array['admin']) or private.school_can(c.school_id, 'results.view', c.class_id)
        or (private.school_active(c.school_id) and (c.student_id = v or private.parent_of(c.school_id, c.student_id) or private.school_teaches(c.school_id, c.class_id, null))))
      union all
      select f.id, f.school_id from public.school_fee_payments f where p_kind = 'receipt' and f.id = any (p_ids) and private.sees_fee_payment(f.school_id, f.student_id)) x
    on conflict (kind, object_id) do nothing;
  return (select coalesce(jsonb_object_agg(s.object_id, s.code), '{}'::jsonb) from private.school_seals s where s.kind = p_kind and s.object_id = any (p_ids) and (
    (p_kind = 'receipt' and private.sees_fee_payment(s.school_id, (select student_id from public.school_fee_payments where id = s.object_id)))
    or (p_kind = 'report' and exists (select 1 from public.school_report_cards c where c.id = s.object_id and c.published and (
      private.school_role(c.school_id, array['admin']) or private.school_can(c.school_id, 'results.view', c.class_id)
      or (private.school_active(c.school_id) and (c.student_id = v or private.parent_of(c.school_id, c.student_id) or private.school_teaches(c.school_id, c.class_id, null))))))));
end $$;
-- « Amani Baraka Ngbadhego » devient « Amani B. N. » : assez pour comparer avec le papier.
create function private.short_name(p text) returns text language sql immutable set search_path = '' as $$
  select coalesce(string_agg(case when n = 1 then w else left(w, 1) || '.' end, ' ' order by n), '') from regexp_split_to_table(btrim(coalesce(p, '')), '\s+') with ordinality as t(w, n)
$$;
-- Ouverte au public par le serveur « colombe-verifier » seulement.
create function public.colombe_check_seal(p_code text) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare s private.school_seals;
begin
  select * into s from private.school_seals where code = upper(regexp_replace(coalesce(p_code, ''), '[^0-9A-Za-z]', '', 'g'));
  if s.code is null then return null; end if;
  if s.kind = 'report' then
    return (select jsonb_build_object('kind', 'report', 'school', e.name, 'valid', c.published, 'student', private.short_name(private.school_name_of(c.school_id, c.student_id)), 'class', k.name, 'term', t.name,
        'total', c.total, 'total_max', c.total_max, 'percent', c.percent, 'rank', c.rank, 'class_size', c.class_size, 'day', c.validated_at)
      from public.school_report_cards c join public.schools e on e.id = c.school_id left join public.school_classes k on k.id = c.class_id left join public.school_terms t on t.id = c.term_id where c.id = s.object_id);
  end if;
  return (select jsonb_build_object('kind', 'receipt', 'school', e.name, 'valid', p.cancelled_at is null and f.cancelled_at is null, 'student', private.short_name(private.school_name_of(p.school_id, p.student_id)), 'fee', f.title,
      'amount', p.amount, 'currency', f.currency, 'day', p.recorded_at)
    from public.school_fee_payments p join public.school_fees f on f.id = p.fee_id join public.schools e on e.id = p.school_id where p.id = s.object_id);
end $$;

-- 2. Le numéro donné à l'élève par le ministère ----------------------------------------------------
alter table public.school_memberships add column national_number text check (national_number ~ '^[A-Za-z0-9][A-Za-z0-9 /_.-]{2,38}$');
create unique index school_memberships_national on public.school_memberships (school_id, lower(national_number)) where national_number is not null;
create function public.colombe_set_national(p_school uuid, p_user uuid, p_number text) returns void language plpgsql security definer set search_path = '' as $$
declare n text := nullif(btrim(coalesce(p_number, '')), '');
begin
  if not private.school_can(p_school, 'pupils.manage', null) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if n is not null and n !~ '^[A-Za-z0-9][A-Za-z0-9 /_.-]{2,38}$' then raise exception 'national_invalid' using errcode = '22023'; end if;
  if exists (select 1 from public.school_memberships where school_id = p_school and user_id <> p_user and lower(national_number) = lower(n)) then raise exception 'national_taken' using errcode = '23505'; end if;
  update public.school_memberships set national_number = n where school_id = p_school and user_id = p_user and role = 'student' and national_number is distinct from n;
  if found then insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values ((select auth.uid()), p_school, 'pupil.national', p_user::text); end if;
end $$;
select pg_temp.patch('public.colombe_school_people(uuid)', $a$'sex', case when plein$a$, $a$'national', case when plein then m.national_number end, 'sex', case when plein$a$);
select pg_temp.patch('public.colombe_export_my_data()', $a$'matricule', m.number$a$, $a$'matricule', m.number, 'numero_national', m.national_number$a$);

-- 3. Les messages programmés ------------------------------------------------------------------------
create table private.scheduled_messages (
  id uuid primary key,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 5000),
  send_at timestamptz not null,
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  stopped_at timestamptz
);
create index scheduled_messages_due on private.scheduled_messages (send_at) where sent_at is null and stopped_at is null;
create index on private.scheduled_messages (sender_id);
create index on private.scheduled_messages (conversation_id);
alter table private.scheduled_messages enable row level security;
revoke all on private.scheduled_messages from public, anon, authenticated;
create function public.colombe_schedule(p_id uuid, p_conversation uuid, p_body text, p_at timestamptz) returns void language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if not private.is_conversation_member(p_conversation) or not private.account_active(v) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if p_id is null or char_length(btrim(coalesce(p_body, ''))) not between 1 and 5000 or p_at is null or p_at not between now() and now() + interval '60 days' then raise exception 'schedule_invalid' using errcode = '22023'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v::text, 21));
  if (select count(*) from private.scheduled_messages where sender_id = v and sent_at is null and stopped_at is null) >= 30 then raise exception 'schedule_full' using errcode = '22023'; end if;
  insert into private.scheduled_messages (id, conversation_id, sender_id, body, send_at) values (p_id, p_conversation, v, btrim(p_body), p_at) on conflict (id) do nothing;
end $$;
create function public.colombe_scheduled(p_conversation uuid) returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'body', body, 'send_at', send_at) order by send_at), '[]'::jsonb) from private.scheduled_messages
  where conversation_id = p_conversation and sender_id = private.require_user() and sent_at is null and stopped_at is null
$$;
create function public.colombe_unschedule(p_id uuid) returns void language sql security definer set search_path = '' as $$
  update private.scheduled_messages set stopped_at = now() where id = p_id and sender_id = private.require_user() and sent_at is null
$$;
-- Chaque message part au nom de son auteur, avec les mêmes règles que s'il l'envoyait maintenant.
create function private.send_scheduled() returns integer language plpgsql security definer set search_path = '' as $$
declare x private.scheduled_messages; n integer := 0;
begin
  for x in select * from private.scheduled_messages where sent_at is null and stopped_at is null and send_at <= now() order by send_at limit 200 for update skip locked loop
    begin
      perform set_config('request.jwt.claims', jsonb_build_object('sub', x.sender_id, 'role', 'authenticated')::text, true);
      perform set_config('request.jwt.claim.sub', x.sender_id::text, true);
      perform public.colombe_send_message(x.conversation_id, x.id, x.body, null);
      update private.scheduled_messages set sent_at = now() where id = x.id;
      n := n + 1;
    exception when others then
      update private.scheduled_messages set stopped_at = now() where id = x.id;
      perform private.notify(x.sender_id, 'groups', 'Message programmé non envoyé', left(x.body, 120), '{}');
    end;
  end loop;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  return n;
end $$;

-- 4. L'atelier IA : quiz, fiches, cartes et traductions -----------------------------------------------
create table private.ai_translations (user_id uuid not null references auth.users(id) on delete cascade, day date not null default current_date, used integer not null default 1, primary key (user_id, day));
alter table private.ai_translations enable row level security;
revoke all on private.ai_translations from public, anon, authenticated;
-- Soixante traductions par jour et par personne ; trois mille pour tout le monde.
create function public.colombe_translate_take(p_user uuid) returns boolean language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  if (select coalesce(sum(used), 0) from private.ai_translations where day = current_date) >= 3000 then return false; end if;
  insert into private.ai_translations as t (user_id) values (p_user) on conflict (user_id, day) do update set used = t.used + 1 returning used into n;
  return n <= 60;
end $$;
create function public.colombe_is_teacher(p_user uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_memberships where user_id = p_user and role in ('teacher','admin','prefect') and left_at is null)
$$;

revoke all on function private.short_name(text), private.send_scheduled() from public, anon, authenticated;
do $$ declare f text; begin
  foreach f in array array['colombe_check_seal(text)','colombe_translate_take(uuid)','colombe_is_teacher(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  foreach f in array array['colombe_seals(text,uuid[])','colombe_set_national(uuid,uuid,text)','colombe_schedule(uuid,uuid,text,timestamptz)','colombe_scheduled(uuid)','colombe_unschedule(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
do $$ begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then return; end if;
  perform cron.schedule('colombe-programmes', '* * * * *', $c$select private.send_scheduled()$c$);
end $$;
commit;
