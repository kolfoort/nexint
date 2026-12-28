begin;
-- Change the render version before the existing approval digest is calculated.
-- Existing frozen approvals, authentication, recipients and attachments are unchanged.
do $migration$
declare definition text;patched text;
begin
 definition:=pg_get_functiondef('public.inbox_approve_send(uuid,integer,boolean)'::regprocedure);
 if strpos(definition,'exact_reply_approved')=0 or strpos(definition,'sha256(convert_to(content::text')=0 or strpos(definition,'reply_persona')=0 then raise exception 'Unexpected approval implementation; migration cancelled';end if;
 patched:=regexp_replace(definition,'''template_version''[[:space:]]*,[[:space:]]*11','''template_version'',12');
 if patched=definition then raise exception 'Expected version 11 marker unavailable; migration cancelled';end if;
 execute patched;
end;$migration$;
commit;
