import json,base64,re,hashlib,os,argparse
from pathlib import Path
ap=argparse.ArgumentParser();ap.add_argument('snapshot');ap.add_argument('output');ap.add_argument('--source-owner',required=True);ap.add_argument('--target-owner',required=True);a=ap.parse_args();b=json.loads(Path(a.snapshot).read_text());out=Path(a.output);out.mkdir(parents=True,exist_ok=True)
source=a.source_owner;target=a.target_owner;mapping={source:target}
assert b['version']==1 and b['project']=='lwhsrxxagevisfeihxcy'
assert set(o['owner'] for o in b['owners'])==set(mapping),'Unexpected owner: explicit mapping review required'
assert all(hashlib.sha256(base64.b64decode(r['pdf_base64'])).hexdigest()==r['pdf_sha256'] for r in b['data']['admin_billing_pdfs'])
qi=lambda s:'"'+s.replace('"','""')+'"'
ql=lambda s:"'"+s.replace("'","''")+"'"
sql=['begin;','create schema billing_private;']
for table in sorted(b['data']):
 cols=[]
 for c in [c for c in b['columns'] if c['table']==table]:
  x=qi(c['name'])+' '+c['type']
  if c['identity']:x+=' generated '+('always' if c['identity']=='a' else 'by default')+' as identity'
  elif c['default']:x+=' default '+c['default']
  if c['notnull']:x+=' not null'
  cols.append(x)
 sql+=['create table public.'+qi(table)+'('+','.join(cols)+');','alter table public.'+qi(table)+' enable row level security;','revoke all on public.'+qi(table)+' from public,anon,authenticated,service_role;']
for c in b['constraints']:sql.append('alter table public.'+qi(c['table'])+' add constraint '+qi(c['name'])+' '+c['definition']+';')
formatter="""create function billing_private.format_invoice_number(p_registration text,p_year integer,p_number integer) returns text language sql stable security definer set search_path='' as $$
 select 'LCE-'||p_year::text||'-'||lpad(p_number::text,greatest(3,length(p_number::text),coalesce((select max(length(split_part(i->>'number','-',3))) from public.admin_billing_workspaces w cross join lateral jsonb_array_elements(w.data->'invoices') i where i->'snapshot'->'issuer'->>'kvk'=p_registration and i->>'number' ~ ('^LCE-'||p_year::text||'-[0-9]+$')),3)),'0');
$$;
revoke all on function billing_private.format_invoice_number(text,integer,integer) from public,anon,authenticated,service_role;"""
sql.append(formatter);patched_number=False
for f in b['functions']:
 d=f['definition'];name=f['name'];schema=f['schema']
 d=d.replace('portal_private.mfa_implementation_','billing_private.legacy_')
 for helper in ['billing_money','billing_item','billing_replace']:d=d.replace('portal_private.'+helper,'billing_private.'+helper)
 pattern="number:='LCE-'||key||'-'||lpad(num::text,4,'0');"
 if pattern in d:d=d.replace(pattern,"number:=billing_private.format_invoice_number(sn->'issuer'->>'kvk',yr,num);");patched_number=True
 if schema=='public':
  # The existing Nexora MFA policy is authoritative; no imported auth or TOTP material.
  m=re.search(r'(AS \$[^$]*\$)([\s\S]*)',d,re.I);assert m
  body=m.group(2);match=re.search(r'\bbegin\b',body,re.I);assert match
  pos=m.start(2)+match.end();d=d[:pos]+"\n if auth.uid() is null or not portal_private.session_mfa_allowed() or not portal_private.is_admin() then raise exception 'Active Nexora administrator with MFA required';end if;\n"+d[pos:]
 else:schema='billing_private';name=name.replace('mfa_implementation_','legacy_')
 sql.append(d+';');sig=schema+'.'+name+'('+f['arguments']+')';sql.append('revoke all on function '+sig+' from public,anon,authenticated,service_role;')
 if schema=='public':sql.append('grant execute on function '+sig+' to authenticated;')
assert patched_number,'Number allocator changed: manual review required'
cmd={'r':'select','a':'insert','w':'update','d':'delete','*':'all'}
for p in b['policies']:
 roles=p['roles'] or ['public'];statement='create policy '+qi(p['name'])+' on public.'+qi(p['table'])+' as '+('permissive' if p['permissive'] else 'restrictive')+' for '+cmd[p['command']]+' to '+','.join(qi(r) for r in roles)
 if p['using']:statement+=' using ('+p['using']+')'
 if p['check']:statement+=' with check ('+p['check']+')'
 sql.append(statement+';')
for g in b['grants']:sql.append('grant '+g['privilege']+' on public.'+qi(g['table'])+' to '+qi(g['role'])+';')
sql+=['commit;'];schema='\n'.join(sql);(out/'schema.sql').write_text(schema)
# Data is private and is never part of a public source release.
rows={}
for table,records in b['data'].items():
 rows[table]=[]
 for r in records:
  r=dict(r)
  if 'owner' in r:assert r['owner'] in mapping;r['owner']=mapping[r['owner']]
  rows[table].append(r)
encoded=base64.b64encode(json.dumps(rows,ensure_ascii=False,separators=(',',':')).encode()).decode()
importsql=['begin;',"do $$begin if not exists(select 1 from public.portal_members m where user_id='"+target+"' and active and is_admin and exists(select 1 from auth.mfa_factors f where f.user_id=m.user_id and f.status='verified')) then raise exception 'Expected active target administrator with MFA missing';end if;end;$$;", "do $import$declare bundle jsonb:=convert_from(decode('"+encoded+"','base64'),'UTF8')::jsonb;begin"]
for table in sorted(rows):
 importsql.append("if exists(select 1 from public."+qi(table)+") then raise exception 'Target must be empty: "+table+"';end if;")
 importsql.append('insert into public.'+qi(table)+" overriding system value select * from jsonb_populate_recordset(null::public."+qi(table)+",bundle->'"+table+"');")
for c in b['columns']:
 if c['identity']:importsql.append("perform setval(pg_get_serial_sequence('public."+c['table']+"','"+c['name']+"'),greatest(coalesce((select max("+qi(c['name'])+") from public."+qi(c['table'])+"),1),1),exists(select 1 from public."+qi(c['table'])+"));")
importsql+=['end;$import$;','commit;'];(out/'import-private.sql').write_text('\n'.join(importsql));os.chmod(out/'import-private.sql',0o600)
manifest={'source_snapshot_name':Path(a.snapshot).name,'source_project':b['project'],'owner_map':mapping,'row_counts':{k:len(v) for k,v in rows.items()},'pdf_hashes':sorted(r['pdf_sha256'] for r in rows['admin_billing_pdfs']),'counter_rows':rows['admin_billing_counters'],'schema_sha256':hashlib.sha256(schema.encode()).hexdigest(),'data_sha256':hashlib.sha256(json.dumps(rows,sort_keys=True).encode()).hexdigest()};(out/'manifest-private.json').write_text(json.dumps(manifest,indent=2));os.chmod(out/'manifest-private.json',0o600)
print(json.dumps({'row_counts':manifest['row_counts'],'schema_bytes':len(schema),'private_import_bytes':(out/'import-private.sql').stat().st_size,'pdf_integrity':'verified'}))
