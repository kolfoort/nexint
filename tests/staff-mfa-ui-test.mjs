import {JSDOM} from 'jsdom';import assert from 'node:assert/strict';import fs from 'node:fs/promises';import {securityCopy} from '../account-security-copy.js';
const source=(await fs.readFile('account-security.js','utf8')).replace(/^import .*$/gm,'').replace(/^const \{createClient\}=await import.*$/gm,'');
for(const state of [{active:true,admin:false,required:true,enrolled:false,allowed:false},{active:true,admin:false,required:false,enrolled:false,allowed:true},{active:false,admin:false,required:false,enrolled:false,allowed:false}]){
 const dom=new JSDOM('<div id="security-root"></div>',{runScripts:'outside-only',url:'https://example.invalid/account-security.html'}),w=dom.window;let enrollments=0;
 const db={
  auth:{
   getSession:async()=>({data:{session:{user:{user_metadata:{}}}}}),
   mfa:{listFactors:async()=>({data:{totp:[],all:[]}}),enroll:async()=>{enrollments++;throw Error('fixture')}}
  },
  rpc:async()=>({data:state})
 };
 Object.assign(w,{portalAuthStorage:{getItem:()=>null,setItem(){},removeItem(){}},config:{url:'https://example.invalid',publishableKey:'fixture-public'},securityCopy,getLanguage:()=> 'en',setLanguage(){},createClient:()=>db});

 await w.eval('(async()=>{'+source+'})()');await new Promise(r=>setTimeout(r,0));const text=w.document.body.textContent;assert.equal(enrollments,0);assert.equal(text.includes(securityCopy.en.setup),state.active);if(state.active&&state.required)assert.ok(text.includes(securityCopy.en.required));if(state.active&&!state.required)assert.ok(text.includes(securityCopy.en.continue));w.close();
}
console.log('PASS: staff can start mandatory MFA enrolment, external users can opt in, inactive accounts cannot enrol, and no authenticator is created before a human clicks. Local UI fixtures only.');
