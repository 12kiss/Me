-- COLOMBE : chercher une personne par son nom, quelle que soit sa façon de se connecter.
-- Réservé, dans les deux sens, à ceux qui ont dit avoir 18 ans et accepté d'être trouvés. Jamais un élève hors de son école.
alter table private.people_listing add column if not exists by_name boolean not null default false;
update private.people_listing set by_name = true where visible and not by_name;
alter table private.people_listing drop constraint if exists people_listing_by_name_adult;
alter table private.people_listing add constraint people_listing_by_name_adult check (not by_name or adult_at is not null);

create or replace function private.is_findable(p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.people_listing l where l.user_id = p_user and l.by_name)
    and private.account_active(p_user) and not private.is_pupil(p_user)
$$;
revoke all on function private.is_findable(uuid) from public, anon, authenticated;

create or replace function public.colombe_my_listing() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  return (select jsonb_build_object('decided', l.user_id is not null, 'visible', private.is_listed(v), 'by_name', private.is_findable(v),
      'city', l.city, 'country', l.country_code, 'pupil', private.is_pupil(v))
    from (select 1) x left join private.people_listing l on l.user_id = v);
end $$;

create or replace function public.colombe_set_listing(p_visible boolean, p_city text, p_country text, p_adult boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); c text := regexp_replace(btrim(coalesce(p_city, '')), '\s+', ' ', 'g');
begin
  if not private.account_active(v) then raise exception 'account_not_active' using errcode = '42501'; end if;
  if not coalesce(p_visible, false) then
    insert into private.people_listing (user_id) values (v)
      on conflict (user_id) do update set visible = false, by_name = false, city = null, city_key = null, country_code = null, adult_at = null;
    return;
  end if;
  if p_adult is not true or private.is_pupil(v) then raise exception 'adults_only' using errcode = '42501'; end if;
  if char_length(c) not between 2 and 60 or c ~ '[0-9@/:]' or char_length(private.city_key(c)) < 2
    or not exists (select 1 from public.countries where code = p_country) then
    raise exception 'city_invalid' using errcode = '22023';
  end if;
  insert into private.people_listing (user_id, visible, by_name, city, city_key, country_code, adult_at)
    values (v, true, true, c, private.city_key(c), p_country, now())
    on conflict (user_id) do update set visible = true, by_name = true, city = excluded.city, city_key = excluded.city_key,
      country_code = excluded.country_code, adult_at = coalesce(private.people_listing.adult_at, now()),
      listed_at = case when private.people_listing.visible then private.people_listing.listed_at else now() end;
end $$;

-- Être trouvé seulement par son nom, sans ville.
create or replace function public.colombe_set_findable(p_adult boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if not private.account_active(v) then raise exception 'account_not_active' using errcode = '42501'; end if;
  if p_adult is not true or private.is_pupil(v) then raise exception 'adults_only' using errcode = '42501'; end if;
  insert into private.people_listing (user_id, by_name, adult_at) values (v, true, now())
    on conflict (user_id) do update set visible = false, by_name = true, city = null, city_key = null, country_code = null,
      adult_at = coalesce(private.people_listing.adult_at, now());
end $$;
revoke all on function public.colombe_set_findable(boolean) from public, anon;
grant execute on function public.colombe_set_findable(boolean) to authenticated;

-- Le nom, le prénom ou les deux, sans tenir compte des accents ni des majuscules.
create or replace function private.name_matches(p_name text, p_query text) returns boolean
language sql immutable set search_path = '' as $$
  select case when private.city_key(p_query) = '' then strpos(lower(p_name), lower(btrim(p_query))) > 0
    else private.city_key(p_name) like private.city_key(p_query) || '%'
      or exists (select 1 from regexp_split_to_table(p_name, '[\s\-]+') w where private.city_key(w) like private.city_key(p_query) || '%')
      or (p_query ~ '\S\s+\S' and not exists (select 1 from regexp_split_to_table(btrim(p_query), '\s+') m
        where not exists (select 1 from regexp_split_to_table(p_name, '[\s\-]+') w where private.city_key(w) like private.city_key(m) || '%'))) end
$$;
revoke all on function private.name_matches(text, text) from public, anon, authenticated;

create or replace function public.colombe_find_people(p_query text default '') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); q text := lower(btrim(coalesce(p_query, ''))); u text := ltrim(q, '@');
  wide boolean := char_length(u) between 3 and 60 and private.is_findable(v);
begin
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.relation = 'stranger', lower(x.display_name)) from (
    (select p.id, p.display_name, p.username, p.avatar_url, p.avatar_design,
      case when private.has_direct(v, p.id) then 'contact' when private.same_school(v, p.id) then 'school' else 'stranger' end as relation
    from public.profiles p
    where p.id <> v and private.account_active(p.id) and not private.blocked_between(v, p.id)
      and ((private.are_contacts(v, p.id) and (q = '' or strpos(lower(p.display_name), q) > 0 or strpos(coalesce(p.username, ''), u) > 0))
        or (char_length(u) >= 5 and p.username = u
          and coalesce((select accept_requests from private.account_state where user_id = p.id), true)))
    order by lower(p.display_name) limit 300)
    union
    (select p.id, p.display_name, p.username, p.avatar_url, p.avatar_design,
      case when private.has_direct(v, p.id) then 'contact' when private.same_school(v, p.id) then 'school' else 'stranger' end
    from private.people_listing l join public.profiles p on p.id = l.user_id
    where wide and l.by_name and p.id <> v
      and (private.name_matches(p.display_name, u) or (u ~ '^[a-z0-9.]{3,30}$' and starts_with(p.username, u)))
      and private.is_findable(p.id) and not private.blocked_between(v, p.id)
      and coalesce((select accept_requests from private.account_state where user_id = p.id), true)
    order by lower(p.display_name) limit 30)) x), '[]'::jsonb);
end $$;
