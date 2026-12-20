begin;
-- Platform operators receive only operational metadata and submitted reports.
create function public.colombe_platform_console() returns jsonb
language plpgsql security definer set search_path='' as $$
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode='42501'; end if;
  return jsonb_build_object(
    'counts', jsonb_build_object(
      'accounts',(select count(*) from auth.users),
      'schools',(select count(*) from public.schools),
      'pending_reports',(select count(*) from public.message_reports where status='pending')),
    'schools',coalesce((select jsonb_agg(x) from (
      select s.id,s.name,s.country_code,sub.status,sub.valid_until
      from public.schools s left join public.school_subscriptions sub on sub.school_id=s.id
      order by s.name limit 500
    ) x),'[]'::jsonb),
    'reports',coalesce((select jsonb_agg(x) from (
      select id,reporter_id,conversation_id,reason,status,created_at
      from public.message_reports order by created_at desc limit 100
    ) x),'[]'::jsonb),
    'audit',coalesce((select jsonb_agg(x) from (
      select actor_id,school_id,action,object_id,created_at
      from private.colombe_school_audit order by id desc limit 100
    ) x),'[]'::jsonb)
  );
end $$;
create function public.colombe_review_report(p_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  if not private.is_platform_admin() then raise exception 'Forbidden' using errcode='42501'; end if;
  update public.message_reports set status='reviewed' where id=p_id and status='pending';
  if found then
    insert into private.colombe_school_audit(actor_id,action,object_id)
      values(auth.uid(),'message_report.reviewed',p_id::text);
  end if;
end $$;
revoke all on function public.colombe_platform_console(), public.colombe_review_report(uuid) from public, anon;
grant execute on function public.colombe_platform_console(), public.colombe_review_report(uuid) to authenticated;
commit;
