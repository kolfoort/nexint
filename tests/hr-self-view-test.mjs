import assert from 'node:assert/strict';
import {JSDOM} from 'jsdom';
import {renderHRSelf} from '../hr-self-view.js';
import {downloadHRDocument} from '../hr-download.js';
const uuid='25b87cc3-6a72-468d-8266-0b578ac9f1c0',user='own';
const state={employees:[{name:'<script>Person</script>'}],records:[{id:'e',kind:'expense',created_by:user,data:{title:'Receipt <img src=x>',date:'2026-12-05',amount_cents:321,currency:'EUR',receipt_reference:uuid,status:'pending'}},{id:'l',kind:'leave',created_by:user,data:{title:'Holiday',starts_on:'2027-01-20',ends_on:'2027-01-21',leave_type:'holiday',status:'pending'}}]};
const personal={documents:[{id:uuid,title:'Receipt',kind:'receipt',created_at:'2026-12-05T20:00:00+00:00'}],records:[{kind:'shift',status:'draft',starts_at:'2099-01-15T08:00:00+00:00',ends_at:'2099-01-15T12:00:00+00:00',data:{title:'Future shift'}},{kind:'checklist',status:'draft',data:{title:'Onboarding'}}]};
const render=tab=>new JSDOM(renderHRSelf({state,personal,member:{user_id:user},tab,locale:'en',text:k=>k})).window.document;
for(const tab of ['overview','leave','expense','schedule','documents']){const d=render(tab);assert.equal(d.querySelectorAll('nav a').length,5);assert.equal(d.querySelector('[aria-current]').hash,'#hr/self/'+tab);assert.equal(d.querySelectorAll('script,img').length,0);assert.ok(!d.body.textContent.includes(uuid));assert.ok(!d.body.textContent.includes('T08:00:00'));assert.equal(d.querySelectorAll('[data-op=approve]').length,0);}
assert.equal(render('expense').querySelectorAll('[data-op=download]').length,1);assert.equal(render('documents').querySelectorAll('[data-op=download]').length,1);assert.ok(!render('leave').body.textContent.includes('Future shift'));assert.ok(!render('schedule').body.textContent.includes('Onboarding'));assert.ok(render('expense').body.textContent.includes('€3.21'));
let clicked=0,removed=0,appended=0;const anchor={click(){clicked++},remove(){removed++}},page={createElement:()=>anchor,body:{append(){appended++}}};let bucket,path;
const db={storage:{from:b=>{bucket=b;return{download:async p=>{path=p;return{data:new Blob(['x'])}}}}}};
await downloadHRDocument(db,{storage_path:'own/private.png',title:'Receipt/test'},{document:page,createURL:()=> 'blob:private',revokeURL(){}});assert.equal(bucket,'nexora-hr');assert.equal(path,'own/private.png');assert.equal(anchor.href,'blob:private');assert.equal(anchor.download,'Receipt-test.png');assert.equal(clicked,1);assert.equal(removed,1);assert.equal(appended,1);
await assert.rejects(downloadHRDocument({storage:{from:()=>({download:async()=>({error:Error('denied')})})}},{storage_path:'other/private.png',title:'Other'},{document:page,createURL(){throw Error('must not create link')},revokeURL(){}}),/denied/);assert.equal(clicked,1);
console.log('PASS: isolated HR tabs, localized dates/cents, no UUID leakage or self-approval, escaped names, one authenticated private download and denied-access handling.');
