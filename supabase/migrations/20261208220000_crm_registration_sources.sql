begin;
-- Existing access requests remain canonical; this read-only projection grants no portal access.
create function public.crm_registration_sources() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not portal_private.crm_internal() or not portal_private.is_admin() then raise exception 'Administrator with MFA required';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'company_name',r.details->>'B_COMPANY','contact_name',r.details->>'B_REPRESENTATIVE','email',r.details->>'B_EMAIL','country',r.details->>'B_COUNTRY','status',r.status,'created_at',r.created_at,'reviewed_at',r.reviewed_at) order by r.created_at desc) from public.portal_access_requests r),'[]'::jsonb);
end$$;
revoke all on function public.crm_registration_sources() from public,anon,service_role;
grant execute on function public.crm_registration_sources() to authenticated;
NOTIFY pgrst,'reload schema';
commit;
