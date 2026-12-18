begin;
do $patch$
declare original text; revised text;
begin
 original := pg_get_functiondef('portal_private.hub_capture()'::regprocedure);
 revised := replace(original, 'b.address=new.mailbox and m.active and m.is_admin', 'b.address=new.mailbox and m.active and portal_private.inbox_actor_operates_mailbox(b.address,m.user_id)');
 if revised=original then raise exception 'Unexpected notification capture definition'; end if;
 execute revised;
 original := pg_get_functiondef('portal_private.hub_event_allowed(portal_private.hub_notifications)'::regprocedure);
 revised := replace(original, '(m.is_admin and b.owner_user_id=m.user_id)', '(b.owner_user_id=m.user_id and portal_private.inbox_actor_operates_mailbox(im.mailbox,m.user_id))');
 if revised=original then raise exception 'Unexpected notification access definition'; end if;
 execute revised;
end
$patch$;
commit;
