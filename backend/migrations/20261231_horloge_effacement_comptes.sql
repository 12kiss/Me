-- Accord de David, 29 décembre 2026 : chaque nuit à 3 h 47 (Bunia), les comptes supprimés depuis plus de 30 jours sont effacés.
do $$ begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then return; end if;
  perform cron.schedule('colombe-purge', '47 1 * * *', $c$select private.call_task('colombe-purge-comptes')$c$);
end $$;
