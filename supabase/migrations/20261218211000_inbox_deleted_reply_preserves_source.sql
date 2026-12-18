begin;
do $$declare s text;r text;begin
s:=pg_get_functiondef('public.inbox_search(text,text,text,integer,timestamptz,timestamptz,boolean)'::regprocedure);
r:=replace(s,'and del.kind in(''mail'',''draft''))','and (del.kind=''mail'' or (del.kind=''draft'' and ''outgoing_draft''=any(m.flags))))');
if r=s then raise exception 'Unexpected trash filter';end if;execute r;
s:=pg_get_functiondef('public.inbox_message(uuid)'::regprocedure);
r:=replace(s,'to_jsonb(m)-''ai_lease''','(to_jsonb(m)-''ai_lease'')||jsonb_build_object(''draft_deleted'',exists(select 1 from portal_private.inbox_deleted_items d where d.message_id=m.id and d.kind=''draft'' and d.state<>''active''))');
if r=s then raise exception 'Unexpected message detail';end if;execute r;
end$$;
commit;
