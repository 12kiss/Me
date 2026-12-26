-- COLOMBE : la liste « Personnes ». Chacun choisit sa ville et accepte d'y apparaître.
-- Réservée aux adultes, dans les deux sens : qui n'y est pas ne la voit pas.
create table if not exists private.people_listing (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  visible boolean not null default false,
  city text check (char_length(city) between 2 and 60),
  city_key text,
  country_code text references public.countries(code),
  adult_at timestamptz,
  listed_at timestamptz not null default now(),
  check (not visible or (city is not null and country_code is not null and adult_at is not null))
);
alter table private.people_listing enable row level security;
revoke all on private.people_listing from public, anon, authenticated;
create index if not exists people_listing_place on private.people_listing (country_code, city_key) where visible;

create or replace function private.city_key(p_city text) returns text
language sql immutable set search_path = '' as $$
  select regexp_replace(translate(lower(coalesce(p_city, '')), 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ', 'aaaaaaceeeeiiiinooooouuuuyy'), '[^a-z0-9]', '', 'g')
$$;

-- Un élève de maternelle, primaire ou secondaire n'apparaît jamais, même s'il coche « 18 ans ».
create or replace function private.is_pupil(p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_memberships m join public.schools s on s.id = m.school_id
    where m.user_id = p_user and m.role = 'student' and s.levels is distinct from array['university'])
$$;

create or replace function private.is_listed(p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.people_listing l where l.user_id = p_user and l.visible)
    and private.account_active(p_user) and not private.is_pupil(p_user)
$$;

create or replace function public.colombe_my_listing() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  return (select jsonb_build_object('decided', l.user_id is not null, 'visible', private.is_listed(v),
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
      on conflict (user_id) do update set visible = false, city = null, city_key = null, country_code = null, adult_at = null;
    return;
  end if;
  if p_adult is not true or private.is_pupil(v) then raise exception 'adults_only' using errcode = '42501'; end if;
  if char_length(c) not between 2 and 60 or c ~ '[0-9@/:]' or char_length(private.city_key(c)) < 2
    or not exists (select 1 from public.countries where code = p_country) then
    raise exception 'city_invalid' using errcode = '22023';
  end if;
  insert into private.people_listing (user_id, visible, city, city_key, country_code, adult_at)
    values (v, true, c, private.city_key(c), p_country, now())
    on conflict (user_id) do update set visible = true, city = excluded.city, city_key = excluded.city_key,
      country_code = excluded.country_code, adult_at = coalesce(private.people_listing.adult_at, now()),
      listed_at = case when private.people_listing.visible then private.people_listing.listed_at else now() end;
end $$;

create or replace function public.colombe_people_near(p_query text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); q text := lower(ltrim(btrim(coalesce(p_query, '')), '@')); me private.people_listing;
begin
  if not private.is_listed(v) then return '[]'::jsonb; end if;
  select * into me from private.people_listing where user_id = v;
  return coalesce((select jsonb_agg(to_jsonb(x) - 'rang' - 'listed_at' order by x.rang, x.listed_at desc) from (
    select p.id, p.display_name, p.username, p.avatar_url, p.avatar_design, l.city, 'near' as relation, l.listed_at,
      case when l.country_code = me.country_code and l.city_key = me.city_key then 0 when l.country_code = me.country_code then 1 else 2 end as rang
    from private.people_listing l join public.profiles p on p.id = l.user_id
    where l.visible and l.user_id <> v and private.is_listed(l.user_id) and not private.blocked_between(v, l.user_id)
      and not private.are_contacts(v, l.user_id)
      and coalesce((select accept_requests from private.account_state where user_id = l.user_id), true)
      and (q = '' or strpos(lower(p.display_name), q) > 0 or strpos(coalesce(p.username, ''), q) > 0
        or (private.city_key(q) <> '' and strpos(l.city_key, private.city_key(q)) > 0))
    order by rang, l.listed_at desc limit 60) x), '[]'::jsonb);
end $$;

create or replace function private.forget_listing() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from private.people_listing where user_id = new.user_id;
  return new;
end $$;
drop trigger if exists colombe_forget_listing on private.account_state;
create trigger colombe_forget_listing after insert or update of state on private.account_state
  for each row when (new.state <> 'active') execute function private.forget_listing();

revoke all on function private.city_key(text), private.is_pupil(uuid), private.is_listed(uuid), private.forget_listing() from public, anon, authenticated;
revoke all on function public.colombe_my_listing(), public.colombe_set_listing(boolean, text, text, boolean), public.colombe_people_near(text) from public, anon;
grant execute on function public.colombe_my_listing(), public.colombe_set_listing(boolean, text, text, boolean), public.colombe_people_near(text) to authenticated;
