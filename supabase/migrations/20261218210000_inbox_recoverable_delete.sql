begin;
create table portal_private.inbox_deleted_items(id uuid primary key default gen_random_uuid(),message_id uuid not null references public.portal_inbox_messages(id),mailbox text not null,kind text not null check(kind in('mail','draft','sent')),sent_id uuid,item_key text not null unique,source jsonb not null,state text not null check(state in('moving','trashed','restoring','active','uncertain')),token uuid not null default gen_random_uuid(),trash_uid bigint,trash_validity text,trash_folder text,updated_at timestamptz not null default now());
alter table portal_private.inbox_deleted_items enable row level security;
revoke all on portal_private.inbox_deleted_items from public,anon,authenticated,service_role;
create function public.inbox_trash_prepare(p_id uuid,p_sent_id uuid default null,p_draft boolean default false) returns jsonb language plpgsql security definer set search_path='' as $$declare m public.portal_inbox_messages;v portal_private.inbox_deleted_items;s jsonb;k text;key text;begin
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if m.id is null or not portal_private.inbox_mailbox_owner(m.mailbox) then raise exception 'Mailbox owner required';end if;
 if m.status in('sending','delivery_uncertain') or exists(select 1 from public.portal_inbox_outbox where message_id=m.id and state in('queued','sending')) then raise exception 'Sending must finish or be cancelled first';end if;
 k:=case when p_sent_id is not null then 'sent' when p_draft and m.personal_draft_saved_at is not null and m.status in('draft','awaiting_approval') then 'draft' else 'mail' end;
 key:=k||':'||coalesce(p_sent_id,p_id)::text;
 select * into v from portal_private.inbox_deleted_items where item_key=key for update;
 if v.id is not null and v.state='trashed' then return to_jsonb(v)||jsonb_build_object('done',true);end if;
 if v.id is not null and v.state<>'active' then raise exception 'Previous mailbox move needs checking';end if;
 if k='draft' then s:=jsonb_build_object('mailbox',m.mailbox);else s:=public.inbox_original_source(p_id,p_sent_id);if s is null then raise exception 'Original mailbox source unavailable';end if;end if;
 insert into portal_private.inbox_deleted_items(message_id,mailbox,kind,sent_id,item_key,source,state) values(p_id,m.mailbox,k,p_sent_id,key,s,case when k='draft' then 'trashed' else 'moving' end)
 on conflict(item_key) do update set source=excluded.source,state=excluded.state,token=gen_random_uuid(),updated_at=now() returning * into v;
 return to_jsonb(v)||jsonb_build_object('done',k='draft');
end;$$;
create function public.inbox_trash_items(p_mailbox text) returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.inbox_mailbox_owner(p_mailbox) then raise exception 'Mailbox owner required';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('entry_id',d.id,'kind',d.kind,'uid',d.trash_uid,'uid_validity',d.trash_validity,'state',d.state,'message',jsonb_build_object('id','draft-trash:'||d.id,'portal_id',m.id,'entry_id',d.id,'status','trash','subject',coalesce(m.draft_subject,m.subject),'sender',m.draft_to,'sender_name',m.draft_to,'body',m.draft_body,'received_at',d.updated_at,'flags',jsonb_build_array('deleted_draft')))) from portal_private.inbox_deleted_items d join public.portal_inbox_messages m on m.id=d.message_id where d.mailbox=p_mailbox and d.state='trashed'),'[]'::jsonb);
end;$$;
create function public.inbox_trash_restore_prepare(p_mailbox text,p_entry uuid) returns jsonb language plpgsql security definer set search_path='' as $$declare v portal_private.inbox_deleted_items;begin
 if not portal_private.inbox_mailbox_owner(p_mailbox) then raise exception 'Mailbox owner required';end if;
 select * into v from portal_private.inbox_deleted_items where id=p_entry and mailbox=p_mailbox for update;
 if v.id is null or v.state<>'trashed' then raise exception 'Deleted item unavailable';end if;
 update portal_private.inbox_deleted_items set state=case when kind='draft' then 'active' else 'restoring' end,token=gen_random_uuid(),updated_at=now() where id=v.id returning * into v;
 return to_jsonb(v)||jsonb_build_object('done',v.kind='draft');
end;$$;
create function public.inbox_trash_finish(p_entry uuid,p_token uuid,p_result jsonb,p_restore boolean default false) returns void language plpgsql security definer set search_path='' as $$declare v portal_private.inbox_deleted_items;begin
 select * into v from portal_private.inbox_deleted_items where id=p_entry and token=p_token and state=case when p_restore then 'restoring' else 'moving' end for update;
 if v.id is null then raise exception 'Move no longer current';end if;
 if coalesce(p_result->>'outcome','')<>'moved' then update portal_private.inbox_deleted_items set state=case when p_result->>'outcome'='not_moved' then case when p_restore then 'trashed' else 'active' end else 'uncertain' end,updated_at=now() where id=v.id;return;end if;
 if coalesce(p_result->>'uid','')!~'^[1-9][0-9]*$' or coalesce(p_result->>'validity','')!~'^[0-9]+$' then raise exception 'Move coordinates missing';end if;
 update portal_private.inbox_deleted_items set state=case when p_restore then 'active' else 'trashed' end,trash_uid=case when p_restore then trash_uid else (p_result->>'uid')::bigint end,trash_validity=case when p_restore then trash_validity else p_result->>'validity' end,trash_folder=case when p_restore then trash_folder else p_result->>'folder' end,updated_at=now() where id=v.id;
 if v.kind='mail' then
 if p_restore then update public.portal_inbox_messages set imap_uid=(p_result->>'uid')::bigint,uid_validity=p_result->>'validity',in_server_inbox=true,presence_checked_at=now() where id=v.message_id;
 else update public.portal_inbox_messages set in_server_inbox=false,presence_checked_at=now() where id=v.message_id;end if;
 elsif p_restore and v.kind='sent' then
 update portal_private.inbox_deleted_items set source=source||jsonb_build_object('imap_uid',(p_result->>'uid')::bigint,'uid_validity',p_result->>'validity','folder',p_result->>'folder') where id=v.id;
 update public.portal_inbox_sent_uids set imap_uid=(p_result->>'uid')::bigint,uid_validity=p_result->>'validity' where snapshot_id=v.sent_id and mailbox=v.mailbox and folder=v.source->>'folder' and uid_validity=v.source->>'uid_validity' and imap_uid=(v.source->>'imap_uid')::bigint;
 end if;
 if not p_restore then update portal_private.hub_notifications set read_at=coalesce(read_at,now()) where kind='mail' and source_id=v.message_id and mailbox=v.mailbox;end if;
end;$$;
-- Prevent editing/sending a removed draft through another open tab.
create function portal_private.inbox_deleted_draft_guard() returns trigger language plpgsql security definer set search_path='' as $$begin
 if exists(select 1 from portal_private.inbox_deleted_items d where d.message_id=new.id and d.kind='draft' and d.state<>'active') then raise exception 'Restore the deleted draft first';end if;return new;end;$$;
create trigger inbox_deleted_draft_guard before update of draft_body,draft_to,draft_subject,status on public.portal_inbox_messages for each row execute function portal_private.inbox_deleted_draft_guard();
do $$declare s text;r text;begin
 s:=pg_get_functiondef('public.inbox_search(text,text,text,integer,timestamptz,timestamptz,boolean)'::regprocedure);
 r:=replace(s,'select entries.sent_at,entries.payload','select entries.id,entries.sent_at,entries.payload');
 r:=replace(r,'''sent_at'',sent.sent_at','''sent_item_id'',sent.id,''sent_at'',sent.sent_at');
 r:=replace(r,'where m.mailbox=p_mailbox and (own or m.assigned_to=auth.uid())','where m.mailbox=p_mailbox and not exists(select 1 from portal_private.inbox_deleted_items del where del.message_id=m.id and del.state<>''active'' and ((p_filter=''sent'' and del.kind=''sent'' and del.sent_id=sent.id) or (p_filter=''drafts'' and del.kind=''draft'') or (p_filter not in(''sent'',''drafts'') and del.kind in(''mail'',''draft'')))) and (own or m.assigned_to=auth.uid())');
 if r=s or strpos(r,'sent_item_id')=0 or strpos(r,'del.state')=0 then raise exception 'Unexpected search source';end if;execute r;
end$$;
revoke all on function public.inbox_trash_prepare(uuid,uuid,boolean),public.inbox_trash_items(text),public.inbox_trash_restore_prepare(text,uuid),public.inbox_trash_finish(uuid,uuid,jsonb,boolean) from public,anon,authenticated,service_role;
grant execute on function public.inbox_trash_prepare(uuid,uuid,boolean),public.inbox_trash_items(text),public.inbox_trash_restore_prepare(text,uuid) to authenticated;
grant execute on function public.inbox_trash_finish(uuid,uuid,jsonb,boolean) to service_role;
commit;
