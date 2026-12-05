-- Carry visible original CC into a reply once; retain explicit later recipient edits.
alter table public.portal_inbox_messages add column cc_initialized boolean not null default false;
create or replace function public.inbox_save_reply(p_id uuid,p_revision integer,p_to text,p_cc text[],p_bcc text[],p_subject text,p_body text,p_language text,p_assigned uuid default null) returns integer language plpgsql security definer set search_path='' as $$declare cc text[];bcc text[];rev integer;begin
 if not portal_private.inbox_allowed(p_id) then raise exception 'Inbox record not accessible';end if;
 cc:=array(select x from unnest(portal_private.inbox_addresses(p_cc)) x where x<>lower(p_to) and x<>'info@nexint.eu');
 bcc:=array(select x from unnest(portal_private.inbox_addresses(p_bcc)) x where x<>lower(p_to) and x<>'info@nexint.eu' and not x=any(cc));
 if cardinality(cc)+cardinality(bcc)+1>50 then raise exception 'Maximum 50 recipients';end if;
 rev:=public.inbox_save_draft(p_id,p_revision,p_to,p_subject,p_body,p_language,p_assigned);
 update public.portal_inbox_messages set draft_cc=cc,draft_bcc=bcc,cc_initialized=true where id=p_id;
 return rev;
end;$$;
create or replace function public.inbox_store_recipients(p_id uuid,p_to text[],p_cc text[]) returns void language plpgsql security definer set search_path='' as $$declare m public.portal_inbox_messages;cc text[];begin
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.recipients_imported then return;end if;
 cc:=array(select x from unnest(portal_private.inbox_addresses(p_cc)) x where x<>'info@nexint.eu' and x<>lower(coalesce(m.draft_to,m.reply_to,m.sender)));
 update public.portal_inbox_messages set received_to=portal_private.inbox_addresses(p_to),received_cc=portal_private.inbox_addresses(p_cc),recipients_imported=true,
 draft_cc=case when not m.cc_initialized and m.status in('new','draft','awaiting_approval') then cc else m.draft_cc end,
 revision=m.revision+case when not m.cc_initialized and m.status in('new','draft','awaiting_approval') and m.draft_cc is distinct from cc then 1 else 0 end,
 cc_initialized=true where id=p_id;
end;$$;
-- Existing unsent replies receive original visible CC; sent/approved deliveries stay immutable.
do $$declare m public.portal_inbox_messages;cc text[];begin
 for m in select * from public.portal_inbox_messages where recipients_imported and not cc_initialized and status in('new','draft','awaiting_approval') for update loop
  cc:=case when cardinality(m.draft_cc)>0 then m.draft_cc else array(select x from unnest(m.received_cc) x where x<>'info@nexint.eu' and x<>lower(coalesce(m.draft_to,m.reply_to,m.sender))) end;
  update public.portal_inbox_messages set draft_cc=cc,cc_initialized=true,revision=revision+case when draft_cc is distinct from cc then 1 else 0 end where id=m.id;
 end loop;
end$$;
