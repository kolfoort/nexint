import assert from 'node:assert/strict';
import {Readable} from 'node:stream';
import {JSDOM} from 'jsdom';
import {readInboxOriginal,inboxOriginalDocument} from '../inbox-original.js';
const message={uid_validity:'4',imap_uid:7,sender:'legal@example.invalid',subject:'Reply',message_id:'<fixture>'};
let released=0,loggedOut=0;const downloads=[];
const client={mailbox:{uidValidity:4},async connect(){},async getMailboxLock(path,options){assert.equal(path,'INBOX');assert.equal(options.readOnly,true);return{release(){released++}}},async fetchOne(uid,query,options){assert.equal(uid,'7');assert.equal(options.uid,true);return{headers:new Uint8Array([1]),bodyStructure:{type:'multipart/related',childNodes:[{type:'text/html',part:'1'},{type:'image/png',part:'2',id:'<logo>'},{type:'application/pdf',part:'3',disposition:'attachment'}]}}},async download(uid,part,options){downloads.push(part);return{content:Readable.from([Buffer.from(part==='1'?'<table><tr><td style="color:red">Kerstin<img src="cid:logo"></td></tr></table>':'image')])}},async logout(){loggedOut++}};
const parse=async()=>({from:{value:[{address:message.sender}]},subject:'Reply',messageId:'<fixture>'});
const result=await readInboxOriginal({client,message,parse});assert.deepEqual(downloads,['1','2']);assert.equal(result.images[0].cid,'logo');assert.equal(released,1);assert.equal(loggedOut,1);
await assert.rejects(()=>readInboxOriginal({client,message:{...message,message_id:'<other>'},parse}),/IDENTITY/);assert.equal(released,2);assert.equal(loggedOut,2);
const window=new JSDOM('').window;
const html=inboxOriginalDocument(result.html+'<script>alert(1)</script><meta http-equiv="refresh" content="0;url=https://evil.invalid"><iframe src="https://evil.invalid"></iframe><img src="https://tracker.invalid/pixel" onerror="x()"><a href="https://evil.invalid">link</a><form action="https://evil.invalid"><input></form>',result.images,window.DOMParser);
const doc=new window.DOMParser().parseFromString(html,'text/html');assert.equal(doc.querySelectorAll('script,iframe,form,input').length,0);assert.equal(doc.querySelectorAll('[href],[onerror]').length,0);assert.equal(doc.querySelectorAll('meta[http-equiv=refresh]').length,0);assert.ok(doc.querySelector('td').getAttribute('style').includes('color:red'));assert.ok(doc.querySelector('img').src.startsWith('data:image/png;base64,'));assert.ok(![...doc.querySelectorAll('img[src]')].some(n=>n.src.includes('tracker.invalid')));assert.ok(html.includes("default-src 'none'"));
console.log('PASS original MIME identity, read-only access, CID images, attachment exclusion, resource cleanup and isolated HTML sanitization');

const brand=inboxOriginalDocument('<img src="https://nexint.eu/nexora-email-logo.png"><img src="https://nexint.eu/nexora-email-logo.png?tracking=1">',[],window.DOMParser);const branded=new window.DOMParser().parseFromString(brand,'text/html');assert.equal(branded.querySelectorAll('img[src]').length,1);assert.ok(branded.querySelector('img').src.startsWith('data:image/png;base64,'));

const missingCid='<table><tr><td><img alt="NEXORA" src="cid:missing-image"></td></tr></table>';const own=inboxOriginalDocument(missingCid,[],window.DOMParser,"legal@nexint.eu"),other=inboxOriginalDocument(missingCid,[],window.DOMParser,"outside@example.invalid");assert.ok(new window.DOMParser().parseFromString(own,"text/html").querySelector("img").src.startsWith("data:image/png;base64,"));assert.equal(new window.DOMParser().parseFromString(other,"text/html").querySelector("img").hasAttribute("src"),false);

const sentClient={...client,async getMailboxLock(path,options){assert.equal(path,'Sent Items');assert.equal(options.readOnly,true);return{release(){}}}};
await readInboxOriginal({client:sentClient,message:{...message,folder:'Sent Items',sent:true},parse});
let searches=0;
const hubClient={...sentClient,async list(){return[{specialUse:'\\Sent',path:'Sent Items'}]},async search(query,options){assert.equal(query.header['message-id'],'<fixture>');assert.equal(options.uid,true);searches++;return[7]}};
await readInboxOriginal({client:hubClient,message:{...message,imap_uid:null,uid_validity:null,sent:true},parse});assert.equal(searches,1);
await assert.rejects(()=>readInboxOriginal({client:{...hubClient,search:async()=>[7,8]},message:{...message,imap_uid:null,uid_validity:null,sent:true},parse}),/IDENTITY/);
console.log('PASS external and Hub Sent HTML sources: read-only Sent selection, exact RFC identity, unique UID lookup and mismatch rejection');
const largeImageClient={...client,async fetchOne(){return{headers:new Uint8Array([1]),bodyStructure:{type:'multipart/related',childNodes:[{type:'text/html',part:'1'},{type:'image/png',part:'2',id:'<logo>',size:9000000}]}}},async download(uid,part){assert.equal(part,'1','oversized inline image is not downloaded');return{content:Readable.from([Buffer.from('<b>Formatted message retained</b><img src="cid:logo">')])}}};
const largeImage=await readInboxOriginal({client:largeImageClient,message,parse});assert.ok(largeImage.html.includes('<b>'));assert.equal(largeImage.images.length,0);console.log('PASS oversized optional inline image cannot discard original HTML');
