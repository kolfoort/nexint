import assert from 'node:assert/strict';import {inboxParsedText} from '../inbox-text.js';
let calls=0;const parse=async(raw,opts)=>{calls++;assert.ok(raw.startsWith('MIME-Version: 1.0\r\nContent-Type: text/html; charset=utf-8'));assert.equal(opts.skipHtmlToText,false);return{text:'Dear Sir/Mam\nAmerican Global Oilfield Services Company\nInfo@Agoilfield.com'};};
assert.equal(await inboxParsedText({text:' Plain text ',html:'ignored'},parse),'Plain text');assert.equal(calls,0);
const repaired=await inboxParsedText({text:'',html:'<p>American Global Oilfield Services Company</p><p>Info@Agoilfield.com</p>'},parse);assert.ok(repaired.includes('Info@Agoilfield.com'));assert.equal(calls,1);
await inboxParsedText({text:'\u200b',html:'<p>Body</p>'},parse);assert.equal(calls,2);assert.equal(await inboxParsedText({text:'',html:false},parse),'');await assert.rejects(()=>inboxParsedText({text:'',html:'<p>Readable source</p>'},async()=>({text:''})));
console.log('PASS mail text import: plain text preserved, empty/plain invisible alternatives fall back to HTML conversion, missing source remains empty and conversion failure is not silently discarded.');
