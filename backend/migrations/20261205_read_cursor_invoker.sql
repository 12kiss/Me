-- Run after product_modules.sql to keep the callable RPC under caller RLS.
create or replace function public.mark_conversation_read(
  p_conversation_id uuid,
  p_last_read_at timestamptz
)
returns void
language plpgsql
security invoker
set search_path to ''
as $function$
declare
  caller_id uuid := (select auth.uid());
begin
  if caller_id is null or not private.is_conversation_member(p_conversation_id) then
    raise exception 'Not authorized to update this conversation.' using errcode = '42501';
  end if;

  insert into public.conversation_reads (conversation_id, user_id, last_read_at)
  values (p_conversation_id, caller_id, p_last_read_at)
  on conflict (conversation_id, user_id) do update
    set last_read_at = greatest(public.conversation_reads.last_read_at, excluded.last_read_at);
end;
$function$;
revoke all on function public.mark_conversation_read(uuid, timestamptz) from public, anon;
grant execute on function public.mark_conversation_read(uuid, timestamptz) to authenticated;
