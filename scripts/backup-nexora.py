#!/usr/bin/env python3
"""Read-only full database + Storage backup, encrypted locally with AES-256-GCM and an operator-supplied password.
Requires pg_dump, Node.js, PGHOST/PGDATABASE/PGUSER/PGPASSWORD, SUPABASE_URL,
SUPABASE_SERVICE_ROLE_KEY and NEXORA_BACKUP_PASSWORD (14+ characters). Credentials are never command arguments.
Run only from a trusted administration host. A backup does not prove a full restore.
"""
import argparse, datetime, hashlib, json, os, pathlib, shutil, subprocess, tarfile, tempfile, urllib.parse, urllib.request

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--output',required=True);args=p.parse_args()
 required=['PGHOST','PGDATABASE','PGUSER','PGPASSWORD','SUPABASE_URL','SUPABASE_SERVICE_ROLE_KEY','NEXORA_BACKUP_PASSWORD']
 missing=[k for k in required if not os.environ.get(k)]
 if missing:raise SystemExit('Missing configuration: '+', '.join(missing))
 for tool in ['pg_dump','node']:
  if not shutil.which(tool):raise SystemExit('Required executable: '+tool)
 base=os.environ['SUPABASE_URL'].rstrip('/')
 if base!='https://inndqvdryjiupfzkzsdl.supabase.co':raise SystemExit('Expected Nexora project URL')
 out=pathlib.Path(args.output).expanduser().resolve()
 if out.exists():raise SystemExit('Output already exists; choose a new backup name')
 out.parent.mkdir(parents=True,exist_ok=True)
 key=os.environ['SUPABASE_SERVICE_ROLE_KEY']
 def request(path,payload=None):
  data=None if payload is None else json.dumps(payload).encode()
  req=urllib.request.Request(base+'/storage/v1/'+path,data=data,headers={'apikey':key,'Authorization':'Bearer '+key,'Content-Type':'application/json'})
  with urllib.request.urlopen(req,timeout=120) as r:return r.read()
 def files(bucket,prefix=''):
  offset=0
  while True:
   rows=json.loads(request('object/list/'+urllib.parse.quote(bucket,safe=''),{'prefix':prefix,'limit':1000,'offset':offset,'sortBy':{'column':'name','order':'asc'}}))
   for row in rows:
    name=prefix+row['name']
    if row.get('id') is None:yield from files(bucket,name+'/')
    else:yield name
   if len(rows)<1000:return
   offset+=len(rows)
 with tempfile.TemporaryDirectory(prefix='nexora-backup-') as tmp:
  root=pathlib.Path(tmp);os.chmod(root,0o700)
  env=dict(os.environ);env.setdefault('PGSSLMODE','require')
  with open(root/'database.dump','wb') as f:
   result=subprocess.run(['pg_dump','--format=custom','--no-owner','--no-acl'],env=env,stdout=f,stderr=subprocess.PIPE)
  if result.returncode:raise SystemExit('Database export failed; no backup produced. Check database access locally.')
  manifest={'format':'nexora-backup-v1','created_at':datetime.datetime.now(datetime.timezone.utc).isoformat(),'project':'inndqvdryjiupfzkzsdl','database_sha256':hashlib.sha256((root/'database.dump').read_bytes()).hexdigest(),'files':[],'scope':'Database and Storage object bytes. Server environment secrets and provider configuration must be retained separately.'}
  buckets=json.loads(request('bucket'))
  for bucket in buckets:
   for name in files(bucket['id']):
    relative=pathlib.PurePosixPath(bucket['id'])/name
    if relative.is_absolute() or '..' in relative.parts:raise SystemExit('Unsafe object path')
    data=request('object/authenticated/'+urllib.parse.quote(bucket['id'],safe='')+'/'+urllib.parse.quote(name,safe='/'))
    target=root/'storage'/relative;target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(data)
    manifest['files'].append({'bucket':bucket['id'],'path':name,'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest()})
  (root/'manifest.json').write_text(json.dumps(manifest,indent=2))
  with tarfile.open(root/'bundle.tar','w') as archive:
   for item in ['database.dump','manifest.json','storage']:
    if (root/item).exists():archive.add(root/item,arcname=item)
  result=subprocess.run(['node',str(pathlib.Path(__file__).with_name('backup-crypto.mjs')),'encrypt',str(root/'bundle.tar'),str(out)],env=os.environ,stderr=subprocess.PIPE)
  if result.returncode:
   out.unlink(missing_ok=True);raise SystemExit('Encryption failed; no backup retained')
  os.chmod(out,0o600)
  print('Encrypted backup written. Verify by decrypting on an isolated administration host and restoring into an isolated Supabase instance; never restore over production for a test.')
if __name__=='__main__':main()
