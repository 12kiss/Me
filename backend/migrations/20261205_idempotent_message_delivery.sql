-- Give each client-side outbox entry a stable identity so retrying after a
-- network timeout cannot create duplicate messages.
alter table public.messages
  add column if not exists client_message_id uuid;

create unique index if not exists messages_sender_client_message_id_uidx
  on public.messages (sender_id, client_message_id)
  where client_message_id is not null;

create or replace function public.send_message_idempotent(
  p_conversation_id uuid,
  p_client_message_id uuid,
  p_body text
)
returns uuid
language plpgsql
security invoker
set search_path to ''
as $function$
declare
  caller_id uuid := (select auth.uid());
  message_id uuid;
begin
  if caller_id is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;
  if p_client_message_id is null
    or p_body is null
    or pg_catalog.char_length(p_body) < 1
    or pg_catalog.char_length(p_body) > 5000
  then
    raise exception 'Invalid message payload.' using errcode = '22023';
  end if;
  if not private.is_conversation_member(p_conversation_id) then
    raise exception 'Not authorized to send to this conversation.' using errcode = '42501';
  end if;

  insert into public.messages (
    conversation_id, sender_id, body, client_message_id
  ) values (
    p_conversation_id, caller_id, p_body, p_client_message_id
  )
  on conflict (sender_id, client_message_id)
    where client_message_id is not null
    do nothing
  returning id into message_id;

  if message_id is null then
    select m.id into message_id
    from public.messages as m
    where m.sender_id = caller_id
      and m.client_message_id = p_client_message_id
      and m.conversation_id = p_conversation_id
      and m.body = p_body;
    if message_id is null then
      raise exception 'Message identifier was already used for different content.'
        using errcode = '23505';
    end if;
  end if;

  return message_id;
end;
$function$;

revoke all on function public.send_message_idempotent(uuid, uuid, text)
  from public, anon;
grant execute on function public.send_message_idempotent(uuid, uuid, text)
  to authenticated;
