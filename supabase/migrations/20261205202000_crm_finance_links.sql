begin;
create or replace function public.crm_sources(p_company uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r text;
begin
 if not portal_private.crm_company_allowed(p_company) then raise exception 'Assigned company required';end if;select role into r from public.portal_staff where user_id=auth.uid() and active;
 return jsonb_build_object('agreements',case when portal_private.is_admin() or r in('legal','finance') then coalesce((select jsonb_agg(v) from (
 select jsonb_build_object('kind','spa','id',a.id,'reference',a.transaction_code,'status',a.status,'revision',a.revision,'url','spa-agreements.html?agreement='||a.id) v from public.spa_agreements a where a.company_id=p_company
 union all select jsonb_build_object('kind','fco','id',a.id,'reference',a.transaction_code,'status',a.status,'revision',a.revision,'url','fco-agreements.html?agreement='||a.id) from public.fco_agreements a where a.company_id=p_company
 union all select jsonb_build_object('kind','jv','id',a.id,'reference',a.transaction_code,'status',a.status,'revision',a.revision,'url','jv-agreements.html?agreement='||a.id) from public.jv_agreements a where a.company_id=p_company and (portal_private.is_admin() or r='legal')
 union all select jsonb_build_object('kind','commission','id',a.id,'reference',a.transaction_code,'status',a.status,'revision',a.revision,'url','commission-agreements.html?agreement='||a.id) from public.commission_agreements a join public.portal_company_members cm on cm.user_id=coalesce(a.client_user_id,a.recipient) where cm.company_id=p_company
 )q),'[]'::jsonb) else '[]'::jsonb end,
 'finance',case when portal_private.is_admin() or r='finance' then coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'kind',f.kind,'reference',f.data->>'reference','currency',f.data->>'currency','total',f.total,'archived',f.archived,'revision',f.revision)) from public.portal_finance_concepts f join public.portal_company_members cm on cm.user_id=f.recipient where cm.company_id=p_company and not f.archived),'[]'::jsonb) else '[]'::jsonb end,
 'uploads',case when portal_private.is_admin() then coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'title',s.title,'status',s.status)) from public.portal_submissions s join public.portal_company_members cm on cm.user_id=s.user_id where cm.company_id=p_company),'[]'::jsonb) else '[]'::jsonb end);
end;$$;
create or replace function public.crm_link_source(p_deal uuid,p_revision integer,p_type text,p_source uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare d public.portal_crm_items;rec jsonb;cid uuid;rid uuid;
begin
 if not portal_private.crm_internal() or not portal_private.is_admin() then raise exception 'Management with MFA required';end if;select * into d from public.portal_crm_items where id=p_deal and kind='deal' and not archived for update;if not found or d.revision<>p_revision then raise exception 'Deal changed; refresh';end if;
 if p_type='spa' then select company_id into cid from public.spa_agreements where id=p_source;
 elsif p_type='fco' then select company_id into cid from public.fco_agreements where id=p_source;
 elsif p_type='jv' then select company_id into cid from public.jv_agreements where id=p_source;
 elsif p_type='commission' then select cm.company_id into cid from public.commission_agreements a join public.portal_company_members cm on cm.user_id=coalesce(a.client_user_id,a.recipient) where a.id=p_source;
 elsif p_type='finance' then select cm.company_id into cid from public.portal_finance_concepts f join public.portal_company_members cm on cm.user_id=f.recipient where f.id=p_source and not f.archived;
 else raise exception 'Unsupported canonical source';end if;
 if cid is null or cid<>d.company_id then raise exception 'Canonical agreement must belong to this company';end if;
 insert into public.portal_crm_items(kind,company_id,deal_id,data,created_by,updated_by) values('source_link',cid,d.id,jsonb_build_object('title',upper(p_type),'source_type',p_type,'source_id',p_source),auth.uid(),auth.uid()) on conflict(deal_id,(data->>'source_type'),(data->>'source_id')) where kind='source_link' do update set archived=false,revision=public.portal_crm_items.revision+1,updated_by=auth.uid(),updated_at=now() returning id into rid;
 insert into portal_private.crm_events(item_id,actor,event,details) values(rid,auth.uid(),'link_canonical_source',jsonb_build_object('deal',d.id,'kind',p_type,'source',p_source));return rid;
end;$$;
commit;
