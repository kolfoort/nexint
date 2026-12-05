begin;
create or replace function public.billing_hours_state() returns jsonb language plpgsql security definer set search_path='' as $$
declare d jsonb;
begin
 if auth.uid() is null or not portal_private.session_mfa_allowed() or not portal_private.is_admin() then raise exception 'Active Nexora administrator with MFA required';end if;
 d:=public.billing_state();
 return jsonb_build_object('revision',d->'revision','today',d->'today','mode','live','settings',jsonb_build_object('name',d->'settings'->>'name'),'clients',coalesce((select jsonb_agg(jsonb_build_object('id',x->'id','name',x->>'name'))from jsonb_array_elements(d->'clients')x),'[]'::jsonb),'projects',d->'projects','entries',d->'entries','timer',d->'timer','invoices',coalesce((select jsonb_agg(jsonb_build_object('id',x->'id','number',x->>'number','status',x->>'status'))from jsonb_array_elements(d->'invoices')x),'[]'::jsonb),'events','[]'::jsonb);
end;$$;
create or replace function public.billing_hours_action(p_action text,p_revision integer,p_payload jsonb default '{}') returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not portal_private.session_mfa_allowed() or not portal_private.is_admin() then raise exception 'Active Nexora administrator with MFA required';end if;
 if coalesce(p_action,'') not in ('entry','delete_entry','timer_start','timer_stop','timer_cancel') then raise exception 'Deze app is uitsluitend voor urenregistratie. Facturatie beheer je in Nexora.';end if;
 perform public.billing_action(p_action,p_revision,p_payload);
 return public.billing_hours_state();
end;$$;
revoke all on function public.billing_hours_state(),public.billing_hours_action(text,integer,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.billing_hours_state(),public.billing_hours_action(text,integer,jsonb) to authenticated;
commit;
