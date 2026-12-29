-- Resume only recoverable drafts which have not been moved to Deleted.
begin;
do $migration$
declare definition text; needle text := 'and child.parent_id=p_source and child.status'; replacement text;
begin
 select pg_get_functiondef('public.inbox_compose(text,text,text,text,uuid,boolean)'::regprocedure) into definition;
 if (length(definition)-length(replace(definition,needle,'')))/length(needle)<>2 then
  raise exception 'Unexpected reply resume definition';
 end if;
 replacement := $replacement$and child.parent_id=p_source and not exists(select 1 from portal_private.inbox_deleted_items deleted where deleted.message_id=child.id and deleted.kind='draft' and deleted.state<>'active') and child.status$replacement$;
 execute replace(definition,needle,replacement);
end;
$migration$;
commit;
