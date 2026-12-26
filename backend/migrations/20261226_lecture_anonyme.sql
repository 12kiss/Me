-- COLOMBE : sans connexion, plus aucun droit de lecture sur ces tables (la RLS bloquait déjà).
revoke select on public.conversations, public.conversation_members, public.messages, public.profiles from anon;
