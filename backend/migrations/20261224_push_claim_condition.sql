-- COLOMBE : l'API de Supabase refuse un DELETE sans WHERE, même dans une fonction.
create or replace function public.colombe_push_claim() returns table (push_token text, call boolean)
language plpgsql security definer set search_path = '' as $$
begin
  delete from private.call_invites where created_at < now() - interval '10 minutes';
  return query with pris as (delete from private.push_queue q where q.user_id is not null returning q.user_id, q.call, q.created_at)
    select d.push_token, p.call from pris p join private.notice_devices d on d.user_id = p.user_id
    where d.push_token is not null and p.created_at > now() - interval '1 hour' and private.account_active(p.user_id)
      and exists (select 1 from auth.sessions s where s.id = d.session_id and s.user_id = d.user_id);
end $$;
