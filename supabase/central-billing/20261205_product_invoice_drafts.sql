-- Apply to the EXISTING shared VIP/Kolfoort billing project, not Nexora's dossier database.
begin;
create table public.admin_billing_external_sources(source text primary key,owner uuid not null,invoice_id integer not null,created_at timestamptz not null default now());
alter table public.admin_billing_external_sources enable row level security;
revoke all on public.admin_billing_external_sources from public,anon,authenticated,service_role;
create function public.billing_product_draft(p_revision integer,p_source text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare w public.admin_billing_workspaces;d jsonb;cfg jsonb;cl jsonb;sn jsonb;r jsonb;item jsonb;rows jsonb:='[]';cid integer;id integer;rev integer;existing public.admin_billing_external_sources;q numeric;rate numeric;subtotal bigint:=0;vat bigint;tax numeric;fx numeric;cur text;mode text;lang text;kind text;issue date;due date;
begin
 if auth.uid() is null or not portal_private.session_mfa_allowed() or not portal_private.is_admin() then raise exception 'Active administration administrator with MFA required';end if;
 if p_source is null or p_source !~ '^(nexint|manual):[0-9a-f-]{36}$' or jsonb_typeof(p_payload) is distinct from 'object' or length(p_payload::text)>100000 then raise exception 'Invalid source or invoice payload';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_source,0));
 select * into w from public.admin_billing_workspaces where owner=auth.uid() for update;if not found then raise exception 'Open central administration first';end if;d:=w.data;
 select * into existing from public.admin_billing_external_sources where source=p_source;
 if found then
 if existing.owner<>auth.uid() then raise exception 'This source has already been imported into the central administration';end if;
 if exists(select 1 from jsonb_array_elements(d->'invoices') z where (z->>'id')::integer=existing.invoice_id) then return jsonb_build_object('invoice_id',existing.invoice_id,'revision',w.revision,'existing',true);end if;
 raise exception 'The earlier draft for this source was removed; review the central administration before recreating';end if;
 if w.revision is distinct from p_revision then raise exception 'Administration changed; refresh first';end if;
 cid:=(p_payload->>'client_id')::integer;cl:=portal_private.billing_item(d->'clients',cid);cfg:=d->'settings';
 cur:=p_payload->>'currency';mode:=p_payload->>'tax_mode';lang:=p_payload->>'language';kind:=p_payload->>'kind';
 if coalesce(cur,'') not in ('EUR','USD') or coalesce(mode,'') not in ('21','9','0','reverse','exempt') or coalesce(lang,'') not in ('nl','en','de') or coalesce(kind,'') not in ('sale','commission') then raise exception 'Select currency, tax treatment, invoice language and invoice type';end if;
 if coalesce(length(trim(cl->>'name')),0)=0 or coalesce(length(trim(cl->>'address')),0)=0 or coalesce(length(trim(cl->>'country')),0)=0 then raise exception 'Complete the central customer record first';end if;
 if mode in ('0','reverse','exempt') and coalesce(length(trim(p_payload->>'tax_note')),0)=0 then raise exception 'Tax explanation required';end if;
 if mode='reverse' and coalesce(length(trim(cl->>'vat')),0)=0 then raise exception 'Customer VAT number required';end if;
 if coalesce(p_payload->>'issue_date','') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(p_payload->>'due_date','') !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'Invoice date and due date required';end if;
 issue:=(p_payload->>'issue_date')::date;due:=(p_payload->>'due_date')::date;if due<issue then raise exception 'Due date before invoice date';end if;
 if jsonb_typeof(p_payload->'lines') is distinct from 'array' or jsonb_array_length(p_payload->'lines') not between 1 and 50 then raise exception 'Add 1 to 50 lines';end if;
 for item in select value from jsonb_array_elements(p_payload->'lines') loop
 if coalesce(item->>'quantity','') !~ '^\d{1,10}(\.\d{1,6})?$' or coalesce(item->>'rate','') !~ '^\d{1,10}(\.\d{1,4})?$' or coalesce(length(trim(item->>'description')),0) not between 1 and 500 or coalesce(length(trim(item->>'unit')),0) not between 1 and 20 then raise exception 'Invalid invoice line';end if;
 q:=(item->>'quantity')::numeric;rate:=(item->>'rate')::numeric;if q<=0 or rate<0 or q*rate>1000000000000 then raise exception 'Line amount outside range';end if;
 subtotal:=subtotal+round(q*rate*100)::bigint;rows:=rows||jsonb_build_array(jsonb_build_object('line_kind','product','description',trim(item->>'description'),'quantity',q::text,'unit',trim(item->>'unit'),'unit_rate',rate::text,'total_cents',round(q*rate*100)::bigint,'work_date',issue,'minutes',0,'rate_cents',0));end loop;
 if subtotal<=0 or subtotal>100000000000000 then raise exception 'Invoice total outside range';end if;
 tax:=case when mode in ('21','9','0') then mode::numeric else 0 end;vat:=round(subtotal*tax/100)::bigint;
 if cur='USD' and vat>0 then if coalesce(p_payload->>'fx_rate','') !~ '^\d+(\.\d{1,8})?$' then raise exception 'Provide USD to EUR tax exchange rate';end if;fx:=(p_payload->>'fx_rate')::numeric;if fx<=0 or fx>100 or coalesce(length(trim(p_payload->>'fx_source')),0)=0 then raise exception 'Provide exchange rate source and date';end if;end if;
 sn:=jsonb_build_object('language',lang,'issuer',cfg,'client',cl,'lines',rows,'issue_date',issue,'due_date',due,'currency',cur,'reference',left(coalesce(p_payload->>'reference',''),180),'tax_mode',mode,'tax_rate',tax::text,'tax_note',left(coalesce(p_payload->>'tax_note',''),1000),'subtotal_cents',subtotal,'vat_cents',vat,'total_cents',subtotal+vat,'vat_eur_cents',case when cur='EUR' then vat else coalesce(round(vat*fx)::bigint,0) end,'fx_rate',coalesce(fx::text,''),'fx_source',left(coalesce(p_payload->>'fx_source',''),500),'note',left(coalesce(p_payload->>'note',''),2000),'invoice_kind',kind);
 id:=coalesce((d->'next_ids'->>'invoice')::integer,0)+1;d:=jsonb_set(d,'{next_ids,invoice}',to_jsonb(id));r:=jsonb_build_object('id',id,'number','CONCEPT-'||id,'status','draft','currency',cur,'client_id',cid,'snapshot',sn,'created_at',now(),'doc_type','invoice','external_source',p_source);
 d:=jsonb_set(d,'{invoices}',d->'invoices'||jsonb_build_array(r));update public.admin_billing_workspaces set data=d,revision=revision+1,updated_at=now() where owner=auth.uid() returning revision into rev;
 insert into public.admin_billing_external_sources(source,owner,invoice_id) values(p_source,auth.uid(),id);insert into public.admin_billing_events(owner,action,entity_id,revision) values(auth.uid(),'product_invoice_draft',id,rev);
 -- No number is allocated here. Existing billing_action('prepare_issue') remains the only counter.
 return jsonb_build_object('invoice_id',id,'revision',rev,'existing',false);
end;$$;
revoke all on function public.billing_product_draft(integer,text,jsonb) from public,anon,service_role;
grant execute on function public.billing_product_draft(integer,text,jsonb) to authenticated;
commit;
