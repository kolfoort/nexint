begin;
alter table public.portal_inbox_messages add column reply_persona text not null default 'nexa' check(reply_persona in('nexa','emma'));

create function public.inbox_set_reply_persona(p_id uuid,p_revision integer,p_persona text) returns integer
language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;result integer;
begin
 if not portal_private.inbox_allowed(p_id) then raise exception 'Inbox record not accessible';end if;
 if p_persona is null or p_persona not in('nexa','emma') then raise exception 'Choose Emma or NEXA';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.mailbox<>'info@nexint.eu' then raise exception 'Reply identity is only available for the Nexora shared inbox';end if;
 if m.revision<>p_revision or m.status in('sending','sent','closed','delivery_uncertain') then raise exception 'Reply changed or delivery locked; refresh';end if;
 if m.reply_persona=p_persona then return m.revision;end if;
 update public.portal_inbox_messages set reply_persona=p_persona,revision=revision+1,updated_at=now() where id=p_id returning revision into result;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_id,auth.uid(),'reply_identity_changed',jsonb_build_object('from',m.reply_persona,'to',p_persona,'revision',result));
 return result;
end;$$;
revoke all on function public.inbox_set_reply_persona(uuid,integer,text) from public,anon,authenticated,service_role;
grant execute on function public.inbox_set_reply_persona(uuid,integer,text) to authenticated;

-- Preserve the exact live approval implementation, including its access checks,
-- optimized signature, attachments, delivery state and audit digest. Bind the
-- selected identity into the payload BEFORE that payload is hashed and queued.
do $migration$
declare definition text;patched text;marker text:='insert into public.portal_inbox_outbox';
begin
 definition:=pg_get_functiondef('public.inbox_approve_send(uuid,integer,boolean)'::regprocedure);
 if strpos(definition,'exact_reply_approved')=0 or strpos(definition,'sha256(convert_to(content::text')=0 or (length(definition)-length(replace(definition,marker,'')))/length(marker)<>1 or strpos(definition,'reply_persona')>0 then raise exception 'Unexpected approval implementation; migration cancelled';end if;
 patched:=regexp_replace(definition,'''template_version''[[:space:]]*,[[:space:]]*[0-9]+','''template_version'',9');
 if patched=definition then raise exception 'Approval template marker unavailable; migration cancelled';end if;
 patched:=replace(patched,marker,'if m.mailbox=''info@nexint.eu'' then content:=content||jsonb_build_object(''reply_persona'',m.reply_persona);end if; '||marker);
 execute patched;
end;$migration$;
commit;
