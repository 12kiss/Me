-- COLOMBE : numéros de téléphone. Je donne le mien, j'enregistre ceux que je connais ;
-- si la personne est sur COLOMBE, elle apparaît. Le numéro n'est jamais montré à quelqu'un d'autre.
-- Il n'est pas encore vérifié par SMS : la première discussion passe donc toujours par une demande.
create table if not exists private.phones (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  phone text not null check (phone ~ '^\+[1-9][0-9]{7,14}$'),
  verified_at timestamptz,
  added_at timestamptz not null default now()
);
create index if not exists phones_phone on private.phones (phone);
create table if not exists private.phone_contacts (
  owner_id uuid not null references public.profiles(id) on delete cascade,
  phone text not null check (phone ~ '^\+[1-9][0-9]{7,14}$'),
  name text not null check (char_length(name) between 1 and 60),
  created_at timestamptz not null default now(),
  primary key (owner_id, phone)
);
create table if not exists private.phone_actions (
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('mine', 'contact')),
  at timestamptz not null default now()
);
create index if not exists phone_actions_recent on private.phone_actions (user_id, kind, at);
alter table private.phones enable row level security;
alter table private.phone_contacts enable row level security;
alter table private.phone_actions enable row level security;
revoke all on private.phones, private.phone_contacts, private.phone_actions from public, anon, authenticated;

-- Contre ceux qui essaieraient des milliers de numéros.
create or replace function private.phone_limit(p_user uuid, p_kind text, p_max int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user::text, 11));
  delete from private.phone_actions where user_id = p_user and at < now() - interval '24 hours';
  if (select count(*) from private.phone_actions where user_id = p_user and kind = p_kind) >= p_max then
    raise exception 'phone_limit' using errcode = 'P0001';
  end if;
  insert into private.phone_actions (user_id, kind) values (p_user, p_kind);
end $$;

create or replace function public.colombe_my_phone() returns text
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  return (select phone from private.phones where user_id = v);
end $$;

create or replace function public.colombe_set_phone(p_phone text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if p_phone is null then
    delete from private.phones where user_id = v;
    return;
  end if;
  if not private.account_active(v) then raise exception 'account_not_active' using errcode = '42501'; end if;
  if p_phone !~ '^\+[1-9][0-9]{7,14}$' then raise exception 'phone_invalid' using errcode = '22023'; end if;
  if exists (select 1 from private.phones where user_id = v and phone = p_phone) then return; end if;
  if exists (select 1 from private.phones where phone = p_phone and verified_at is not null) then
    raise exception 'phone_taken' using errcode = '23505';
  end if;
  perform private.phone_limit(v, 'mine', 5);
  insert into private.phones (user_id, phone) values (v, p_phone)
    on conflict (user_id) do update set phone = excluded.phone, verified_at = null, added_at = now();
end $$;

create or replace function public.colombe_phone_contacts() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  return coalesce((select jsonb_agg(jsonb_build_object('name', c.name, 'phone', c.phone, 'people', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'display_name', p.display_name, 'username', p.username,
          'avatar_url', p.avatar_url, 'avatar_design', p.avatar_design,
          'relation', case when private.has_direct(v, p.id) then 'contact' when private.same_school(v, p.id) then 'school' else 'stranger' end))
      from (select h.user_id from private.phones h where h.phone = c.phone and h.user_id <> v
          and private.account_active(h.user_id) and not private.blocked_between(v, h.user_id)
          and (private.are_contacts(v, h.user_id)
            or coalesce((select accept_requests from private.account_state where user_id = h.user_id), true))
          order by h.verified_at is null, h.added_at limit 3) n
      join public.profiles p on p.id = n.user_id), '[]'::jsonb)) order by lower(c.name))
    from private.phone_contacts c where c.owner_id = v), '[]'::jsonb);
end $$;

create or replace function public.colombe_save_phone_contact(p_name text, p_phone text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); n text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
begin
  if not private.account_active(v) then raise exception 'account_not_active' using errcode = '42501'; end if;
  if coalesce(p_phone, '') !~ '^\+[1-9][0-9]{7,14}$' then raise exception 'phone_invalid' using errcode = '22023'; end if;
  if char_length(n) not between 1 and 60 then raise exception 'name_invalid' using errcode = '22023'; end if;
  if exists (select 1 from private.phones where user_id = v and phone = p_phone) then
    raise exception 'phone_mine' using errcode = '22023';
  end if;
  if not exists (select 1 from private.phone_contacts where owner_id = v and phone = p_phone) then
    perform private.phone_limit(v, 'contact', 60);
    if (select count(*) from private.phone_contacts where owner_id = v) >= 1000 then
      raise exception 'phone_limit' using errcode = 'P0001';
    end if;
  end if;
  insert into private.phone_contacts (owner_id, phone, name) values (v, p_phone, n)
    on conflict (owner_id, phone) do update set name = excluded.name;
  return (select x from jsonb_array_elements(public.colombe_phone_contacts()) x where x->>'phone' = p_phone);
end $$;

create or replace function public.colombe_remove_phone_contact(p_phone text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  delete from private.phone_contacts where owner_id = v and phone = p_phone;
end $$;

create or replace function private.forget_phone() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from private.phones where user_id = new.user_id;
  delete from private.phone_contacts where owner_id = new.user_id;
  delete from private.phone_actions where user_id = new.user_id;
  return new;
end $$;
drop trigger if exists forget_phone on private.account_state;
create trigger forget_phone after update of state on private.account_state
  for each row when (new.state = 'deleted') execute function private.forget_phone();

revoke all on function private.phone_limit(uuid, text, int), private.forget_phone() from public, anon, authenticated;
revoke all on function public.colombe_my_phone(), public.colombe_set_phone(text), public.colombe_phone_contacts(),
  public.colombe_save_phone_contact(text, text), public.colombe_remove_phone_contact(text) from public, anon;
grant execute on function public.colombe_my_phone(), public.colombe_set_phone(text), public.colombe_phone_contacts(),
  public.colombe_save_phone_contact(text, text), public.colombe_remove_phone_contact(text) to authenticated;
