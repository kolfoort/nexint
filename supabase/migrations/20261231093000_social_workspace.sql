begin;
create table portal_private.social_posts(
 id uuid primary key default gen_random_uuid(), created_by uuid not null references public.portal_members(user_id),
 channel text not null check(channel in('instagram','linkedin')),caption text not null,
 image_url text not null default '',rights_confirmed boolean not null default false,
 planned_at timestamptz,status text not null default 'draft' check(status in('draft','planned','publishing','published','uncertain')),
 revision integer not null default 1,provider_id text,permalink text,lease uuid,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now(),published_at timestamptz
);
alter table portal_private.social_posts enable row level security;
revoke all on portal_private.social_posts from public,anon,authenticated,service_role;
create function portal_private.social_allowed() returns boolean language sql stable security definer set search_path='' as $$
 select portal_private.is_active() and portal_private.session_mfa_allowed() and exists(select 1 from public.portal_members where user_id=auth.uid() and active and is_admin)
$$;
create function public.social_posts() returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.social_allowed() then raise exception 'Management access required';end if;
 return coalesce((select jsonb_agg(to_jsonb(p)-'lease' order by p.updated_at desc) from (select * from portal_private.social_posts order by updated_at desc limit 200)p),'[]');
end;$$;
create function public.social_save(p_id uuid,p_revision integer,p_post jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; ch text:=p_post->>'channel'; cap text:=btrim(p_post->>'caption'); image text:=coalesce(p_post->>'image_url',''); planned timestamptz:=nullif(p_post->>'planned_at','')::timestamptz;begin
 if not portal_private.social_allowed() then raise exception 'Management access required';end if;
 if ch not in('instagram','linkedin') or ch is null or cap is null or length(cap)<1 or length(cap)>(case when ch='instagram' then 2200 else 3000 end) or (ch='instagram' and image='') then raise exception 'Invalid post';end if;
 if image<>'' and image !~ '^https://nexint\.eu/assets/[A-Za-z0-9_./%-]+\.[jJ][pP][eE]?[gG]$' then raise exception 'Nexora JPEG required';end if;
 if p_id is null then
 insert into portal_private.social_posts(created_by,channel,caption,image_url,rights_confirmed,planned_at,status) values(auth.uid(),ch,cap,image,coalesce((p_post->>'rights_confirmed')::boolean,false),planned,case when planned is null then 'draft' else 'planned' end) returning id into result;
 else
 update portal_private.social_posts set channel=ch,caption=cap,image_url=image,rights_confirmed=coalesce((p_post->>'rights_confirmed')::boolean,false),planned_at=planned,status=case when planned is null then 'draft' else 'planned' end,revision=revision+1,updated_at=now()
 where id=p_id and revision=p_revision and status in('draft','planned') returning id into result;
 if result is null then raise exception 'Post changed or publication locked';end if;
 end if;return result;
end;$$;
create function public.social_claim(p_id uuid,p_revision integer) returns jsonb language plpgsql security definer set search_path='' as $$declare p portal_private.social_posts;begin
 if not portal_private.social_allowed() then raise exception 'Management access required';end if;
 update portal_private.social_posts set status='publishing',lease=gen_random_uuid(),updated_at=now() where id=p_id and revision=p_revision and status in('draft','planned') and rights_confirmed and (planned_at is null or planned_at<=now()) returning * into p;
 if p.id is null then raise exception 'Post unavailable, not approved or not due';end if;return to_jsonb(p);
end;$$;
create function public.social_finish(p_id uuid,p_lease uuid,p_provider_id text,p_permalink text) returns void language plpgsql security definer set search_path='' as $$begin
 if p_provider_id is not null and length(p_provider_id)>200 then raise exception 'Invalid receipt';end if;
 update portal_private.social_posts set status=case when p_provider_id is null then 'uncertain' else 'published' end,provider_id=p_provider_id,permalink=p_permalink,published_at=case when p_provider_id is not null then now() else null end,lease=null,updated_at=now() where id=p_id and lease=p_lease and status='publishing';
 if not found then raise exception 'Stale publication lease';end if;
end;$$;
revoke all on function portal_private.social_allowed() from public,anon,authenticated,service_role;
revoke all on function public.social_posts(),public.social_save(uuid,integer,jsonb),public.social_claim(uuid,integer),public.social_finish(uuid,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.social_posts(),public.social_save(uuid,integer,jsonb),public.social_claim(uuid,integer) to authenticated;
grant execute on function public.social_finish(uuid,uuid,text,text) to service_role;
commit;
