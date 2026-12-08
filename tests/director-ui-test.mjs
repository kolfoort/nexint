import assert from 'node:assert/strict';
import {JSDOM} from 'jsdom';
import {mountStaffManagement} from '../staff-workspace.js';
import {accountRoleLabel} from '../staff-role-labels.js';
const dom=new JSDOM('<html lang="nl"><body><div id="root"></div></body></html>',{url:'https://hub.nexint.eu/workspace.html#management/staff'});
Object.assign(globalThis,{document:dom.window.document,FormData:dom.window.FormData,Event:dom.window.Event});
let sends=0;globalThis.fetch=async()=>{sends++;throw Error('Network disabled')};
const data={staff:[],accounts:[],assignments:[],invitations:[],reviews:[],leadership:[{name:'Fixture CEO',email:'ceo@example.invalid',title:'CEO',intended_role:'management',actual_role:'management',account_exists:true,active:true},{name:'<img src=x onerror=alert(1)>',email:'director-fixture@nexint.eu',title:'CFO',intended_role:'director',account_exists:false,active:false}]};
await mountStaffManagement(document.getElementById('root'),{db:{rpc:async()=>({data})},member:{is_admin:true,user_id:'owner'},notice:()=>{}});
assert.match(document.body.textContent,/Directie & toegangsrechten/);assert.match(document.body.textContent,/CEO · Admin/);assert.match(document.body.textContent,/CFO · Director/);assert.match(document.body.textContent,/Gepland · nog geen portaalaccount/);assert.equal(document.querySelectorAll('img').length,0);
const prepare=[...document.querySelectorAll('button')].find(b=>b.textContent==='Uitnodiging voorbereiden');prepare.click();
const form=document.querySelector('[data-staff-invitation]');assert.equal(form.elements.namedItem('email').value,'director-fixture@nexint.eu');assert.equal(form.elements.namedItem('role').value,'director');assert.equal(form.querySelector('input[type=checkbox]').checked,false);assert.equal(sends,0);
assert.equal(accountRoleLabel({business_title:'CEO',is_admin:true}),'CEO · Admin');assert.equal(accountRoleLabel({business_title:'CFO',is_admin:false,staff_role:'director'}),'CFO · Director');
for(const lang of ['en','de','es','ar']){document.documentElement.lang=lang;document.getElementById('root').replaceChildren();await mountStaffManagement(document.getElementById('root'),{db:{rpc:async()=>({data})},member:{is_admin:true},notice:()=>{}});assert.doesNotMatch(document.querySelector('section h2').textContent,/Directie &/)}
dom.window.close();console.log('PASS leadership UI: true vs planned account states, safe names, explicit invitation preparation without sending, CEO/Admin and CFO/Director labels, five languages.');
