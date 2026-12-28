-- 1. Comptes : deux millions, réglable sans toucher au code :
--    update private.app_settings set max_accounts = … where id;
create table private.app_settings (
  id boolean primary key default true check (id),
  max_accounts bigint not null default 2000000 check (max_accounts > 0)
);
insert into private.app_settings default values;
alter table private.app_settings enable row level security;
revoke all on private.app_settings from public, anon, authenticated;

create or replace function private.enforce_colombe_user_limit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_max bigint := (select max_accounts from private.app_settings where id); v_about real;
begin
  -- Compter deux millions de lignes à chaque inscription serait lent : l'estimation de
  -- PostgreSQL suffit tant qu'on est loin de la limite.
  select reltuples into v_about from pg_catalog.pg_class where oid = 'auth.users'::regclass;
  if coalesce(v_about, -1) < v_max * 0.95 and v_max > 10000 then return new; end if;
  if (select count(*) from auth.users) >= v_max then raise exception 'colombe_full' using errcode = 'P0001'; end if;
  return new;
end $$;

-- 2. Le tableau en direct, pour le site et l'application. Seulement des totaux : aucun nom,
--    aucune école, aucune ville. Recalculé au plus toutes les huit secondes, quel que soit le nombre de visiteurs.
create table private.live_stats (
  id boolean primary key default true check (id),
  data jsonb not null default '{}',
  at timestamptz not null default '-infinity'
);
insert into private.live_stats default values;
alter table private.live_stats enable row level security;
revoke all on private.live_stats from public, anon, authenticated;

alter table public.countries add column if not exists dial_code text;
create function private.compute_live_stats() returns jsonb
language sql stable security definer set search_path = '' as $$
  with people as materialized (
    select p.id, p.created_at, s.last_seen_at,
      -- Le pays choisi, sinon celui du numéro de téléphone, sinon celui de l'école.
      coalesce(s.country_code, (select c.code from private.phones f join public.countries c on f.phone like '+' || ltrim(c.dial_code, '+') || '%'
          where f.user_id = p.id and c.dial_code is not null and ltrim(c.dial_code, '+') not in ('1', '7', '44', '39', '61', '212', '262', '358', '590', '599') order by length(c.dial_code) desc limit 1),
        (select e.country_code from public.school_memberships m join public.schools e on e.id = m.school_id where m.user_id = p.id order by m.created_at limit 1)) as country
    from public.profiles p left join private.account_state s on s.user_id = p.id
    where coalesce(s.state, 'active') <> 'deleted'),
  -- Une personne compte une fois par rôle. Étudiant : son école n'a que l'université.
  roles as materialized (
    select m.user_id, bool_or(m.role = 'student' and e.levels = array['university']) as etudiant, bool_or(m.role = 'student') as eleve, bool_or(m.role = 'teacher') as prof, bool_or(m.role = 'parent') as parent
    from public.school_memberships m join public.schools e on e.id = m.school_id join people p on p.id = m.user_id group by m.user_id),
  days as (select d::date as day from generate_series((now() at time zone 'Africa/Lubumbashi')::date - 29, (now() at time zone 'Africa/Lubumbashi')::date, interval '1 day') d)
  select jsonb_build_object(
    'accounts', (select count(*) from people),
    'online', (select count(*) from people where last_seen_at > now() - interval '5 minutes'),
    'today', (select count(*) from people where last_seen_at > now() - interval '24 hours'),
    'pupils', (select count(*) from roles where eleve and not etudiant),
    'students', (select count(*) from roles where etudiant),
    'teachers', (select count(*) from roles where prof),
    'parents', (select count(*) from roles where parent),
    'schools', (select count(*) from public.schools),
    'countries', (select count(distinct country) from people),
    'by_country', coalesce((select jsonb_agg(jsonb_build_object('code', x.country, 'name', x.name, 'n', x.n) order by x.n desc, x.name)
      from (select p.country, c.name, count(*) n from people p join public.countries c on c.code = p.country group by 1, 2 order by 3 desc, 2 limit 60) x), '[]'),
    'growth', (select jsonb_agg(jsonb_build_object('d', d.day, 'n', (select count(*) from people p where (p.created_at at time zone 'Africa/Lubumbashi')::date <= d.day)) order by d.day) from days d))
$$;

create function public.colombe_public_stats() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r private.live_stats;
begin
  select * into r from private.live_stats where id;
  if r.at < clock_timestamp() - interval '8 seconds' and pg_try_advisory_xact_lock(812734, 77) then
    update private.live_stats set data = private.compute_live_stats(), at = clock_timestamp() where id returning * into r;
  end if;
  return r.data || jsonb_build_object('at', r.at);
end $$;

-- 3. En direct aussi : l'école, le calendrier, les statuts, les groupes. Chaque ligne n'arrive
--    qu'aux personnes qui ont déjà le droit de la lire.
do $do$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['school_items','school_attendance','school_submissions','school_report_cards','school_memberships','school_membership_requests','school_enrollments',
        'school_parent_links','school_fees','school_fee_payments','school_events','school_payments','school_subscriptions','school_photos','statuses','conversation_members'] loop
      if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $do$;

-- 4. Payer le tarif de l'école. Seul le serveur, après avoir demandé au prestataire, confirme.
alter table public.school_payments drop constraint school_payments_mode_check;
alter table public.school_payments add constraint school_payments_mode_check check (mode in ('sandbox', 'live'));
alter table public.school_payments add column order_number text unique, add column created_by uuid references auth.users(id) on delete set null default auth.uid();
create index school_payments_attente on public.school_payments (created_at) where status = 'pending' and order_number is not null;

create function public.colombe_payment_open(p_id uuid, p_order text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(p_order, '') !~ '^[A-Za-z0-9_.-]{4,100}$' then raise exception 'order_invalid' using errcode = '22023'; end if;
  update public.school_payments set mode = 'live', order_number = p_order where id = p_id and status = 'pending' and order_number is null;
  if not found then raise exception 'payment_not_pending' using errcode = '22023'; end if;
end $$;

-- p_result : « paid » ou « failed », tel que le prestataire l'a répondu au serveur.
create function public.colombe_payment_settle(p_order text, p_result text, p_amount bigint, p_currency text) returns text
language plpgsql security definer set search_path = '' as $$
declare pay public.school_payments; v_days integer;
begin
  select * into pay from public.school_payments where order_number = p_order for update;
  if not found then raise exception 'payment_unknown' using errcode = '22023'; end if;
  if pay.status <> 'pending' then return pay.status; end if;
  if p_result = 'failed' then
    update public.school_payments set status = 'failed' where id = pay.id;
    return 'failed';
  end if;
  -- Le montant et la monnaie doivent être exactement ceux du tarif.
  if p_result is distinct from 'paid' or p_amount is distinct from pay.amount_minor or upper(p_currency) is distinct from pay.currency then
    raise exception 'payment_mismatch' using errcode = '22023';
  end if;
  select period_days into v_days from public.school_plans where id = pay.plan_id;
  update public.school_payments set status = 'confirmed', reference = p_order, confirmed_at = now() where id = pay.id;
  insert into public.school_subscriptions as s (school_id, plan_id, status, valid_until, updated_at)
    values (pay.school_id, pay.plan_id, 'active', now() + make_interval(days => v_days), now())
    on conflict (school_id) do update set plan_id = excluded.plan_id, status = 'active', updated_at = now(),
      -- Payer en avance n'enlève aucun jour.
      valid_until = greatest(coalesce(s.valid_until, now()), now()) + make_interval(days => v_days);
  insert into private.colombe_school_audit(actor_id, school_id, action, object_id) values (pay.created_by, pay.school_id, 'payment.confirmed', pay.id::text);
  return 'confirmed';
end $$;

-- 5. Les GIF : un nom dans une liste, jamais une adresse choisie par la personne.
create function public.colombe_send_gif(p_conversation_id uuid, p_client_message_id uuid, p_code text, p_label text default '', p_reply_to uuid default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); r uuid;
begin
  if not private.is_conversation_member(p_conversation_id) then raise exception 'Not authorized to send to this conversation.' using errcode = '42501'; end if;
  if p_client_message_id is null or coalesce(p_code, '') !~ '^(colombe:[a-z]{2,24}|monde:[0-9a-f]{2,6}(_[0-9a-f]{2,6}){0,7})$' or char_length(coalesce(p_label, '')) > 60 then
    raise exception 'gif_invalid' using errcode = '22023';
  end if;
  select id into r from public.messages where sender_id = v and client_message_id = p_client_message_id and conversation_id = p_conversation_id;
  if r is not null then return r; end if;
  perform set_config('colombe.media', p_client_message_id::text, true);
  insert into public.messages (conversation_id, sender_id, body, client_message_id, reply_to, media)
    values (p_conversation_id, v, btrim('GIF ' || coalesce(p_label, '')), p_client_message_id, p_reply_to, jsonb_build_object('kind', 'gif', 'code', p_code)) returning id into r;
  perform set_config('colombe.media', '', true);
  return r;
end $$;

revoke all on function private.compute_live_stats(), public.colombe_public_stats(), public.colombe_payment_open(uuid, text), public.colombe_payment_settle(text, text, bigint, text),
  public.colombe_send_gif(uuid, uuid, text, text, uuid) from public, anon, authenticated;
grant execute on function public.colombe_public_stats() to anon, authenticated;
grant execute on function public.colombe_send_gif(uuid, uuid, text, text, uuid) to authenticated;
grant execute on function public.colombe_payment_open(uuid, text), public.colombe_payment_settle(text, text, bigint, text) to service_role;
