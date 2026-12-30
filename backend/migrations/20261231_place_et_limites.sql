-- La place prise dans l'offre de Supabase, et une alerte aux responsables avant d'atteindre une limite.
-- En changeant d'offre : update private.capacity set allowed = ... where key = ...
begin;
create table private.capacity (
  key text primary key check (key in ('online', 'people', 'base', 'files')),
  allowed bigint not null check (allowed > 0),
  peak bigint not null default 0,
  level smallint not null default 0 check (level between 0 and 2)
);
alter table private.capacity enable row level security;
revoke all on private.capacity from public, anon, authenticated;
-- L'offre gratuite, relue le 30/12/2026 sur supabase.com/pricing.
insert into private.capacity (key, allowed) values ('online', 200), ('people', 50000), ('base', 500000000), ('files', 1000000000);

-- En ligne : des personnes, pas des appareils. Deux appareils ouverts comptent pour deux chez Supabase.
create function private.capacity_used(p_key text) returns bigint language sql stable security definer set search_path = '' as $$
  select case p_key
    when 'online' then (select count(*) from private.account_state where last_seen_at > now() - interval '2 minutes')
    when 'people' then (select count(*) from private.account_state where last_seen_at > now() - interval '30 days')
    when 'base' then pg_catalog.pg_database_size(pg_catalog.current_database())
    when 'files' then (select coalesce(sum((metadata ->> 'size')::bigint), 0) from storage.objects)
  end::bigint
$$;

create function private.watch_capacity() returns void language plpgsql security definer set search_path = '' as $$
declare c private.capacity; used bigint; now_level smallint;
begin
  for c in select * from private.capacity order by key for update loop
    used := private.capacity_used(c.key);
    now_level := case when used >= c.allowed * 0.9 then 2 when used >= c.allowed * 0.7 then 1 else 0 end;
    if now_level > c.level then
      perform private.notify(a.user_id, 'requests', case when now_level = 2 then 'COLOMBE est presque pleine' else 'COLOMBE se remplit' end,
        (case c.key when 'online' then 'Personnes en ligne en même temps' when 'people' then 'Personnes actives ce mois' when 'base' then 'Place des données' else 'Place des fichiers' end)
          || ' : ' || round(used * 100.0 / c.allowed) || ' % de l’offre. Ouvre Santé de COLOMBE.', '{"page":"console"}') from private.colombe_platform_admins a;
    end if;
    -- L'alerte se réarme seulement quand on est bien redescendu.
    update private.capacity set peak = greatest(peak, used), level = case when used < c.allowed * 0.6 then 0 else greatest(level, now_level) end
      where key = c.key and (peak < used or level <> case when used < c.allowed * 0.6 then 0 else greatest(level, now_level) end);
  end loop;
end $$;
revoke all on function private.capacity_used(text), private.watch_capacity() from public, anon, authenticated;

create or replace function public.colombe_health() returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode = '42501'; end if;
  return jsonb_build_object(
    'backup', (select to_jsonb(b) from private.backups b where finished_at is not null order by finished_at desc limit 1),
    'backups', (select count(*) from private.backups where finished_at > now() - interval '14 days'),
    'away', (select max(away_at) from private.backups), 'key_seen', (select max(seen_at) from private.rescue_key_views),
    'capacity', (select jsonb_agg(jsonb_build_object('key', x.key, 'used', x.used, 'allowed', x.allowed, 'peak', greatest(x.peak, x.used)) order by array_position(array['online', 'people', 'base', 'files'], x.key))
      from (select c.*, private.capacity_used(c.key) as used from private.capacity c) x),
    'crashes', (select coalesce(jsonb_agg(x), '[]'::jsonb) from (select c.*, (select count(*) from private.crash_people p where p.crash_id = c.id) as people from private.app_crashes c order by c.solved_at is not null, c.last_at desc limit 50) x));
end $$;

do $$ begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then return; end if;
  perform cron.schedule('colombe-place', '*/5 * * * *', $c$select private.watch_capacity()$c$);
end $$;
commit;
