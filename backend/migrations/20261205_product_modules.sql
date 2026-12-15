-- COLOMBE product modules: synced read state, private conversation files,
-- published learning resources, school agenda, and a 1,000-account ceiling.
begin;

create table if not exists public.conversation_reads (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  last_read_at timestamptz not null default now(),
  primary key (conversation_id, user_id)
);
alter table public.conversation_reads enable row level security;

drop policy if exists "users read own conversation cursor" on public.conversation_reads;
create policy "users read own conversation cursor"
  on public.conversation_reads for select to authenticated
  using (user_id = (select auth.uid()) and private.is_conversation_member(conversation_id));

drop policy if exists "users create own conversation cursor" on public.conversation_reads;
create policy "users create own conversation cursor"
  on public.conversation_reads for insert to authenticated
  with check (user_id = (select auth.uid()) and private.is_conversation_member(conversation_id));

drop policy if exists "users update own conversation cursor" on public.conversation_reads;
create policy "users update own conversation cursor"
  on public.conversation_reads for update to authenticated
  using (user_id = (select auth.uid()) and private.is_conversation_member(conversation_id))
  with check (user_id = (select auth.uid()) and private.is_conversation_member(conversation_id));
revoke all on table public.conversation_reads from public, anon;
grant select, insert, update on table public.conversation_reads to authenticated;
grant all on table public.conversation_reads to service_role;

create or replace function public.mark_conversation_read(
  p_conversation_id uuid,
  p_last_read_at timestamptz
)
returns void
language plpgsql
security definer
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

create table if not exists public.conversation_attachments (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  uploader_id uuid not null references auth.users(id) on delete cascade,
  object_path text not null unique,
  file_name text not null check (char_length(file_name) between 1 and 255),
  content_type text not null,
  size_bytes bigint not null check (size_bytes between 1 and 26214400),
  created_at timestamptz not null default now()
);
create index if not exists conversation_attachments_conversation_created_idx
  on public.conversation_attachments (conversation_id, created_at desc);
alter table public.conversation_attachments enable row level security;

drop policy if exists "conversation members read attachments" on public.conversation_attachments;
create policy "conversation members read attachments"
  on public.conversation_attachments for select to authenticated
  using (private.is_conversation_member(conversation_id));

drop policy if exists "members upload own attachments" on public.conversation_attachments;
create policy "members upload own attachments"
  on public.conversation_attachments for insert to authenticated
  with check (
    uploader_id = (select auth.uid())
    and private.is_conversation_member(conversation_id)
    and split_part(object_path, '/', 1) = conversation_id::text
    and split_part(object_path, '/', 2) = (select auth.uid())::text
  );

drop policy if exists "authors delete own attachments" on public.conversation_attachments;
create policy "authors delete own attachments"
  on public.conversation_attachments for delete to authenticated
  using (uploader_id = (select auth.uid()) and private.is_conversation_member(conversation_id));
revoke all on table public.conversation_attachments from public, anon;
grant select, insert, delete on table public.conversation_attachments to authenticated;
grant all on table public.conversation_attachments to service_role;

create table if not exists public.learning_resources (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 1 and 180),
  description text not null default '',
  object_path text not null unique,
  file_name text not null,
  content_type text not null default 'application/pdf' check (content_type = 'application/pdf'),
  published boolean not null default false,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists learning_resources_published_created_idx
  on public.learning_resources (published, created_at desc);
alter table public.learning_resources enable row level security;

drop policy if exists "members read published learning resources" on public.learning_resources;
create policy "members read published learning resources"
  on public.learning_resources for select to authenticated
  using (published);
revoke all on table public.learning_resources from public, anon;
grant select on table public.learning_resources to authenticated;
grant all on table public.learning_resources to service_role;

create table if not exists public.school_events (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 1 and 180),
  description text not null default '',
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);
create index if not exists school_events_starts_at_idx on public.school_events (starts_at);
alter table public.school_events enable row level security;

drop policy if exists "members read school agenda" on public.school_events;
create policy "members read school agenda"
  on public.school_events for select to authenticated using (true);
revoke all on table public.school_events from public, anon;
grant select on table public.school_events to authenticated;
grant all on table public.school_events to service_role;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'colombe-files', 'colombe-files', false, 26214400,
  array['application/pdf','image/jpeg','image/png','image/webp','text/plain',
        'application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet']
)
on conflict (id) do update
set public = false, file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "members read private COLOMBE files" on storage.objects;
create policy "members read private COLOMBE files"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'colombe-files' and (
      (storage.foldername(name))[1] = 'courses' and exists (
        select 1 from public.learning_resources r
        where r.object_path = name and r.published
      )
      or case
        when (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
          then private.is_conversation_member(((storage.foldername(name))[1])::uuid)
        else false
      end
    )
  );

drop policy if exists "members upload private conversation files" on storage.objects;
create policy "members upload private conversation files"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'colombe-files'
    and case
      when (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        then private.is_conversation_member(((storage.foldername(name))[1])::uuid)
          and (storage.foldername(name))[2] = (select auth.uid())::text
      else false
    end
  );

drop policy if exists "authors delete private conversation files" on storage.objects;
create policy "authors delete private conversation files"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'colombe-files'
    and case
      when (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        then private.is_conversation_member(((storage.foldername(name))[1])::uuid)
          and (storage.foldername(name))[2] = (select auth.uid())::text
      else false
    end
  );

create or replace function private.enforce_colombe_user_limit()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  user_count integer;
begin
  perform pg_advisory_xact_lock(812734, 5);
  select count(*) into user_count from auth.users;
  if user_count >= 1000 then
    raise exception 'COLOMBE est limité à mille comptes maximum.';
  end if;
  return new;
end;
$function$;

commit;
