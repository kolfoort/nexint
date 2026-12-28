import assert from 'node:assert/strict';
import {JSDOM} from 'jsdom';
import {inboxMail,INBOX_TEMPLATE_VERSION} from '../inbox-core.js';
import * as legacy from '../mail-signatures-v6.js';
const png='iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl6ZQAAAABJRU5ErkJggg==';
assert.equal(INBOX_TEMPLATE_VERSION,10);
for(const from of ['info@nexint.eu','jpk@nexint.eu','jp@kolfoort.com']){
 const payload={from,to:'test@example.invalid',subject:'Layout test',body:'Beste Test,\n\nBedankt voor je bericht.',language:'nl',brand:from.endsWith('kolfoort.com')?'kolfoort':'nexora',template_version:from==='jp@kolfoort.com'?9:INBOX_TEMPLATE_VERSION,signature_png:png};
 const mail=inboxMail(payload),doc=new JSDOM(mail.html).window.document;
 const label=[...doc.querySelectorAll('td')].find(x=>x.textContent==='E-mail');
 assert.ok(label);assert.equal(label.nextElementSibling.textContent,from);
 assert.equal(label.style.whiteSpace,'nowrap');assert.equal(label.getAttribute('width'),'76');
 const contacts=label.closest('table'),profile=contacts.parentElement.closest('table');
 assert.ok(!profile.textContent.includes('CONFIDENTIALITY NOTICE'));
 assert.ok(!profile.textContent.includes('Herengracht'));
 for(const row of contacts.rows){assert.equal(row.cells.length,2);assert.equal(row.cells[0].style.whiteSpace,'nowrap');}
 if(from==='jpk@nexint.eu'){assert.match(mail.html,/cid:jp-handwritten@nexint.eu/);assert.ok(!profile.textContent.includes('DIRECTOR'));assert.ok(!profile.textContent.includes('AI Assistant'));}
 if(from==='info@nexint.eu')assert.ok(profile.textContent.includes('NEXA'));if(from==='info@nexint.eu')assert.ok(!profile.textContent.includes('AI Assistant'));
 const old=inboxMail({...payload,template_version:6}).html;
 const key=from==='info@nexint.eu'?'inboxSignatureHTML':from==='jpk@nexint.eu'?'jpNexoraSignatureHTML':'kolfoortSignatureHTML';
 assert.ok(old.includes(legacy[key].split('<!--JP_HANDWRITTEN_SIGNATURE-->')[0]));
 if(from==='info@nexint.eu'){assert.ok(inboxMail({...payload,template_version:6}).text.includes('AI Assistant'));assert.ok(!mail.text.includes('AI Assistant'));}else if(from!=='jp@kolfoort.com')assert.equal(inboxMail({...payload,template_version:6}).text,mail.text);
}
console.log('PASS three profiles: fixed contact rows, separate footer, correct identities and legacy approval support. No email sent.');
