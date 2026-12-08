-- Only future approvals use the new layout; frozen approved messages keep their version.
do $migration$
declare definition text;
begin
 select pg_get_functiondef('public.inbox_approve_send(uuid,integer,boolean)'::regprocedure) into definition;
 if position('''template_version'',8' in definition)>0 then return; end if;
 if position('''template_version'',7' in definition)=0 then raise exception 'Unexpected inbox template version'; end if;
 execute replace(definition,'''template_version'',7','''template_version'',8');
end
$migration$;
