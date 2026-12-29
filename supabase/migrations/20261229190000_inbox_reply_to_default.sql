-- Default new AI replies to stored Reply-To; leave existing drafts and approved mail untouched.
begin;
do $migration$
declare definition text; updated text;
begin
 select pg_get_functiondef('public.inbox_finish_ai(uuid,uuid,integer,jsonb)'::regprocedure) into definition;
 if strpos(definition,'draft_to=sender,')=0 then raise exception 'Unexpected inbox_finish_ai definition'; end if;
 updated:=replace(definition,'draft_to=sender,',
   'draft_to=coalesce(nullif(btrim(reply_to),''''),sender),');
 execute updated;
end;
$migration$;
commit;
