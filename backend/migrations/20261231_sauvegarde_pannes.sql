-- Les sauvegardes de chaque nuit, l'alerte quand l'application plante, et l'horloge qui les lance.
begin;
-- 1. Les sauvegardes ---------------------------------------------------------------------------
create table private.backups (
  id text primary key,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  tables integer not null default 0,
  rows bigint not null default 0,
  bytes bigint not null default 0,
  away_at timestamptz,
  warned_at timestamptz
);
create table private.rescue_key_views (seen_at timestamptz not null default now(), user_id uuid not null);
alter table private.backups enable row level security;
alter table private.rescue_key_views enable row level security;
revoke all on private.backups, private.rescue_key_views from public, anon, authenticated;
-- Le code du projet se range tout seul : il n'a pas besoin d'être copié.
create function private.backup_tables() returns table (place text, size bigint) language sql stable security definer set search_path = '' as $$
  select format('%I.%I', n.nspname, c.relname), pg_catalog.pg_total_relation_size(c.oid) from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid = c.relnamespace
  where c.relkind = 'r' and ((n.nspname in ('public','private') and c.relname not in ('rag_chunks','rag_files','backups','rescue_key_views')) or (n.nspname = 'auth' and c.relname in ('users','identities','mfa_factors')))
  order by 1
$$;
create function public.colombe_backup_tables() returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(place order by place), '[]'::jsonb) from private.backup_tables()
$$;
-- Une page de lignes, dans l'ordre du disque : aucune ligne n'est lue deux fois.
create function public.colombe_backup_page(p_table text, p_after text, p_limit integer default 1000) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare r jsonb;
begin
  if not exists (select 1 from private.backup_tables() where place = p_table) then raise exception 'table_unknown' using errcode = '22023'; end if;
  execute format('with x as (select t.ctid as c, to_jsonb(t) as j from %s t where t.ctid > $1 order by t.ctid limit $2) select jsonb_build_object(''rows'', coalesce(jsonb_agg(j order by c), ''[]''::jsonb), ''last'', max(c)::text, ''count'', count(*)) from x', p_table)
    into r using coalesce(p_after, '(0,0)')::tid, least(greatest(coalesce(p_limit, 1000), 1), 5000);
  return r;
end $$;
create function public.colombe_backup_log(p_id text, p_tables integer default null, p_rows bigint default null, p_bytes bigint default null, p_away boolean default false) returns void language sql security definer set search_path = '' as $$
  insert into private.backups as b (id, finished_at, tables, rows, bytes) values (p_id, case when p_tables is not null then now() end, coalesce(p_tables, 0), coalesce(p_rows, 0), coalesce(p_bytes, 0))
  on conflict (id) do update set finished_at = coalesce(excluded.finished_at, b.finished_at), tables = greatest(b.tables, excluded.tables), rows = greatest(b.rows, excluded.rows), bytes = greatest(b.bytes, excluded.bytes),
    away_at = case when p_away then now() else b.away_at end
$$;
-- Les fichiers des personnes, pour la copie hors de Supabase.
create function public.colombe_backup_files(p_since timestamptz, p_after text default '', p_limit integer default 1000) returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('bucket', bucket_id, 'name', name, 'key', bucket_id || '/' || name) order by bucket_id || '/' || name), '[]'::jsonb)
  from (select bucket_id, name from storage.objects where bucket_id <> 'sauvegardes' and bucket_id || '/' || name > coalesce(p_after, '') and coalesce((to_jsonb(objects) ->> 'updated_at')::timestamptz, now()) >= coalesce(p_since, '-infinity') order by bucket_id || '/' || name limit least(p_limit, 1000)) f
$$;

-- 2. Les pannes de l'application -----------------------------------------------------------------
create table private.app_crashes (
  id bigint generated always as identity primary key,
  print text not null unique,
  message text not null,
  stack text not null default '',
  builds text[] not null default '{}',
  devices text[] not null default '{}',
  times integer not null default 1,
  first_at timestamptz not null default now(),
  last_at timestamptz not null default now(),
  solved_at timestamptz
);
create table private.crash_people (crash_id bigint not null references private.app_crashes(id) on delete cascade, user_id uuid not null references auth.users(id) on delete cascade, primary key (crash_id, user_id));
create table private.crash_days (user_id uuid not null references auth.users(id) on delete cascade, day date not null default current_date, sent integer not null default 1, primary key (user_id, day));
create index on private.crash_people (user_id);
alter table private.app_crashes enable row level security;
alter table private.crash_people enable row level security;
alter table private.crash_days enable row level security;
revoke all on private.app_crashes, private.crash_people, private.crash_days from public, anon, authenticated;
-- Ni adresse, ni numéro, ni phrase entre guillemets : seulement ce qui aide à réparer.
create function private.no_names(p text) returns text language sql immutable set search_path = '' as $$
  select regexp_replace(regexp_replace(regexp_replace(regexp_replace(coalesce(p, ''), '[^\s@]+@[^\s@]+', '(adresse)', 'g'), '[0-9a-f]{8}-[0-9a-f-]{27}', '(id)', 'gi'), '["«“][^"»”]*["»”]', '(texte)', 'g'), '\+?[0-9][0-9 .]{6,}[0-9]', '(nombre)', 'g')
$$;
create function public.colombe_report_crash(p_message text, p_stack text, p_build text, p_device text) returns void language plpgsql security definer set search_path = '' as $$
declare v uuid := (select auth.uid()); m text := left(private.no_names(p_message), 600); s text := left(private.no_names(p_stack), 4000); c private.app_crashes; k text; n integer; people integer; neuf boolean;
begin
  if v is null then raise exception 'Forbidden' using errcode = '42501'; end if;
  if btrim(m) = '' then return; end if;
  insert into private.crash_days as d (user_id) values (v) on conflict (user_id, day) do update set sent = d.sent + 1 returning sent into n;
  if n > 20 then return; end if;
  -- La même panne garde la même empreinte, même si un nombre change.
  k := pg_catalog.md5(regexp_replace(split_part(m, E'\n', 1) || split_part(s, E'\n', 1) || split_part(s, E'\n', 2), '[0-9]+', '#', 'g'));
  select * into c from private.app_crashes where print = k for update;
  neuf := c.id is null or c.solved_at is not null;
  insert into private.app_crashes as a (print, message, stack, builds, devices) values (k, m, s, array[left(p_build, 20)], array[left(p_device, 40)])
    on conflict (print) do update set times = a.times + 1, last_at = now(), solved_at = null, message = excluded.message, stack = excluded.stack,
      builds = (select array_agg(distinct b) from (select unnest(a.builds || excluded.builds) b order by 1 desc limit 8) z), devices = (select array_agg(distinct b) from (select unnest(a.devices || excluded.devices) b limit 12) z) returning * into c;
  insert into private.crash_people values (c.id, v) on conflict do nothing;
  get diagnostics n = row_count;
  select count(*) into people from private.crash_people where crash_id = c.id;
  if neuf or (n > 0 and people in (5, 25, 100, 500)) then
    perform private.notify(a.user_id, 'requests', case when neuf then 'Panne dans l’application' else 'Panne : ' || people || ' personnes touchées' end, left(m, 160), '{"page":"console"}') from private.colombe_platform_admins a;
  end if;
end $$;
create function public.colombe_crash_solved(p_id bigint) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode = '42501'; end if;
  update private.app_crashes set solved_at = now() where id = p_id;
end $$;
create function public.colombe_health() returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode = '42501'; end if;
  return jsonb_build_object(
    'backup', (select to_jsonb(b) from private.backups b where finished_at is not null order by finished_at desc limit 1),
    'backups', (select count(*) from private.backups where finished_at > now() - interval '14 days'),
    'away', (select max(away_at) from private.backups), 'key_seen', (select max(seen_at) from private.rescue_key_views),
    'crashes', (select coalesce(jsonb_agg(x), '[]'::jsonb) from (select c.*, (select count(*) from private.crash_people p where p.crash_id = c.id) as people from private.app_crashes c order by c.solved_at is not null, c.last_at desc limit 50) x));
end $$;

-- 3. L'horloge et la clé de secours -----------------------------------------------------------------
create function private.watch_backups() returns void language plpgsql security definer set search_path = '' as $$
declare last timestamptz := (select max(finished_at) from private.backups);
begin
  if coalesce(last, '-infinity') < now() - interval '30 hours' and not exists (select 1 from private.backups where warned_at > now() - interval '23 hours') then
    insert into private.backups (id, warned_at) values ('alerte-' || to_char(now(), 'YYYY-MM-DD'), now()) on conflict (id) do update set warned_at = now();
    perform private.notify(a.user_id, 'requests', 'Sauvegarde en retard', 'La copie de cette nuit manque. Ouvre la console COLOMBE.', '{"page":"console"}') from private.colombe_platform_admins a;
  end if;
end $$;
revoke all on function private.backup_tables(), private.no_names(text), private.watch_backups() from public, anon, authenticated;
do $$ begin
  -- La base d'essai n'a ni coffre ni horloge.
  if to_regclass('vault.secrets') is null then return; end if;
  -- La clé et le mot de passe des tâches naissent ici, dans le coffre : personne ne les a vus.
  perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'colombe_sauvegarde', 'Ouvre les sauvegardes chiffrées');
  perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'colombe_tache', 'Prouve qu''une demande vient de l''horloge');
end $$;
create function public.colombe_backup_key() returns text language plpgsql stable security definer set search_path = '' as $$
begin return (select decrypted_secret from vault.decrypted_secrets where name = 'colombe_sauvegarde'); end $$;
create function public.colombe_task_ok(p_secret text) returns boolean language plpgsql stable security definer set search_path = '' as $$
begin return coalesce(length(p_secret) = 64 and p_secret = (select decrypted_secret from vault.decrypted_secrets where name = 'colombe_tache'), false); end $$;
create function public.colombe_rescue_key() returns text language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode = '42501'; end if;
  insert into private.rescue_key_views (user_id) values ((select auth.uid()));
  insert into private.colombe_school_audit (actor_id, action, object_id) values ((select auth.uid()), 'rescue_key.shown', '');
  return public.colombe_backup_key();
end $$;
create function private.call_task(p_name text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform net.http_post(url := 'https://tcwztbxkuuogwjhtykyl.supabase.co/functions/v1/' || p_name, body := '{}'::jsonb, timeout_milliseconds := 60000,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-colombe-cron', (select decrypted_secret from vault.decrypted_secrets where name = 'colombe_tache')));
end $$;
revoke all on function private.call_task(text) from public, anon, authenticated;
do $$ declare f text; begin
  foreach f in array array['colombe_backup_tables()','colombe_backup_page(text,text,integer)','colombe_backup_log(text,integer,bigint,bigint,boolean)','colombe_backup_files(timestamptz,text,integer)','colombe_backup_key()','colombe_task_ok(text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  foreach f in array array['colombe_report_crash(text,text,text,text)','colombe_crash_solved(bigint)','colombe_health()','colombe_rescue_key()'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
insert into storage.buckets (id, name, public) values ('sauvegardes', 'sauvegardes', false) on conflict (id) do nothing;
do $$ begin
  if not exists (select 1 from pg_available_extensions where name = 'pg_cron') then return; end if;
  create extension if not exists pg_cron;
  -- Heures de Greenwich : 3 h 17 et 6 h 07 à Bunia.
  perform cron.schedule('colombe-sauvegarde', '17 1 * * *', $c$select private.call_task('colombe-sauvegarde')$c$);
  perform cron.schedule('colombe-veille', '7 4 * * *', $c$select private.watch_backups()$c$);
end $$;
commit;
