-- Private school attachments. Apply after the school platform migration.
alter table public.school_items add column object_path text;
alter table public.school_items add constraint school_item_object_path
  check (object_path is null or object_path like school_id::text || '/' || id::text || '/%');

insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values ('school-files', 'school-files', false, 26214400,
  array['application/pdf','image/jpeg','image/png','image/webp','video/mp4',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'])
on conflict (id) do nothing;

create function private.school_file_editor(path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select array_length(storage.foldername(path),1) = 3
    and (storage.foldername(path))[3] = (select auth.uid())::text
    and exists (
      select 1 from public.school_items i
      where i.school_id::text = (storage.foldername(path))[1]
        and i.id::text = (storage.foldername(path))[2]
        and private.school_edit_item(i.school_id,i.class_id,i.subject_id)
    )
$$;
create function private.school_file_reader(path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.school_items i where i.object_path = path
      and (private.school_edit_item(i.school_id,i.class_id,i.subject_id)
        or (i.published and private.school_class_access(i.school_id,i.class_id,i.subject_id)))
  ) or private.school_file_editor(path)
$$;
revoke all on function private.school_file_editor(text), private.school_file_reader(text) from public, anon;
grant execute on function private.school_file_editor(text), private.school_file_reader(text) to authenticated;

create policy school_file_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'school-files' and private.school_file_editor(name));
create policy school_file_read on storage.objects for select to authenticated
  using (bucket_id = 'school-files' and private.school_file_reader(name));
create policy school_file_delete on storage.objects for delete to authenticated
  using (bucket_id = 'school-files' and private.school_file_editor(name));
