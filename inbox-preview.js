import {inboxAddresses} from './inbox-core.js?v=20261227-kolfoort1';
// Display-only envelope. Never persist or submit this payload for approval.
export function inboxPreviewPayload(payload){
 const addresses=value=>{try{return inboxAddresses(value)}catch{return []}};
 return {...payload,to:addresses(payload.to).join(', ')||'preview@example.invalid',cc:addresses(payload.cc),bcc:addresses(payload.bcc),subject:String(payload.subject||'').replace(/[\r\n]/g,' ')};
}
export function inboxPreviewSignature(document){
 const signatures=[...document.querySelectorAll('div[dir="ltr"]')];
 return signatures.find(node=>node.querySelector('a[href="mailto:jp@kolfoort.com"]'))||signatures[0]||null;
}
