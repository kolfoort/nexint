import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {JSDOM} from 'jsdom';
import {agreementSources,statusLabels,needsAction,agreementRow,selectView} from '../workspace-model.js';
const html=await fs.readFile(new URL('../workspace.html',import.meta.url),'utf8');
const original=await fs.readFile(new URL('../workspace.js',import.meta.url),'utf8');
const source=original.replace(/^import .*;\n/gm,'').replace("await import('https://esm.sh/@supabase/supabase-js@2.102.0')","({createClient:()=>fixtureDb})").replace('start().catch(', 'return start().catch(');
for(const admin of [true,false]){
 const dom=new JSDOM(html,{url:'https://nexint.eu/workspace.html',runScripts:'outside-only'});
 const rows={commission_agreements:[{id:'com1',status:'awaiting_client',revision:1,transaction_code:'COM-1',data:{title:'Assigned commission'},created_at:'2026-12-01'}],spa_agreements:[{id:'spa1',status:'awaiting_approval',revision:1,transaction_code:'SPA-1',data:{title:'<script>unsafe</script>'},created_at:'2026-12-02'}],jv_agreements:[],fco_agreements:[],portal_mcnda_versions:[],portal_mcnda_assignments:[{id:'nda1',status:'assigned',user_id:'buyer',assigned_at:'2026-12-01'}],portal_quote_requests:[],portal_submissions:[]};
 const member={user_id:'me',email:'me@example.invalid',active:true,is_admin:admin};
 const db={auth:{getUser:async()=>({data:{user:{id:'me'}}}),signOut:async()=>({data:{}}),onAuthStateChange:()=>{}},rpc:async()=>({data:true}),from(table){const query={select:()=>query,eq:()=>query,single:async()=>({data:member}),order:()=>query,range:async()=>({data:rows[table]||[]})};return query}};
 Object.assign(dom.window,{fixtureDb:db,config:{url:'https://example.supabase.co',publishableKey:'public'},ensurePortalSecurity:async()=>true,initializeAccountLanguage:async()=>{},agreementSources,statusLabels,needsAction,agreementRow,selectView,mountEscrow:async()=>{}});
 const invoke=dom.window.eval('(async function(){'+source+'})');await invoke();
 assert.equal(dom.window.document.getElementById('identity').textContent,'me@example.invalid');
 assert.equal(dom.window.document.querySelectorAll('nav a').length,admin?9:7);
 assert.equal(dom.window.document.getElementById('status').textContent,'');
 assert.equal(dom.window.document.querySelectorAll('script').length,1);
 const names=[...dom.window.document.querySelectorAll('nav a')].map(a=>a.textContent);
 assert.equal(names.includes('Beheer'),admin);assert.equal(names.includes('Relaties'),admin);
 dom.window.location.hash='#agreements';dom.window.dispatchEvent(new dom.window.Event('hashchange'));
 assert.match(dom.window.document.getElementById('view').textContent,/Afspraken & ondertekening/);
 assert.ok(dom.window.document.getElementById('view').textContent.includes('<script>unsafe</script>'));
 assert.equal(dom.window.document.querySelectorAll('script').length,1);
 assert.equal(dom.window.document.querySelectorAll('a[href="spa-agreements.html?agreement=spa1"]').length,1);
 dom.window.close();
}
console.log('PASS: real workspace renderer loads backend rows, handles both account roles, links existing signing procedures and escapes user content. Database permissions are separately tested.');
