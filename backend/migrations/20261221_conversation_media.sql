-- Extend the existing private bucket's accepted formats.
begin;
update storage.buckets
set allowed_mime_types = (
  select array_agg(distinct mime)
  from unnest(allowed_mime_types || array[
    'video/mp4', 'video/quicktime', 'audio/mpeg', 'audio/mp4', 'audio/wav'
  ]::text[]) as mime
)
where id = 'colombe-files' and allowed_mime_types is not null;
commit;
