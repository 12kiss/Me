-- Le journal technique de l'horloge (une ligne par minute) garde une semaine. Aucune donnée des personnes n'y est.
do $$ begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then return; end if;
  perform cron.schedule('colombe-journal', '27 2 * * *', $c$delete from cron.job_run_details where end_time < now() - interval '7 days'$c$);
end $$;
