-- COLOMBE : rôle parent. Un parent voit seulement son enfant, après validation par l'école.
-- L'accès vient du lien validé, jamais du rôle seul. Un enseignant peut aussi suivre son enfant.

alter table public.school_memberships drop constraint school_memberships_role_check;
alter table public.school_memberships add constraint school_memberships_role_check
  check (role in ('admin','teacher','student','parent'));

create table public.school_parent_links (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id),
  parent_id uuid not null references auth.users(id) on delete cascade,
  student_id uuid,
  child_name text not null check (char_length(child_name) between 2 and 120),
  child_class text not null default '' check (char_length(child_class) <= 80),
  relation text not null check (relation in ('mother','father','guardian')),
  status text not null default 'pending' check (status in ('pending','accepted','refused','removed')),
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  foreign key (school_id, student_id) references public.school_memberships(school_id, user_id),
  check (status <> 'accepted' or student_id is not null),
  check (student_id is null or student_id <> parent_id)
);
create unique index school_parent_links_accepted_key on public.school_parent_links (school_id, parent_id, student_id) where status = 'accepted';
create index school_parent_links_parent_idx on public.school_parent_links (parent_id, status);
create index school_parent_links_student_idx on public.school_parent_links (school_id, student_id) where status = 'accepted';
create index school_parent_links_reviewer_idx on public.school_parent_links (reviewed_by);
alter table public.school_parent_links enable row level security;
revoke all on public.school_parent_links from public, anon, authenticated;
grant select on public.school_parent_links to authenticated;
grant all on public.school_parent_links to service_role;

-- 1. Qui voit quoi ---------------------------------------------------------------
create function private.parent_of(s uuid, p_student uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_parent_links
    where school_id = s and student_id = p_student and parent_id = (select auth.uid()) and status = 'accepted')
$$;
create function private.parent_in_class(s uuid, c uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_parent_links l
    join public.school_enrollments e on e.school_id = l.school_id and e.user_id = l.student_id
    where l.school_id = s and e.class_id = c and l.parent_id = (select auth.uid()) and l.status = 'accepted')
$$;
create function private.teaches_student(s uuid, p_student uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_enrollments e
    where e.school_id = s and e.user_id = p_student and private.school_teaches(s, e.class_id, null))
$$;
revoke all on function private.parent_of(uuid, uuid), private.parent_in_class(uuid, uuid), private.teaches_student(uuid, uuid) from public, anon;
grant execute on function private.parent_of(uuid, uuid), private.parent_in_class(uuid, uuid), private.teaches_student(uuid, uuid) to authenticated;

create policy parent_links_read on public.school_parent_links for select to authenticated using (
  parent_id = (select auth.uid()) or private.school_role(school_id, array['admin'])
  or (status = 'accepted' and (student_id = (select auth.uid()) or private.teaches_student(school_id, student_id))));

-- Lecture seulement. Les brouillons, les autres élèves et la discussion de classe restent fermés.
create policy parent_reads_attendance on public.school_attendance for select to authenticated
  using (private.parent_of(school_id, student_id));
create policy parent_reads_enrollment on public.school_enrollments for select to authenticated
  using (private.parent_of(school_id, user_id));
create policy parent_reads_submissions on public.school_submissions for select to authenticated
  using (private.parent_of(school_id, student_id));
create policy parent_reads_reports on public.school_report_cards for select to authenticated
  using (published and private.school_active(school_id) and private.parent_of(school_id, student_id));
create policy parent_reads_classes on public.school_classes for select to authenticated
  using (private.parent_in_class(school_id, id));
create policy parent_reads_items on public.school_items for select to authenticated
  using (published and class_id is not null and private.school_active(school_id) and private.parent_in_class(school_id, class_id));

create or replace function private.school_file_reader(path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.school_items i where i.object_path = path
      and (private.school_edit_item(i.school_id,i.class_id,i.subject_id)
        or (i.published and private.school_class_access(i.school_id,i.class_id,i.subject_id))
        or (i.published and private.school_active(i.school_id) and private.parent_in_class(i.school_id,i.class_id)))
  ) or private.school_file_editor(path)
$$;

-- 2. Demande du parent et décision de l'école ------------------------------------
create function public.colombe_request_child(p_school uuid, p_child_name text, p_child_class text, p_relation text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); r uuid; nom text := regexp_replace(btrim(coalesce(p_child_name, '')), '\s+', ' ', 'g');
begin
  if not private.account_active(v) then raise exception 'account_not_active' using errcode = '42501'; end if;
  if char_length(nom) not between 2 and 120 or char_length(coalesce(p_child_class, '')) > 80
    or p_relation is null or p_relation not in ('mother','father','guardian')
    or not exists (select 1 from public.schools where id = p_school) then
    raise exception 'child_request_invalid' using errcode = '22023';
  end if;
  if exists (select 1 from public.school_memberships where school_id = p_school and user_id = v and role = 'student') then
    raise exception 'student_cannot_be_parent' using errcode = '42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v::text, 9));
  if exists (select 1 from public.school_parent_links where school_id = p_school and parent_id = v and status = 'pending'
      and lower(child_name) = lower(nom)) then
    raise exception 'child_request_exists' using errcode = '23505';
  end if;
  if (select count(*) from public.school_parent_links where parent_id = v and (status = 'pending' or created_at > now() - interval '24 hours')) >= 6 then
    raise exception 'too_many_child_requests' using errcode = 'P0001';
  end if;
  insert into public.school_parent_links (school_id, parent_id, child_name, child_class, relation)
    values (p_school, v, nom, btrim(coalesce(p_child_class, '')), p_relation) returning id into r;
  return r;
end $$;

create function public.colombe_review_child(p_link uuid, p_accept boolean, p_student uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
declare l public.school_parent_links;
begin
  select * into l from public.school_parent_links where id = p_link for update;
  if not found or not private.school_role(l.school_id, array['admin']) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if l.status <> 'pending' or p_accept is null then raise exception 'Invalid request' using errcode = '22023'; end if;
  if p_accept then
    if not private.account_active(l.parent_id) then raise exception 'account_not_active' using errcode = '42501'; end if;
    if not exists (select 1 from public.school_memberships where school_id = l.school_id and user_id = p_student and role = 'student')
      or exists (select 1 from public.school_memberships where school_id = l.school_id and user_id = l.parent_id and role = 'student') then
      raise exception 'student_required' using errcode = '22023';
    end if;
    if exists (select 1 from public.school_parent_links where school_id = l.school_id and parent_id = l.parent_id and student_id = p_student and status = 'accepted') then
      raise exception 'already_linked' using errcode = '23505';
    end if;
    insert into public.school_memberships (school_id, user_id, role) values (l.school_id, l.parent_id, 'parent') on conflict do nothing;
  end if;
  update public.school_parent_links set status = case when p_accept then 'accepted' else 'refused' end,
    student_id = case when p_accept then p_student end, reviewed_by = (select auth.uid()), reviewed_at = now() where id = p_link;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id)
    values ((select auth.uid()), l.school_id, case when p_accept then 'parent.accepted' else 'parent.refused' end, p_link::text);
end $$;

-- Sans enfant relié, une personne qui n'est que parent quitte l'école.
create function private.drop_parent_membership(s uuid, p_parent uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.school_parent_links where school_id = s and parent_id = p_parent and status = 'accepted')
    and exists (select 1 from public.school_memberships where school_id = s and user_id = p_parent and role = 'parent') then
    delete from public.school_notifications where school_id = s and user_id = p_parent;
    delete from public.school_memberships where school_id = s and user_id = p_parent and role = 'parent';
  end if;
end $$;

create function public.colombe_remove_child_link(p_link uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); l public.school_parent_links;
begin
  select * into l from public.school_parent_links where id = p_link for update;
  if not found or (l.parent_id <> v and not private.school_role(l.school_id, array['admin'])) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if l.status not in ('pending','accepted') then raise exception 'Invalid request' using errcode = '22023'; end if;
  update public.school_parent_links set status = 'removed' where id = p_link;
  perform private.drop_parent_membership(l.school_id, l.parent_id);
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values (v, l.school_id, 'parent.removed', p_link::text);
end $$;

-- Un parent déjà relié peut aussi devenir enseignant ou administrateur de la même école.
create or replace function public.colombe_request_school(p_school uuid, p_class uuid default null) returns uuid
language plpgsql security definer set search_path='' as $$
declare r uuid;
begin
  if auth.uid() is null or exists (select 1 from public.school_memberships
      where school_id = p_school and user_id = (select auth.uid()) and role <> 'parent') then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  insert into public.school_membership_requests(school_id,user_id,class_id)
    values(p_school,auth.uid(),p_class) returning id into r;
  return r;
end $$;
create or replace function public.colombe_review_request(p_request uuid, p_accept boolean, p_role text default 'student')
returns void language plpgsql security definer set search_path='' as $$
declare r public.school_membership_requests;
begin
  select * into r from public.school_membership_requests where id=p_request for update;
  if not found or not private.school_role(r.school_id,array['admin']) then raise exception 'Forbidden' using errcode='42501'; end if;
  if r.status <> 'pending' or p_role not in ('student','teacher','admin') then raise exception 'Invalid request'; end if;
  if p_accept then
    if p_role = 'student' and exists (select 1 from public.school_memberships
        where school_id = r.school_id and user_id = r.user_id and role = 'parent') then
      raise exception 'parent_cannot_be_student' using errcode = '22023';
    end if;
    insert into public.school_memberships as m (school_id,user_id,role) values(r.school_id,r.user_id,p_role)
      on conflict (school_id,user_id) do update set role = excluded.role where m.role = 'parent';
    if p_role='student' and r.class_id is not null then
      insert into public.school_enrollments(school_id,class_id,user_id) values(r.school_id,r.class_id,r.user_id);
    end if;
  end if;
  update public.school_membership_requests set status=case when p_accept then 'accepted' else 'refused' end,
    reviewed_by=auth.uid() where id=p_request;
  insert into private.colombe_school_audit(actor_id,school_id,action,object_id)
    values(auth.uid(),r.school_id,case when p_accept then 'membership.accepted' else 'membership.refused' end,p_request::text);
end $$;

-- 3. Justifier une absence et signer un bulletin ----------------------------------
alter table public.school_attendance
  add column justified_by uuid references auth.users(id) on delete set null,
  add column justified_at timestamptz;
alter table public.school_report_cards
  add column signed_by uuid references auth.users(id) on delete set null,
  add column signed_at timestamptz;
create index school_attendance_justified_idx on public.school_attendance (justified_by) where justified_by is not null;
create index school_report_cards_signed_idx on public.school_report_cards (signed_by) where signed_by is not null;

-- Personne ne peut écrire « justifié par le parent » à sa place.
create function private.guard_justification() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if current_setting('colombe.justify', true) = 'on' then return new; end if;
  if tg_op = 'INSERT' or new.justification is distinct from old.justification or new.status is distinct from old.status then
    new.justified_by := null;
    new.justified_at := null;
  else
    new.justified_by := old.justified_by;
    new.justified_at := old.justified_at;
  end if;
  return new;
end $$;
create trigger guard_justification before insert or update on public.school_attendance
  for each row execute function private.guard_justification();

create function public.colombe_justify_absence(p_school uuid, p_class uuid, p_student uuid, p_day date, p_text text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); t text := btrim(coalesce(p_text, ''));
begin
  if not private.parent_of(p_school, p_student) then raise exception 'Forbidden' using errcode = '42501'; end if;
  if char_length(t) not between 3 and 500 then raise exception 'justification_invalid' using errcode = '22023'; end if;
  perform set_config('colombe.justify', 'on', true);
  update public.school_attendance set justification = t, justified_by = v, justified_at = now()
    where school_id = p_school and class_id = p_class and student_id = p_student and day = p_day and status in ('absent','late');
  if not found then raise exception 'nothing_to_justify' using errcode = '22023'; end if;
  perform set_config('colombe.justify', '', true);
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values (v, p_school, 'absence.justified', p_student::text);
end $$;

-- Un bulletin modifié après la signature doit être signé de nouveau.
create function private.clear_report_signature() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.summary is distinct from old.summary then
    new.signed_by := null;
    new.signed_at := null;
  end if;
  return new;
end $$;
create trigger clear_report_signature before update on public.school_report_cards
  for each row execute function private.clear_report_signature();

create function public.colombe_sign_report(p_report uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.require_user(); r public.school_report_cards;
begin
  select * into r from public.school_report_cards where id = p_report for update;
  if not found or not r.published or not private.school_active(r.school_id) or not private.parent_of(r.school_id, r.student_id) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if r.signed_at is not null then return; end if;
  update public.school_report_cards set signed_by = v, signed_at = now() where id = p_report;
  insert into private.colombe_school_audit (actor_id, school_id, action, object_id) values (v, r.school_id, 'report.signed', p_report::text);
end $$;

-- 4. Protection des élèves : un parent ne peut pas écrire aux autres enfants -------
-- Il parle directement à la direction, aux enseignants de son enfant et à son enfant.
create function private.parent_knows(s uuid, p_parent uuid, p_other uuid, p_other_role text) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_other_role = 'admin'
    or exists (select 1 from public.school_parent_links l
      where l.school_id = s and l.parent_id = p_parent and l.student_id = p_other and l.status = 'accepted')
    or exists (select 1 from public.school_parent_links l
      join public.school_enrollments e on e.school_id = l.school_id and e.user_id = l.student_id
      join public.school_teacher_assignments t on t.school_id = e.school_id and t.class_id = e.class_id
      where l.school_id = s and l.parent_id = p_parent and l.status = 'accepted' and t.user_id = p_other)
$$;
create or replace function private.same_school(p_a uuid, p_b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.school_memberships a join public.school_memberships b on b.school_id = a.school_id
    where a.user_id = p_a and b.user_id = p_b
      and ((a.role <> 'parent' and b.role <> 'parent')
        or (a.role = 'parent' and private.parent_knows(a.school_id, a.user_id, b.user_id, b.role))
        or (b.role = 'parent' and private.parent_knows(b.school_id, b.user_id, a.user_id, a.role))))
$$;
create or replace function private.can_see_profile(p_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  with moi as (select (select auth.uid()) as id)
  select p_id = m.id
    or private.are_contacts(m.id, p_id)
    or private.is_direction(m.id)
    or exists (select 1 from public.conversation_members a join public.conversation_members b on b.conversation_id = a.conversation_id
      where a.user_id = m.id and b.user_id = p_id and not private.is_official_group(a.conversation_id))
    or exists (select 1 from public.user_blocks where blocker_id = m.id and blocked_id = p_id)
    or exists (select 1 from public.school_membership_requests r join public.school_memberships s on s.school_id = r.school_id
      where r.user_id = p_id and r.status = 'pending' and s.user_id = m.id and s.role = 'admin')
    or exists (select 1 from public.school_parent_links r join public.school_memberships s on s.school_id = r.school_id
      where r.parent_id = p_id and r.status = 'pending' and s.user_id = m.id and s.role = 'admin')
    or exists (select 1 from public.learning_exercise_submissions b join public.learning_exercises e on e.id = b.exercise_id
      where b.user_id = p_id and e.created_by = m.id)
  from moi m where m.id is not null
$$;

-- 5. Nouveaux contenus : le parent est prévenu pour la classe de son enfant ---------
create or replace function private.notify_school_item() returns trigger language plpgsql security definer
set search_path='' as $$
begin
  if new.published and (tg_op='INSERT' or not old.published) then
    insert into public.school_notifications(school_id,user_id,item_id)
      select new.school_id,m.user_id,new.id from public.school_memberships m
      where m.school_id=new.school_id and m.user_id<>new.created_by and private.school_active(new.school_id)
        and (new.class_id is null or exists(select 1 from public.school_enrollments e
          where e.school_id=new.school_id and e.class_id=new.class_id and e.user_id=m.user_id)
          or exists(select 1 from public.school_teacher_assignments a where a.school_id=new.school_id
            and a.class_id=new.class_id and a.user_id=m.user_id)
          or exists(select 1 from public.school_parent_links l join public.school_enrollments e
            on e.school_id=l.school_id and e.user_id=l.student_id
            where l.school_id=new.school_id and l.parent_id=m.user_id and l.status='accepted' and e.class_id=new.class_id)
          or m.role='admin')
      on conflict(school_id,user_id,item_id) do nothing;
  end if;
  return new;
end $$;

-- 6. Copie et effacement du compte d'un parent ------------------------------------
create or replace function public.colombe_export_my_data() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.require_user();
begin
  return jsonb_build_object('format', 'colombe-1', 'exporte_le', now(),
    'profil', (select to_jsonb(p) from public.profiles p where id = v),
    'email', (select email from auth.users where id = v),
    'reglages', (select to_jsonb(s) - 'user_id' from private.account_state s where user_id = v),
    'conversations', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'type', c.kind, 'titre', c.title, 'depuis', m.joined_at))
      from public.conversation_members m join public.conversations c on c.id = m.conversation_id where m.user_id = v), '[]'),
    'mes_messages', coalesce((select jsonb_agg(jsonb_build_object('conversation', conversation_id, 'texte', body, 'date', created_at) order by created_at)
      from public.messages where sender_id = v and deleted_at is null), '[]'),
    'ecoles', coalesce((select jsonb_agg(jsonb_build_object('ecole', s.name, 'role', m.role)) from public.school_memberships m
      join public.schools s on s.id = m.school_id where m.user_id = v), '[]'),
    'enfants_suivis', coalesce((select jsonb_agg(jsonb_build_object('ecole', s.name, 'enfant', l.child_name, 'lien', l.relation, 'etat', l.status, 'demande_le', l.created_at))
      from public.school_parent_links l join public.schools s on s.id = l.school_id where l.parent_id = v), '[]'),
    'devoirs', coalesce((select jsonb_agg(jsonb_build_object('titre', i.title, 'reponse', b.answer, 'rendu_le', b.submitted_at, 'note', b.score, 'commentaire', b.feedback))
      from public.school_submissions b join public.school_items i on i.id = b.item_id where b.student_id = v), '[]'),
    'presences', coalesce((select jsonb_agg(jsonb_build_object('jour', day, 'statut', status)) from public.school_attendance where student_id = v), '[]'),
    'personnes_bloquees', coalesce((select jsonb_agg(p.display_name) from public.user_blocks b join public.profiles p on p.id = b.blocked_id where b.blocker_id = v), '[]'));
end $$;

create or replace function private.forget_requests() returns trigger
language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  delete from private.contact_requests where requester_id = new.user_id or recipient_id = new.user_id;
  update public.messages set media = null where sender_id = new.user_id and media is not null;
  delete from public.school_parent_links where parent_id = new.user_id;
  for s in select school_id from public.school_memberships where user_id = new.user_id and role = 'parent' loop
    perform private.drop_parent_membership(s, new.user_id);
  end loop;
  return new;
end $$;

-- 7. Droits ------------------------------------------------------------------------
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('colombe_request_child','colombe_review_child','colombe_remove_child_link','colombe_justify_absence','colombe_sign_report') loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'private'::regnamespace
      and p.proname in ('parent_knows','drop_parent_membership','guard_justification','clear_report_signature') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;
