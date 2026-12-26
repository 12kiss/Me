-- COLOMBE : limite quotidienne de l'assistant, par compte.
-- Le créateur a 300 demandes par jour pour ses essais ; tous les autres gardent 30.
create function public.colombe_ai_limit(p_user uuid) returns integer
language sql stable security definer set search_path = '' as $$
  select case when exists (select 1 from private.colombe_platform_admins where user_id = p_user) then 300 else 30 end
$$;
revoke all on function public.colombe_ai_limit(uuid) from public, anon, authenticated;
grant execute on function public.colombe_ai_limit(uuid) to service_role;
