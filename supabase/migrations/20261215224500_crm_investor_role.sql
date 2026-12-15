-- Add investor as a company role without changing access or revision checks.
do $migration$
declare definition text;
begin
 select pg_get_functiondef('public.crm_save(uuid,integer,text,uuid,uuid,jsonb,uuid)'::regprocedure) into definition;
 if position('''introducer'',''investor''' in definition)=0 then
  if position('''client'',''supplier'',''broker'',''introducer''' in definition)=0 then raise exception 'Unexpected company role validation';end if;
  definition:=replace(definition,'''client'',''supplier'',''broker'',''introducer''','''client'',''supplier'',''broker'',''introducer'',''investor''');
  definition:=replace(definition,'jsonb_array_length(normalized->''roles'')>4','jsonb_array_length(normalized->''roles'')>5');
  execute definition;
 end if;
end $migration$;
