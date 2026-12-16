-- Preserve the deployed function and existing mailbox/MFA checks; patch only presentation queries.
do $migration$
declare definition text; old text; replacement text;
begin
 definition:=pg_get_functiondef('public.inbox_search(text,text,text,integer,timestamptz,timestamptz,boolean)'::regprocedure);
 old:=$old$jsonb_build_object('followup',to_jsonb(d),$old$;replacement:=$new$jsonb_build_object('sent_at',sent.sent_at,'sent_to',sent.payload->>'to','sent_subject',sent.payload->>'subject','followup',to_jsonb(d),$new$;
 if (length(definition)-length(replace(definition,old,'')))/length(old)<>1 then raise exception 'Inbox search patch mismatch';end if;
 definition:=replace(definition,old,replacement);
 old:=$old$row,m.received_at at$old$;replacement:=$new$row,case when p_filter='sent' then coalesce(sent.sent_at,m.received_at) else m.received_at end at$new$;
 if (length(definition)-length(replace(definition,old,'')))/length(old)<>1 then raise exception 'Inbox search patch mismatch';end if;
 definition:=replace(definition,old,replacement);
 old:=$old$from public.portal_inbox_messages m left join public.portal_inbox_desk d on d.message_id=m.id$old$;replacement:=$new$from public.portal_inbox_messages m left join public.portal_inbox_desk d on d.message_id=m.id left join lateral (select j.sent_at,j.payload from public.portal_inbox_outbox j where j.message_id=m.id and j.state='sent' order by j.sent_at desc,j.id desc limit 1) sent on true$new$;
 if (length(definition)-length(replace(definition,old,'')))/length(old)<>1 then raise exception 'Inbox search patch mismatch';end if;
 definition:=replace(definition,old,replacement);
 old:=$old$p_filter in('all','sent','done')$old$;replacement:=$new$p_filter in('all','sent','done','drafts')$new$;
 if (length(definition)-length(replace(definition,old,'')))/length(old)<>1 then raise exception 'Inbox search patch mismatch';end if;
 definition:=replace(definition,old,replacement);
 old:=$old$m.received_at>=p_since$old$;replacement:=$new$(case when p_filter='sent' then coalesce(sent.sent_at,m.received_at) else m.received_at end)>=p_since$new$;
 if (length(definition)-length(replace(definition,old,'')))/length(old)<>1 then raise exception 'Inbox search patch mismatch';end if;
 definition:=replace(definition,old,replacement);
 old:=$old$m.received_at<p_until$old$;replacement:=$new$(case when p_filter='sent' then coalesce(sent.sent_at,m.received_at) else m.received_at end)<p_until$new$;
 if (length(definition)-length(replace(definition,old,'')))/length(old)<>1 then raise exception 'Inbox search patch mismatch';end if;
 definition:=replace(definition,old,replacement);
 old:=$old$case p_filter when 'all' then true$old$;replacement:=$new$case p_filter when 'drafts' then m.status in('draft','awaiting_approval') when 'all' then true$new$;
 if (length(definition)-length(replace(definition,old,'')))/length(old)<>1 then raise exception 'Inbox search patch mismatch';end if;
 definition:=replace(definition,old,replacement);
 old:=$old$order by m.received_at desc limit 51$old$;replacement:=$new$order by case when p_filter='sent' then coalesce(sent.sent_at,m.received_at) else m.received_at end desc,m.id desc limit 51$new$;
 if (length(definition)-length(replace(definition,old,'')))/length(old)<>1 then raise exception 'Inbox search patch mismatch';end if;
 definition:=replace(definition,old,replacement);
 execute definition;
end $migration$;
