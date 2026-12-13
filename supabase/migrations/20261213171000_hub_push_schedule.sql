begin;
create function portal_private.dispatch_hub_push() returns void language plpgsql security definer set search_path='' as $$begin
 perform net.http_post(url:='https://inndqvdryjiupfzkzsdl.supabase.co/functions/v1/hub-notifications',headers:=jsonb_build_object('Content-Type','application/json','Authorization','Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImlubmRxdmRyeWppdXBmemt6c2RsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTIzOTM1NDQsImV4cCI6MjEwNzk2OTU0NH0.ZTAlu7y0Pi8JC0B3PZjUZ_J4eMMrbEy_XbpxH5onFos','x-hub-worker',(select worker_token::text from portal_private.hub_push_config)),body:='{}'::jsonb,timeout_milliseconds:=45000);
end;$$;
revoke all on function portal_private.dispatch_hub_push() from public,anon,authenticated,service_role;
select cron.schedule('nexora-hub-push','* * * * *',$$select portal_private.dispatch_hub_push();$$);
select portal_private.dispatch_hub_push();
commit;
