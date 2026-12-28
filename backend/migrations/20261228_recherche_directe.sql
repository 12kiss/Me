-- La barre de recherche trouve tout de suite les personnes et les communautés.
-- Chercher ne demande plus aucun réglage. Être trouvé reste réservé aux 18 ans et plus qui ont dit oui.
begin;
create or replace function public.colombe_find_people(p_query text default '') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); q text := lower(btrim(coalesce(p_query, ''))); u text := ltrim(q, '@');
  wide boolean := char_length(u) between 2 and 60 and private.account_active(v) and not private.is_pupil(v);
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
      and (private.name_matches(p.display_name, u) or (u ~ '^[a-z0-9.]{2,30}$' and starts_with(p.username, u)))
      and private.is_findable(p.id) and not private.blocked_between(v, p.id)
      and coalesce((select accept_requests from private.account_state where user_id = p.id), true)
    order by lower(p.display_name) limit 30)) x), '[]'::jsonb);
end $$;

-- Une communauté se montre dans la recherche seulement si ses responsables le veulent.
alter table public.communities add column findable boolean not null default false;
create index communities_findable on public.communities (id) where findable;
create function public.colombe_community_findable(p_community uuid, p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_community_admin(p_community);
  update public.communities set findable = coalesce(p_on, false) where id = p_community;
end $$;
create function public.colombe_community_is_findable(p_community uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  if private.community_role(p_community, private.require_user()) is null then raise exception 'community_forbidden' using errcode = '42501'; end if;
  return (select findable from public.communities where id = p_community);
end $$;
create function public.colombe_find_communities(p_query text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user(); q text := lower(btrim(coalesce(p_query, '')));
begin
  if char_length(q) not between 2 and 60 then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(to_jsonb(x) order by not x.joined, x.members desc, lower(x.name)) from (
    select c.id, c.name, c.emoji, c.color, c.approval, private.community_role(c.id, v) is not null as joined,
      (select count(*) from public.community_members m where m.community_id = c.id) as members,
      (select k.code from private.community_codes k where k.community_id = c.id) as code
    from public.communities c
    where private.name_matches(c.name, q) and (private.community_role(c.id, v) is not null or (c.findable and private.may_join_community(c.id, v)
      and not private.blocked_between(v, c.created_by)))
    limit 20) x), '[]'::jsonb);
end $$;
revoke all on function public.colombe_community_findable(uuid, boolean), public.colombe_community_is_findable(uuid), public.colombe_find_communities(text) from public, anon;
grant execute on function public.colombe_community_findable(uuid, boolean), public.colombe_community_is_findable(uuid), public.colombe_find_communities(text) to authenticated;
commit;
