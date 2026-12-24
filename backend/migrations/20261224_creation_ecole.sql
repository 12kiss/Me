-- COLOMBE : créer une école en trois étapes. Tout est créé en une fois, ou rien.

alter table public.schools add column levels text[] not null default '{}'
  check (levels <@ array['nursery','primary','secondary','university']);

-- La direction de COLOMBE cherche le futur directeur par son nom.
create function public.colombe_direction_find(p_query text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare q text := lower(ltrim(btrim(coalesce(p_query, '')), '@'));
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode = '42501'; end if;
  if char_length(q) < 2 then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(to_jsonb(x)) from (
    select p.id, p.display_name, p.username, p.avatar_url, p.avatar_design, p.created_at
    from public.profiles p
    where private.account_active(p.id) and (strpos(lower(p.display_name), q) > 0 or strpos(coalesce(p.username, ''), q) > 0)
    order by strpos(lower(p.display_name), q) <> 1, lower(p.display_name), p.created_at limit 20) x), '[]'::jsonb);
end $$;

create function private.clean_names(p_names text[]) returns text[]
language sql immutable set search_path = '' as $$
  select coalesce(array_agg(nom order by i), '{}') from (
    select distinct on (lower(nom)) nom, i from (
      select regexp_replace(btrim(n), '\s+', ' ', 'g') as nom, i from unnest(p_names) with ordinality as t(n, i)) a
    where nom <> '' order by lower(nom), i) b
$$;

-- p_id est choisi par l'appareil : renvoyer la même demande ne crée pas une deuxième école.
create function public.colombe_setup_school(p_id uuid, p_country text, p_name text, p_address text, p_timezone text,
  p_levels text[], p_admin uuid, p_year text, p_starts date, p_ends date, p_terms jsonb,
  p_classes text[], p_subjects text[], p_trial_days integer) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v uuid := private.require_user(); y uuid; t record; fin date;
  nom text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
  annee text := btrim(coalesce(p_year, ''));
  classes text[] := private.clean_names(p_classes); matieres text[] := private.clean_names(p_subjects);
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode = '42501'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('colombe_setup_school', 10));
  if exists (select 1 from public.schools where id = p_id) then
    if exists (select 1 from private.colombe_school_audit where school_id = p_id and action = 'school.created' and actor_id = v) then
      return p_id;
    end if;
    raise exception 'school_exists' using errcode = '23505';
  end if;
  if p_id is null or char_length(nom) not between 2 and 180 or char_length(coalesce(p_address, '')) > 300
    or not exists (select 1 from public.countries where code = p_country)
    or not exists (select 1 from pg_catalog.pg_timezone_names where name = p_timezone)
    or coalesce(cardinality(p_levels), 0) = 0 or not p_levels <@ array['nursery','primary','secondary','university'] then
    raise exception 'school_invalid' using errcode = '22023';
  end if;
  if exists (select 1 from public.schools where country_code = p_country and lower(name) = lower(nom)) then
    raise exception 'school_exists' using errcode = '23505';
  end if;
  if not exists (select 1 from public.profiles where id = p_admin) or not private.account_active(p_admin) then
    raise exception 'director_invalid' using errcode = '22023';
  end if;
  if char_length(annee) not between 2 and 60 or p_starts is null or p_ends is null or p_ends <= p_starts or p_ends > p_starts + 550 then
    raise exception 'year_invalid' using errcode = '22023';
  end if;
  if cardinality(classes) not between 1 and 100 or cardinality(matieres) not between 1 and 100
    or exists (select 1 from unnest(classes || matieres) n where char_length(n) > 80) then
    raise exception 'classes_invalid' using errcode = '22023';
  end if;
  if p_trial_days is null or p_trial_days not in (30, 90, 365) then raise exception 'trial_invalid' using errcode = '22023'; end if;
  if p_terms is null or jsonb_typeof(p_terms) <> 'array' or jsonb_array_length(p_terms) not between 1 and 6 then
    raise exception 'terms_invalid' using errcode = '22023';
  end if;

  insert into public.schools (id, country_code, name, address, timezone, levels)
    values (p_id, p_country, nom, btrim(coalesce(p_address, '')), p_timezone, array(select distinct unnest(p_levels)));
  insert into public.school_memberships (school_id, user_id, role) values (p_id, p_admin, 'admin');
  insert into public.school_subscriptions (school_id, status, valid_until) values (p_id, 'trial', now() + make_interval(days => p_trial_days));
  insert into public.school_years (school_id, name, starts_on, ends_on) values (p_id, annee, p_starts, p_ends) returning id into y;
  for t in select btrim(coalesce(x ->> 'name', '')) as name, (x ->> 'starts_on')::date as d, (x ->> 'ends_on')::date as f
      from jsonb_array_elements(p_terms) with ordinality as e(x, i) order by i loop
    if char_length(t.name) not between 1 and 60 or t.d is null or t.f is null or t.f < t.d or t.d < p_starts or t.f > p_ends or t.d <= fin then
      raise exception 'terms_invalid' using errcode = '22023';
    end if;
    fin := t.f;
    insert into public.school_terms (school_id, year_id, name, starts_on, ends_on) values (p_id, y, t.name, t.d, t.f);
  end loop;
  insert into public.school_classes (school_id, year_id, name) select p_id, y, n from unnest(classes) n;
  insert into public.school_subjects (school_id, name) select p_id, n from unnest(matieres) n;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values (v, p_id, 'school.created', p_id::text);
  return p_id;
end $$;

revoke all on function private.clean_names(text[]) from public, anon, authenticated;
revoke all on function public.colombe_direction_find(text),
  public.colombe_setup_school(uuid, text, text, text, text, text[], uuid, text, date, date, jsonb, text[], text[], integer) from public, anon;
grant execute on function public.colombe_direction_find(text),
  public.colombe_setup_school(uuid, text, text, text, text, text[], uuid, text, date, date, jsonb, text[], text[], integer) to authenticated;
