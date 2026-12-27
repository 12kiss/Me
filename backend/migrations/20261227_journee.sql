-- COLOMBE : la journée de l'élève. Début, récréations, fin des cours, jours sans cours, et temps qu'il fait.

-- 1. Les heures de l'école, réglées par la direction. Une classe peut avoir les siennes ----------
create table public.school_hours (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id) on delete cascade,
  class_id uuid,
  -- 1 = lundi … 7 = dimanche
  weekdays smallint[] not null check (cardinality(weekdays) between 1 and 7 and weekdays <@ array[1,2,3,4,5,6,7]::smallint[]),
  starts time not null,
  break_starts time,
  break_ends time,
  break2_starts time,
  break2_ends time,
  ends time not null check (ends > starts),
  updated_at timestamptz not null default now(),
  foreign key (school_id, class_id) references public.school_classes(school_id, id) on delete cascade,
  check ((break_starts is null) = (break_ends is null) and (break2_starts is null) = (break2_ends is null)),
  check (break_starts is null or (break_starts > starts and break_ends > break_starts and break_ends < ends)),
  check (break2_starts is null or (break_starts is not null and break2_starts > break_ends and break2_ends > break2_starts and break2_ends < ends))
);
create index school_hours_school_idx on public.school_hours (school_id, class_id);
create table public.school_days_off (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 2 and 80),
  starts_on date not null,
  ends_on date not null check (ends_on >= starts_on and ends_on < starts_on + 120)
);
create index school_days_off_school_idx on public.school_days_off (school_id, starts_on);

alter table public.school_hours enable row level security;
alter table public.school_days_off enable row level security;
revoke all on public.school_hours, public.school_days_off from public, anon, authenticated;
grant select, insert, update, delete on public.school_hours, public.school_days_off to authenticated;
create policy "la direction règle les heures" on public.school_hours for all to authenticated
  using (private.school_role(school_id, array['admin'])) with check (private.school_role(school_id, array['admin']));
create policy "l'école voit ses heures" on public.school_hours for select to authenticated using (private.school_member(school_id));
create policy "la direction règle les congés" on public.school_days_off for all to authenticated
  using (private.school_role(school_id, array['admin'])) with check (private.school_role(school_id, array['admin']));
create policy "l'école voit ses congés" on public.school_days_off for select to authenticated using (private.school_member(school_id));

-- Un même jour n'a qu'une seule règle pour la même classe.
create function private.check_hours() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtextextended('heures:' || new.school_id, 0));
  if exists (select 1 from public.school_hours h where h.school_id = new.school_id and h.class_id is not distinct from new.class_id
      and h.id <> new.id and h.weekdays && new.weekdays) then
    raise exception 'hours_overlap' using errcode = '23505';
  end if;
  new.updated_at := now();
  return new;
end $$;
create trigger check_hours before insert or update on public.school_hours for each row execute function private.check_hours();

-- 2. Les journées d'une personne : élève, parent, enseignant ou direction ---------------------------
create function private.school_days(v uuid, p_from date, p_days integer)
returns table (school_id uuid, school text, klass text, child text, role text, day date, off text,
  starts timestamptz, break_starts timestamptz, break_ends timestamptz, break2_starts timestamptz, break2_ends timestamptz, ends timestamptz)
language sql stable security definer set search_path = '' as $$
  with gens as (
    select m.school_id, e.class_id, null::text as child, m.role from public.school_memberships m
      left join public.school_enrollments e on m.role = 'student' and e.school_id = m.school_id and e.user_id = m.user_id
      where m.user_id = v
    union
    select l.school_id, e.class_id, l.child_name, 'parent' from public.school_parent_links l
      left join public.school_enrollments e on e.school_id = l.school_id and e.user_id = l.student_id
      where l.parent_id = v and l.status = 'accepted'
  )
  select distinct g.school_id, s.name, k.name, g.child, g.role, j.day, o.name,
    (j.day + h.starts) at time zone s.timezone, (j.day + h.break_starts) at time zone s.timezone, (j.day + h.break_ends) at time zone s.timezone,
    (j.day + h.break2_starts) at time zone s.timezone, (j.day + h.break2_ends) at time zone s.timezone, (j.day + h.ends) at time zone s.timezone
  from gens g join public.schools s on s.id = g.school_id
    cross join lateral (select p_from + n as day from generate_series(0, p_days - 1) n) j
    cross join lateral (select * from public.school_hours x where x.school_id = g.school_id and extract(isodow from j.day)::smallint = any (x.weekdays)
      and (x.class_id is null or x.class_id = g.class_id) order by x.class_id nulls last limit 1) h
    left join public.school_classes k on k.id = g.class_id
    left join lateral (
      select d.name from public.school_days_off d where d.school_id = g.school_id and j.day between d.starts_on and d.ends_on
      union all
      -- Entre deux périodes de l'année, ce sont les vacances.
      select 'Vacances' where not exists (select 1 from public.school_terms t where t.school_id = g.school_id and j.day between t.starts_on and t.ends_on)
        and exists (select 1 from public.school_terms t where t.school_id = g.school_id and t.ends_on < j.day)
        and exists (select 1 from public.school_terms t where t.school_id = g.school_id and t.starts_on > j.day)
      limit 1) o on true
  where exists (select 1 from public.school_subscriptions b where b.school_id = g.school_id and b.status in ('active','trial') and b.valid_until > now())
    and (not exists (select 1 from public.school_years y where y.school_id = g.school_id)
      or exists (select 1 from public.school_years y where y.school_id = g.school_id and j.day between y.starts_on and y.ends_on))
$$;

create function public.colombe_school_days(p_from date, p_days integer default 1) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(to_jsonb(d) order by d.day, d.starts, d.school, d.child), '[]'::jsonb)
  from private.school_days(private.require_user(), p_from, least(greatest(coalesce(p_days, 1), 1), 62)) d
$$;

-- 3. Les cloches partent avec les autres rappels. On peut les couper à part --------------------------
do $do$
declare c text;
begin
  select conname into strict c from pg_constraint where conrelid = 'private.notice_prefs'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%preview%';
  execute format('alter table private.notice_prefs drop constraint %I', c);
  alter table private.notice_prefs add constraint notice_prefs_off_check
    check (off <@ array['messages','groups','courses','homework','school','agenda','fees','preview','bells','requests','calls']);
end $do$;

do $do$
declare avant text := pg_get_functiondef('private.reminders(uuid)'::regprocedure);
  repere text := $r$    union all
    select 'exercice:'$r$; apres text;
begin
  apres := replace(avant, repere, $n$    union all
    select 'cloche:' || d.school_id || ':' || coalesce(d.child, '') || ':' || c.mot || ':' || extract(epoch from c.quand)::bigint, 'bells', c.titre,
      concat_ws(' · ', d.child, d.klass, d.school), c.quand, '{"page":"agenda"}'
    from private.school_days(v, current_date - 1, 4) d cross join lateral (values
      ('debut', 'Les cours commencent dans 15 minutes', d.starts - interval '15 minutes'),
      ('pause', 'C’est la récréation', d.break_starts), ('reprise', 'La récréation se termine dans 5 minutes', d.break_ends - interval '5 minutes'),
      ('pause2', 'C’est la deuxième pause', d.break2_starts), ('reprise2', 'La pause se termine dans 5 minutes', d.break2_ends - interval '5 minutes'),
      ('fin', 'Fin des cours', d.ends)) c(mot, titre, quand)
    where d.off is null and d.role <> 'admin' and c.quand between now() and now() + interval '36 hours'
      -- Un parent est prévenu du début et de la fin, pas des récréations.
      and (d.role <> 'parent' or c.mot in ('debut', 'fin'))
$n$ || repere);
  if apres = avant then raise exception 'repère introuvable dans private.reminders'; end if;
  execute apres;
end $do$;

-- 4. Le temps qu'il fait. Le serveur garde une copie par ville : l'appareil n'appelle jamais dehors ----
create table public.weather_places (
  id text primary key check (id ~ '^[a-z]{2,40}$'),
  name text not null,
  country text not null check (country ~ '^[A-Z]{2}$'),
  lat numeric(7,4) not null check (lat between -90 and 90),
  lon numeric(7,4) not null check (lon between -180 and 180)
);
alter table public.weather_places enable row level security;
revoke all on public.weather_places from public, anon, authenticated;
grant select on public.weather_places to authenticated;
create policy "les villes sont publiques" on public.weather_places for select to authenticated using (true);
insert into public.weather_places values
  ('bunia','Bunia','CD',1.5667,30.25),
  ('kinshasa','Kinshasa','CD',-4.325,15.3222),
  ('lubumbashi','Lubumbashi','CD',-11.6609,27.4794),
  ('goma','Goma','CD',-1.6792,29.2228),
  ('bukavu','Bukavu','CD',-2.5083,28.8608),
  ('kisangani','Kisangani','CD',0.5153,25.191),
  ('beni','Beni','CD',0.4911,29.4731),
  ('butembo','Butembo','CD',0.1416,29.2912),
  ('mbujimayi','Mbuji-Mayi','CD',-6.136,23.5898),
  ('kananga','Kananga','CD',-5.8962,22.4166),
  ('likasi','Likasi','CD',-10.9814,26.7333),
  ('kolwezi','Kolwezi','CD',-10.7167,25.4667),
  ('tshikapa','Tshikapa','CD',-6.4167,20.8),
  ('kikwit','Kikwit','CD',-5.0386,18.8181),
  ('mbandaka','Mbandaka','CD',0.0487,18.2603),
  ('matadi','Matadi','CD',-5.8167,13.45),
  ('boma','Boma','CD',-5.85,13.05),
  ('moanda','Moanda','CD',-5.9333,12.35),
  ('uvira','Uvira','CD',-3.395,29.1378),
  ('baraka','Baraka','CD',-4.104,29.094),
  ('kalemie','Kalemie','CD',-5.9475,29.1947),
  ('kindu','Kindu','CD',-2.9437,25.9224),
  ('isiro','Isiro','CD',2.7739,27.616),
  ('bandundu','Bandundu','CD',-3.3167,17.3667),
  ('kenge','Kenge','CD',-4.8056,17.0417),
  ('inongo','Inongo','CD',-1.95,18.2667),
  ('gemena','Gemena','CD',3.25,19.7667),
  ('gbadolite','Gbadolite','CD',4.279,21.0028),
  ('lisala','Lisala','CD',2.15,21.5167),
  ('buta','Buta','CD',2.7858,24.73),
  ('boende','Boende','CD',-0.2833,20.8833),
  ('lodja','Lodja','CD',-3.4833,23.4333),
  ('kabinda','Kabinda','CD',-6.1333,24.4833),
  ('mweneditu','Mwene-Ditu','CD',-7.0,23.45),
  ('kamina','Kamina','CD',-8.7386,24.9906),
  ('kasumbalesa','Kasumbalesa','CD',-12.25,27.8),
  ('aru','Aru','CD',2.8617,30.8333),
  ('mahagi','Mahagi','CD',2.3,30.9833),
  ('mambasa','Mambasa','CD',1.3592,29.0447),
  ('mongbwalu','Mongbwalu','CD',1.95,30.0333),
  ('watsa','Watsa','CD',3.0333,29.5333),
  ('kasindi','Kasindi','CD',0.04,29.71),
  ('rutshuru','Rutshuru','CD',-1.1856,29.4464),
  ('kampala','Kampala','UG',0.3476,32.5825),
  ('arua','Arua','UG',3.0201,30.9111),
  ('fortportal','Fort Portal','UG',0.671,30.275),
  ('kigali','Kigali','RW',-1.9441,30.0619),
  ('gisenyi','Gisenyi','RW',-1.7028,29.2564),
  ('bujumbura','Bujumbura','BI',-3.3822,29.3644),
  ('brazzaville','Brazzaville','CG',-4.2634,15.2429),
  ('pointenoire','Pointe-Noire','CG',-4.7692,11.8664),
  ('luanda','Luanda','AO',-8.839,13.2894),
  ('lusaka','Lusaka','ZM',-15.3875,28.3228),
  ('ndola','Ndola','ZM',-12.9587,28.6366),
  ('daressalaam','Dar es Salaam','TZ',-6.7924,39.2083),
  ('kigoma','Kigoma','TZ',-4.8769,29.6267),
  ('nairobi','Nairobi','KE',-1.2921,36.8219),
  ('juba','Juba','SS',4.8594,31.5713),
  ('bangui','Bangui','CF',4.3947,18.5582),
  ('yaounde','Yaoundé','CM',3.848,11.5021),
  ('douala','Douala','CM',4.0511,9.7679),
  ('abidjan','Abidjan','CI',5.36,-4.0083),
  ('dakar','Dakar','SN',14.7167,-17.4677),
  ('johannesburg','Johannesburg','ZA',-26.2041,28.0473),
  ('paris','Paris','FR',48.8566,2.3522),
  ('bruxelles','Bruxelles','BE',50.8503,4.3517),
  ('montreal','Montréal','CA',45.5019,-73.5674);

create table private.weather_cache (
  place text primary key references public.weather_places(id) on delete cascade,
  hours jsonb not null default '[]',
  expires_at timestamptz not null default '-infinity',
  asked_at timestamptz not null default '-infinity',
  last_modified text
);
-- Éteint tant que la direction de COLOMBE n'a pas accepté les conditions du service météo.
create table private.weather_switch (one boolean primary key default true check (one), enabled boolean not null default false);
insert into private.weather_switch default values;
alter table private.weather_cache enable row level security;
alter table private.weather_switch enable row level security;
revoke all on private.weather_cache, private.weather_switch from public, anon, authenticated;

-- Réservé au serveur : ce qu'on sait, et s'il faut redemander. Un seul appel à la fois par ville.
create function public.colombe_weather_take(p_place text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare p public.weather_places; c private.weather_cache; neuf boolean := false;
begin
  if not (select enabled from private.weather_switch) then return '{"off": true}'; end if;
  select * into p from public.weather_places where id = p_place;
  if not found then return '{"unknown": true}'; end if;
  insert into private.weather_cache (place) values (p.id) on conflict do nothing;
  update private.weather_cache set asked_at = now() where place = p.id and expires_at < now() and asked_at < now() - interval '10 minutes' returning true into neuf;
  select * into c from private.weather_cache where place = p.id;
  return jsonb_build_object('name', p.name, 'lat', p.lat, 'lon', p.lon, 'hours', c.hours, 'refresh', coalesce(neuf, false), 'last_modified', c.last_modified);
end $$;
create function public.colombe_weather_keep(p_place text, p_hours jsonb, p_expires timestamptz, p_last_modified text) returns void
language sql security definer set search_path = '' as $$
  -- Hors des pays nordiques, le service demande d'attendre au moins trois heures.
  update private.weather_cache set hours = coalesce(p_hours, hours), last_modified = p_last_modified,
    expires_at = greatest(p_expires, now() + interval '3 hours') where place = p_place
$$;

revoke all on function private.check_hours(), private.school_days(uuid, date, integer) from public, anon, authenticated;
revoke all on function public.colombe_school_days(date, integer), public.colombe_weather_take(text), public.colombe_weather_keep(text, jsonb, timestamptz, text) from public, anon, authenticated;
grant execute on function public.colombe_school_days(date, integer) to authenticated;
grant execute on function public.colombe_weather_take(text), public.colombe_weather_keep(text, jsonb, timestamptz, text) to service_role;
