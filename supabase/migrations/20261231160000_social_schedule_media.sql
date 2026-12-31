begin;
alter table portal_private.social_posts drop constraint social_posts_status_check;
alter table portal_private.social_posts add constraint social_posts_status_check check(status in('draft','planned','scheduled','publishing','published','uncertain'));
alter table portal_private.social_posts add column approved_by uuid references public.portal_members(user_id),add column approved_at timestamptz;
create unique index social_one_slot on portal_private.social_posts(channel,planned_at) where status='scheduled';
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('nexora-social-media','nexora-social-media',false,4194304,array['image/jpeg']) on conflict(id) do nothing;
create or replace function public.social_save(p_id uuid,p_revision integer,p_post jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; ch text:=p_post->>'channel'; cap text:=btrim(p_post->>'caption'); image text:=coalesce(p_post->>'image_url',''); planned timestamptz:=nullif(p_post->>'planned_at','')::timestamptz;begin
 if not portal_private.social_allowed() then raise exception 'Management access required';end if;
 if ch not in('instagram','linkedin') or ch is null or cap is null or length(cap)<1 or length(cap)>(case when ch='instagram' then 2200 else 3000 end) or (ch='instagram' and image='') then raise exception 'Invalid post';end if;
 if image<>'' and image !~ '^https://nexint\.eu/assets/[A-Za-z0-9_./%-]+\.[jJ][pP][eE]?[gG]$' and image !~ '^nexora-media:[a-f0-9-]{36}$' then raise exception 'Nexora JPEG required';end if;
 if image like 'nexora-media:%' and not exists(select 1 from storage.objects where bucket_id='nexora-social-media' and name=substring(image from 14)||'.jpg') then raise exception 'Image unavailable';end if;
 if p_id is null then insert into portal_private.social_posts(created_by,channel,caption,image_url,rights_confirmed,planned_at,status) values(auth.uid(),ch,cap,image,coalesce((p_post->>'rights_confirmed')::boolean,false),planned,case when planned is null then 'draft' else 'planned' end) returning id into result;
 else update portal_private.social_posts set channel=ch,caption=cap,image_url=image,rights_confirmed=coalesce((p_post->>'rights_confirmed')::boolean,false),planned_at=planned,status=case when planned is null then 'draft' else 'planned' end,revision=revision+1,approved_by=null,approved_at=null,updated_at=now() where id=p_id and revision=p_revision and status in('draft','planned') returning id into result;
 if result is null then raise exception 'Post changed or publication locked';end if;end if;return result;
end;$$;
create function public.social_schedule(p_id uuid,p_revision integer) returns void language plpgsql security definer set search_path='' as $$begin
 if not portal_private.social_allowed() then raise exception 'Management access required';end if;
 update portal_private.social_posts set status='scheduled',approved_by=auth.uid(),approved_at=now(),revision=revision+1,updated_at=now() where id=p_id and revision=p_revision and status in('draft','planned') and rights_confirmed and planned_at>now()+interval '1 minute' and planned_at<now()+interval '90 days';
 if not found then raise exception 'Save the post and choose a future time within 90 days';end if;
end;$$;
create function public.social_unschedule(p_id uuid,p_revision integer) returns void language plpgsql security definer set search_path='' as $$begin
 if not portal_private.social_allowed() then raise exception 'Management access required';end if;
 update portal_private.social_posts set status='planned',approved_by=null,approved_at=null,revision=revision+1,updated_at=now() where id=p_id and revision=p_revision and status='scheduled';
 if not found then raise exception 'Publication has started or post changed';end if;
end;$$;
create table portal_private.social_tickets(ticket uuid primary key default gen_random_uuid(),post_id uuid not null unique references portal_private.social_posts(id),expires_at timestamptz not null default now()+interval '2 minutes');
alter table portal_private.social_tickets enable row level security;
revoke all on portal_private.social_tickets from public,anon,authenticated,service_role;
create function public.social_worker_claim(p_ticket uuid) returns jsonb language plpgsql security definer set search_path='' as $$declare target uuid;p portal_private.social_posts;begin
 delete from portal_private.social_tickets where ticket=p_ticket and expires_at>now() returning post_id into target;
 if target is null then raise exception 'Invalid worker ticket';end if;
 update portal_private.social_posts s set status='publishing',lease=gen_random_uuid(),updated_at=now() where s.id=target and s.status='scheduled' and s.rights_confirmed and s.approved_at is not null and s.planned_at<=now() and exists(select 1 from public.portal_members m where m.user_id=s.approved_by and m.active and m.is_admin) returning s.* into p;
 if p.id is null then raise exception 'Post not approved or not due';end if;return to_jsonb(p);
end;$$;
create function portal_private.social_tick() returns void language plpgsql security definer set search_path='' as $$declare item record;begin
 update portal_private.social_posts set status='uncertain',lease=null,updated_at=now() where status='publishing' and updated_at<now()-interval '10 minutes';
 delete from portal_private.social_tickets where expires_at<now();
 for item in insert into portal_private.social_tickets(post_id) select s.id from portal_private.social_posts s where s.status='scheduled' and s.planned_at<=now() and s.approved_at is not null and s.rights_confirmed and exists(select 1 from public.portal_members m where m.user_id=s.approved_by and m.active and m.is_admin) order by s.planned_at limit 3 on conflict(post_id) do nothing returning ticket
 loop perform net.http_post(url:='https://inndqvdryjiupfzkzsdl.supabase.co/functions/v1/social-publish',headers:='{"Content-Type":"application/json"}'::jsonb,body:=jsonb_build_object('action','worker','ticket',item.ticket),timeout_milliseconds:=60000);end loop;
end;$$;
revoke all on function public.social_schedule(uuid,integer),public.social_unschedule(uuid,integer),public.social_worker_claim(uuid),portal_private.social_tick() from public,anon,authenticated,service_role;
grant execute on function public.social_schedule(uuid,integer),public.social_unschedule(uuid,integer) to authenticated;
grant execute on function public.social_worker_claim(uuid) to service_role;
commit;
begin;
create function public.social_scheduler_status() returns boolean language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.social_allowed() then raise exception 'Management access required';end if;
 return exists(select 1 from cron.job where jobname='nexora-social-publish' and active);
end;$$;
revoke all on function public.social_scheduler_status() from public,anon,authenticated,service_role;
grant execute on function public.social_scheduler_status() to authenticated;
commit;
