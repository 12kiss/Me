-- Allow a conversation member to invite another member to an individual or
-- small-group call. The topic still binds the invitation to one recipient.
create or replace function private.can_invite_to_conversation(
  p_conversation_id uuid,
  p_target_user_id uuid
)
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select (select auth.uid()) is not null
    and p_target_user_id is not null
    and private.is_conversation_member(p_conversation_id)
    and exists (
      select 1
      from public.conversations c
      join public.conversation_members cm on cm.conversation_id = c.id
      where c.id = p_conversation_id
        and c.kind in ('direct', 'group')
        and cm.user_id = p_target_user_id
    );
$function$;

revoke all on function private.can_invite_to_conversation(uuid, uuid)
  from public, anon;
grant execute on function private.can_invite_to_conversation(uuid, uuid)
  to authenticated;
