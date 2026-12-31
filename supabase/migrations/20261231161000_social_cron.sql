begin;
do $$begin
 if to_regclass('cron.job') is null or to_regnamespace('net') is null then raise exception 'pg_cron and pg_net must be enabled first';end if;
 if not exists(select 1 from cron.job where jobname='nexora-social-publish') then perform cron.schedule('nexora-social-publish','* * * * *','select portal_private.social_tick()');end if;
end;$$;
commit;
select jobname,active,schedule from cron.job where jobname='nexora-social-publish';
