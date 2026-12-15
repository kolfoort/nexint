-- Extend lead/contact payloads while retaining the existing access checks,
-- revision checks, audit, and canonical dossier links.
do $migration$
declare definition text;
begin
 select pg_get_functiondef('public.crm_save(uuid,integer,text,uuid,uuid,jsonb,uuid)'::regprocedure) into definition;
 if position('''phones''' in definition)=0 then
  if position('when ''lead'' then array[''title''' in definition)=0 then raise exception 'Unexpected crm_save definition';end if;
  definition:=replace(definition,'when ''lead'' then array[''title''','when ''lead'' then array[''phones'',''emails'',''function'',''title''');
  definition:=replace(definition,'when ''contact'' then array[''title''','when ''contact'' then array[''phones'',''emails'',''title''');
  execute definition;
 end if;
end $migration$;
