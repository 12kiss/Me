-- COLOMBE : retrouver ses contacts d'un coup, et « Vous connaissez peut-être ».
alter table private.phone_actions drop constraint if exists phone_actions_kind_check;
alter table private.phone_actions add constraint phone_actions_kind_check check (kind in ('mine', 'contact', 'import'));

create or replace function public.colombe_import_contacts(p_contacts jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if not private.account_active(v) then raise exception 'account_not_active' using errcode = '42501'; end if;
  if jsonb_typeof(p_contacts) is distinct from 'array' or jsonb_array_length(p_contacts) not between 1 and 2000 then
    raise exception 'contacts_invalid' using errcode = '22023';
  end if;
  perform private.phone_limit(v, 'import', 3);
  insert into private.phone_contacts (owner_id, phone, name)
    select distinct on (x.phone) v, x.phone, left(regexp_replace(btrim(x.name), '\s+', ' ', 'g'), 60)
    from jsonb_to_recordset(p_contacts) as x(name text, phone text)
    where x.phone ~ '^\+[1-9][0-9]{7,14}$' and btrim(coalesce(x.name, '')) <> ''
      and not exists (select 1 from private.phones h where h.user_id = v and h.phone = x.phone)
    order by x.phone, x.name
    on conflict (owner_id, phone) do nothing;
  if (select count(*) from private.phone_contacts where owner_id = v) > 3000 then
    raise exception 'phone_limit' using errcode = 'P0001';
  end if;
  return (select jsonb_build_object('total', count(*), 'found', count(*) filter (where jsonb_array_length(c->'people') > 0))
    from jsonb_array_elements(public.colombe_phone_contacts()) c);
end $$;

create or replace function public.colombe_clear_contacts() returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  delete from private.phone_contacts where owner_id = v;
end $$;

create table if not exists private.suggestion_hidden (
  user_id uuid not null references public.profiles(id) on delete cascade,
  other_id uuid not null references public.profiles(id) on delete cascade,
  primary key (user_id, other_id)
);
alter table private.suggestion_hidden enable row level security;
revoke all on private.suggestion_hidden from public, anon, authenticated;

-- Même classe, même école, même groupe, amis en commun.
-- Un élève n'est proposé qu'à son école. Les amis en commun : adultes de la liste Personnes seulement.
create or replace function public.colombe_suggestions() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); listed boolean := private.is_listed(v); pupil boolean := private.is_pupil(v);
begin
  return coalesce((with proches as (
      select b.user_id as id, 100 as points, 'Même classe' as reason
        from public.school_enrollments a join public.school_enrollments b on b.class_id = a.class_id and b.school_id = a.school_id
        where a.user_id = v
      union all
      select b.user_id, 60, 'Même école'
        from public.school_memberships a join public.school_memberships b on b.school_id = a.school_id where a.user_id = v
      union all
      select b.user_id, 40, 'Dans le groupe ' || left(c.title, 40)
        from public.conversation_members a join public.conversations c on c.id = a.conversation_id and c.kind = 'group'
        join public.conversation_members b on b.conversation_id = a.conversation_id
        where a.user_id = v and not private.is_official_group(c.id)
      union all
      select o.user_id, 10 + least(count(distinct f.user_id), 20)::int,
          case when count(distinct f.user_id) = 1 then '1 ami en commun' else count(distinct f.user_id) || ' amis en commun' end
        from public.conversation_members a
        join public.conversations c on c.id = a.conversation_id and c.kind = 'direct'
        join public.conversation_members f on f.conversation_id = c.id and f.user_id <> v
        join public.conversation_members g on g.user_id = f.user_id
        join public.conversations d on d.id = g.conversation_id and d.kind = 'direct'
        join public.conversation_members o on o.conversation_id = d.id and o.user_id not in (f.user_id, v)
        where a.user_id = v and listed and private.is_listed(o.user_id)
          and not private.blocked_between(v, f.user_id) and not private.blocked_between(f.user_id, o.user_id)
        group by o.user_id
    ), choix as (
      select distinct on (id) id, points, reason from proches where id <> v order by id, points desc
    )
    select jsonb_agg(jsonb_build_object('id', x.id, 'display_name', x.display_name, 'username', x.username, 'avatar_url', x.avatar_url,
        'avatar_design', x.avatar_design, 'reason', x.reason, 'relation', x.relation) order by x.points desc, lower(x.display_name))
    from (select p.id, p.display_name, p.username, p.avatar_url, p.avatar_design, c.reason, c.points,
          case when private.same_school(v, p.id) then 'school' else 'stranger' end as relation
        from choix c join public.profiles p on p.id = c.id
        where private.account_active(p.id) and not private.blocked_between(v, p.id) and not private.has_direct(v, p.id)
          and not exists (select 1 from private.suggestion_hidden h where h.user_id = v and h.other_id = p.id)
          and (private.same_school(v, p.id) or (c.points < 60 and not pupil and not private.is_pupil(p.id)
            and coalesce((select accept_requests from private.account_state where user_id = p.id), true)))
        order by c.points desc, lower(p.display_name) limit 20) x), '[]'::jsonb);
end $$;

create or replace function public.colombe_hide_suggestion(p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  if p_user is null or p_user = v or not exists (select 1 from public.profiles where id = p_user) then return; end if;
  insert into private.suggestion_hidden (user_id, other_id) values (v, p_user) on conflict do nothing;
end $$;

create or replace function private.forget_phone() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from private.phones where user_id = new.user_id;
  delete from private.phone_contacts where owner_id = new.user_id;
  delete from private.phone_actions where user_id = new.user_id;
  delete from private.suggestion_hidden where new.user_id in (user_id, other_id);
  return new;
end $$;

revoke all on function public.colombe_import_contacts(jsonb), public.colombe_clear_contacts(), public.colombe_suggestions(),
  public.colombe_hide_suggestion(uuid) from public, anon;
grant execute on function public.colombe_import_contacts(jsonb), public.colombe_clear_contacts(), public.colombe_suggestions(),
  public.colombe_hide_suggestion(uuid) to authenticated;
