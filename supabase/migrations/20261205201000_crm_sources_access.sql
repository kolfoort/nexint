begin;
create unique index portal_crm_source_link_unique on public.portal_crm_items(deal_id,(data->>'source_type'),(data->>'source_id')) where kind='source_link';
create function public.crm_sources(p_company uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r text;
begin
 if not portal_private.crm_company_allowed(p_company) then raise exception 'Assigned company required';end if;select role into r from public.portal_staff where user_id=auth.uid() and active;
 return jsonb_build_object('agreements',case when portal_private.is_admin() or r in('legal','finance') then coalesce((select jsonb_agg(v) from (
 select jsonb_build_object('kind','spa','id',a.id,'reference',a.transaction_code,'status',a.status,'revision',a.revision,'url','spa-agreements.html?agreement='||a.id) v from public.spa_agreements a where a.company_id=p_company
 union all select jsonb_build_object('kind','fco','id',a.id,'reference',a.transaction_code,'status',a.status,'revision',a.revision,'url','fco-agreements.html?agreement='||a.id) from public.fco_agreements a where a.company_id=p_company
 union all select jsonb_build_object('kind','jv','id',a.id,'reference',a.transaction_code,'status',a.status,'revision',a.revision,'url','jv-agreements.html?agreement='||a.id) from public.jv_agreements a where a.company_id=p_company and (portal_private.is_admin() or r='legal')
 union all select jsonb_build_object('kind','commission','id',a.id,'reference',a.transaction_code,'status',a.status,'revision',a.revision,'url','commission-agreements.html?agreement='||a.id) from public.commission_agreements a join public.portal_company_members cm on cm.user_id=coalesce(a.client_user_id,a.recipient) where cm.company_id=p_company
 )q),'[]'::jsonb) else '[]'::jsonb end,
 'uploads',case when portal_private.is_admin() then coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'title',s.title,'status',s.status)) from public.portal_submissions s join public.portal_company_members cm on cm.user_id=s.user_id where cm.company_id=p_company),'[]'::jsonb) else '[]'::jsonb end);
end;$$;
create function public.crm_link_source(p_deal uuid,p_revision integer,p_type text,p_source uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare d public.portal_crm_items;rec jsonb;cid uuid;rid uuid;
begin
 if not portal_private.crm_internal() or not portal_private.is_admin() then raise exception 'Management with MFA required';end if;select * into d from public.portal_crm_items where id=p_deal and kind='deal' and not archived for update;if not found or d.revision<>p_revision then raise exception 'Deal changed; refresh';end if;
 if p_type='spa' then select company_id into cid from public.spa_agreements where id=p_source;
 elsif p_type='fco' then select company_id into cid from public.fco_agreements where id=p_source;
 elsif p_type='jv' then select company_id into cid from public.jv_agreements where id=p_source;
 elsif p_type='commission' then select cm.company_id into cid from public.commission_agreements a join public.portal_company_members cm on cm.user_id=coalesce(a.client_user_id,a.recipient) where a.id=p_source;
 else raise exception 'Unsupported canonical source';end if;
 if cid is null or cid<>d.company_id then raise exception 'Canonical agreement must belong to this company';end if;
 insert into public.portal_crm_items(kind,company_id,deal_id,data,created_by,updated_by) values('source_link',cid,d.id,jsonb_build_object('title',upper(p_type),'source_type',p_type,'source_id',p_source),auth.uid(),auth.uid()) on conflict(deal_id,(data->>'source_type'),(data->>'source_id')) where kind='source_link' do update set archived=false,revision=public.portal_crm_items.revision+1,updated_by=auth.uid(),updated_at=now() returning id into rid;
 insert into portal_private.crm_events(item_id,actor,event,details) values(rid,auth.uid(),'link_canonical_source',jsonb_build_object('deal',d.id,'kind',p_type,'source',p_source));return rid;
end;$$;
create function public.crm_set_deal_access(p_deal uuid,p_recipient uuid,p_active boolean,p_confirm boolean) returns void language plpgsql security definer set search_path='' as $$
declare d public.portal_crm_items;cid uuid;
begin
 if not portal_private.crm_internal() or not portal_private.is_admin() or p_confirm is distinct from true then raise exception 'Explicit Management confirmation with MFA required';end if;
 select * into d from public.portal_crm_items where id=p_deal and kind='deal' and not archived for update;if not found then raise exception 'Active deal required';end if;
 select cm.company_id into cid from public.portal_company_members cm join public.portal_members m on m.user_id=cm.user_id join public.portal_companies c on c.id=cm.company_id where cm.user_id=p_recipient and m.active and not m.is_admin and not m.is_staff and c.access_state='active';
 if p_active and (cid is null or cid not in(d.company_id,coalesce(nullif(d.data->>'seller_id','')::uuid,d.company_id),coalesce(nullif(d.data->>'broker_id','')::uuid,d.company_id))) then raise exception 'Recipient must be an active account of a deal party';end if;
 insert into public.portal_crm_deal_access(deal_id,recipient,active,granted_by) values(d.id,p_recipient,p_active,auth.uid()) on conflict(deal_id,recipient) do update set active=excluded.active,revision=public.portal_crm_deal_access.revision+1,granted_by=auth.uid(),updated_at=now();
 insert into portal_private.crm_events(item_id,actor,event,details) values(d.id,auth.uid(),case when p_active then 'grant_external_deal_summary' else 'revoke_external_deal_summary' end,jsonb_build_object('recipient',p_recipient));
end;$$;
create function public.crm_external_state() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not portal_private.is_active() or not portal_private.session_mfa_allowed() or exists(select 1 from public.portal_members where user_id=auth.uid() and (is_admin or is_staff)) then raise exception 'Active external account required';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'title',d.data->>'title','product',d.data->>'product','quantity',d.data->>'quantity','destination',d.data->>'destination','stage',d.data->>'stage','updated_at',d.updated_at)) from public.portal_crm_deal_access g join public.portal_crm_items d on d.id=g.deal_id join public.portal_company_members cm on cm.user_id=g.recipient join public.portal_companies c on c.id=cm.company_id
 where g.recipient=auth.uid() and g.active and d.kind='deal' and not d.archived and c.access_state='active' and cm.company_id in(d.company_id,coalesce(nullif(d.data->>'seller_id','')::uuid,d.company_id),coalesce(nullif(d.data->>'broker_id','')::uuid,d.company_id))),'[]'::jsonb);
end;$$;
revoke all on function public.crm_sources(uuid),public.crm_link_source(uuid,integer,text,uuid),public.crm_set_deal_access(uuid,uuid,boolean,boolean),public.crm_external_state() from public,anon,service_role;
grant execute on function public.crm_sources(uuid),public.crm_link_source(uuid,integer,text,uuid),public.crm_set_deal_access(uuid,uuid,boolean,boolean),public.crm_external_state() to authenticated;
commit;
