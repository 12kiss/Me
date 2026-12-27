-- COLOMBE : l'appelant sait si le téléphone de l'autre sonne vraiment.
alter table private.call_log add column if not exists rang_at timestamptz;

-- Application ouverte : l'écran d'appel vient de s'afficher.
create or replace function public.colombe_call_rang(p_call_id text) returns void
language sql security definer set search_path = '' as $$
  update private.call_log set rang_at = now()
  where call_id = p_call_id and callee_id = private.require_user() and rang_at is null and created_at > now() - interval '70 seconds'
$$;

-- Application fermée : la notification d'appel vient de s'afficher. Même jeton secret que colombe_device_sync.
create or replace function public.colombe_device_rang(p_token text, p_calls text[]) returns void
language plpgsql security definer set search_path = '' as $$
declare d private.notice_devices;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' or coalesce(cardinality(p_calls), 0) not between 1 and 20 then return; end if;
  select * into d from private.notice_devices where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
  if not found or not private.account_active(d.user_id) or not exists (select 1 from auth.sessions where id = d.session_id and user_id = d.user_id) then return; end if;
  update private.call_log set rang_at = now()
  where call_id = any (p_calls) and callee_id = d.user_id and rang_at is null and created_at > now() - interval '70 seconds';
end $$;

-- L'appelant, et lui seul : combien de téléphones sonnent, combien ont refusé.
create or replace function public.colombe_call_progress(p_call_id text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('total', count(*), 'rang', count(rang_at), 'refused', count(*) filter (where status = 'refused'))
  from private.call_log where call_id = p_call_id and caller_id = private.require_user()
$$;

revoke all on function public.colombe_call_rang(text), public.colombe_call_progress(text), public.colombe_device_rang(text, text[]) from public, anon;
grant execute on function public.colombe_call_rang(text), public.colombe_call_progress(text) to authenticated;
grant execute on function public.colombe_device_rang(text, text[]) to anon, authenticated;
