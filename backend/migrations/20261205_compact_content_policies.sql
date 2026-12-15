-- Keep one permissive policy per table/action while separating reading from
-- teacher mutations. This avoids redundant RLS evaluation on common queries.
drop policy if exists "members read published learning resources" on public.learning_resources;
drop policy if exists "teachers read all learning resources" on public.learning_resources;
drop policy if exists "teachers manage learning resources" on public.learning_resources;
create policy "members and teachers read learning resources"
  on public.learning_resources for select to authenticated
  using (published or private.has_colombe_role(array['teacher', 'admin']));
create policy "teachers create learning resources"
  on public.learning_resources for insert to authenticated
  with check (
    private.has_colombe_role(array['teacher', 'admin'])
    and (created_by is null or created_by = (select auth.uid()))
  );
create policy "teachers update learning resources"
  on public.learning_resources for update to authenticated
  using (private.has_colombe_role(array['teacher', 'admin']))
  with check (
    private.has_colombe_role(array['teacher', 'admin'])
    and (created_by is null or created_by = (select auth.uid()))
  );
create policy "teachers delete learning resources"
  on public.learning_resources for delete to authenticated
  using (private.has_colombe_role(array['teacher', 'admin']));

drop policy if exists "members read published learning exercises" on public.learning_exercises;
drop policy if exists "teachers manage learning exercises" on public.learning_exercises;
create policy "members and teachers read learning exercises"
  on public.learning_exercises for select to authenticated
  using (published or private.has_colombe_role(array['teacher', 'admin']));
create policy "teachers create learning exercises"
  on public.learning_exercises for insert to authenticated
  with check (
    private.has_colombe_role(array['teacher', 'admin'])
    and (created_by is null or created_by = (select auth.uid()))
  );
create policy "teachers update learning exercises"
  on public.learning_exercises for update to authenticated
  using (private.has_colombe_role(array['teacher', 'admin']))
  with check (
    private.has_colombe_role(array['teacher', 'admin'])
    and (created_by is null or created_by = (select auth.uid()))
  );
create policy "teachers delete learning exercises"
  on public.learning_exercises for delete to authenticated
  using (private.has_colombe_role(array['teacher', 'admin']));

drop policy if exists "members create own agenda events" on public.school_events;
drop policy if exists "members update own agenda events" on public.school_events;
drop policy if exists "members delete own agenda events" on public.school_events;
drop policy if exists "teachers publish shared agenda events" on public.school_events;
create policy "members and teachers create agenda events"
  on public.school_events for insert to authenticated
  with check (
    (not is_shared and user_id = (select auth.uid()))
    or (
      is_shared
      and private.has_colombe_role(array['teacher', 'admin'])
      and (created_by is null or created_by = (select auth.uid()))
    )
  );
create policy "members and teachers update agenda events"
  on public.school_events for update to authenticated
  using (
    (not is_shared and user_id = (select auth.uid()))
    or (is_shared and private.has_colombe_role(array['teacher', 'admin']))
  )
  with check (
    (not is_shared and user_id = (select auth.uid()))
    or (
      is_shared
      and private.has_colombe_role(array['teacher', 'admin'])
      and (created_by is null or created_by = (select auth.uid()))
    )
  );
create policy "members and teachers delete agenda events"
  on public.school_events for delete to authenticated
  using (
    (not is_shared and user_id = (select auth.uid()))
    or (is_shared and private.has_colombe_role(array['teacher', 'admin']))
  );
