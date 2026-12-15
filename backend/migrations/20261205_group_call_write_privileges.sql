-- Supabase projects may grant broad table privileges by default; allow only
-- status acceptance on a participant's own invitation.
revoke update on public.group_call_sessions, public.group_call_participants
  from authenticated;
grant update (status, joined_at)
  on public.group_call_participants to authenticated;
