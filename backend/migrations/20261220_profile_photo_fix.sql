-- The client stores photos at <user-id>/<filename>. foldername excludes the filename.
begin;
drop policy if exists "members upload their own profile photo" on storage.objects;
create policy "members upload their own profile photo" on storage.objects
  for insert to authenticated with check (
    bucket_id = 'profile-photos'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and array_length(storage.foldername(name), 1) = 1
  );
drop policy if exists "members delete their own profile photo" on storage.objects;
create policy "members delete their own profile photo" on storage.objects
  for delete to authenticated using (
    bucket_id = 'profile-photos'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and array_length(storage.foldername(name), 1) = 1
  );
commit;
