-- Only expose a short excerpt to the same already-authorised reader, using the existing search permission checks.
do $migration$ declare definition text;old text:=$old$jsonb_build_object('sent_at',sent.sent_at,$old$;replacement text:=$new$jsonb_build_object('draft_excerpt',case when p_filter='drafts' then left(m.draft_body,180) else null end,'sent_at',sent.sent_at,$new$;begin
 definition:=pg_get_functiondef('public.inbox_search(text,text,text,integer,timestamptz,timestamptz,boolean)'::regprocedure);
 if (length(definition)-length(replace(definition,old,'')))/length(old)<>1 then raise exception 'Draft excerpt patch mismatch';end if;
 execute replace(definition,old,replacement);
end $migration$;
