-- COLOMBE : la mémoire de COLOMBE IA. Chacun ne lit et n'efface que la sienne ; seul le serveur écrit les échanges.
create table public.ai_chats (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (char_length(title) between 1 and 80),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index ai_chats_user_idx on public.ai_chats (user_id, updated_at desc);
create table public.ai_messages (
  id bigint generated always as identity primary key,
  chat_id uuid not null references public.ai_chats(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('user', 'assistant')),
  body text not null check (char_length(body) between 1 and 8000),
  spoken boolean not null default false,
  created_at timestamptz not null default now()
);
create index ai_messages_chat_idx on public.ai_messages (chat_id, id desc);
create index ai_messages_user_idx on public.ai_messages (user_id, id desc);
-- notes : l'essentiel retenu, relu par COLOMBE IA. seen_id : dernier message déjà résumé.
create table public.ai_memory (
  user_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  enabled boolean not null default true,
  notes text not null default '' check (char_length(notes) <= 4000),
  seen_id bigint not null default 0,
  updated_at timestamptz not null default now()
);
alter table public.ai_chats enable row level security;
alter table public.ai_messages enable row level security;
alter table public.ai_memory enable row level security;
revoke all on public.ai_chats, public.ai_messages, public.ai_memory from public, anon, authenticated;
grant select, delete on public.ai_chats to authenticated;
grant select on public.ai_messages, public.ai_memory to authenticated;
grant select, insert, update, delete on public.ai_chats, public.ai_messages, public.ai_memory to service_role;
create policy "mes discussions" on public.ai_chats for select to authenticated using (user_id = (select auth.uid()));
create policy "effacer mes discussions" on public.ai_chats for delete to authenticated using (user_id = (select auth.uid()));
create policy "mes échanges" on public.ai_messages for select to authenticated using (user_id = (select auth.uid()));
create policy "ma mémoire" on public.ai_memory for select to authenticated using (user_id = (select auth.uid()));

-- Se souvenir ou non.
create function public.colombe_ai_remember(p_on boolean) returns void
language sql security definer set search_path = '' as $$
  insert into public.ai_memory (user_id, enabled) values (private.require_user(), coalesce(p_on, true))
  on conflict (user_id) do update set enabled = excluded.enabled, updated_at = now()
$$;

-- Tout oublier : les discussions et l'essentiel retenu.
create function public.colombe_ai_forget() returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  delete from public.ai_chats where user_id = v;
  update public.ai_memory set notes = '', seen_id = 0, updated_at = now() where user_id = v;
end $$;

-- Ce que COLOMBE a dit à voix haute. Ni le son ni la voix de la personne ne sont gardés.
create function public.colombe_ai_keep_voice(p_text text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); t text := btrim(left(coalesce(p_text, ''), 8000)); c uuid;
begin
  if char_length(t) < 40 or exists (select 1 from public.ai_memory where user_id = v and not enabled) then return; end if;
  if (select count(*) from public.ai_messages where user_id = v and spoken and created_at > now() - interval '1 day') >= 40 then return; end if;
  insert into public.ai_chats (user_id, title) values (v, 'À voix haute') returning id into c;
  insert into public.ai_messages (chat_id, user_id, role, body, spoken) values (c, v, 'assistant', t, true);
end $$;

-- Un compte supprimé n'en garde rien.
create function private.forget_account() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.ai_chats where user_id = new.user_id;
  delete from public.ai_memory where user_id = new.user_id;
  delete from public.my_tasks where user_id = new.user_id;
  delete from private.call_log where caller_id = new.user_id or callee_id = new.user_id;
  delete from private.ai_images where user_id = new.user_id;
  return null;
end $$;
create trigger forget_account after update of state on private.account_state
  for each row when (new.state = 'deleted' and old.state is distinct from 'deleted') execute function private.forget_account();

revoke all on function private.forget_account() from public, anon, authenticated;
revoke all on function public.colombe_ai_remember(boolean), public.colombe_ai_forget(), public.colombe_ai_keep_voice(text) from public, anon;
grant execute on function public.colombe_ai_remember(boolean), public.colombe_ai_forget(), public.colombe_ai_keep_voice(text) to authenticated;
