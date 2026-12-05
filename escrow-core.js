export const ESCROW_SANDBOX_URL='https://api.escrow-sandbox.com/2017-09-01';
export function sandboxPayload(e,email){
 if(email.toLowerCase()!==e.seller_email.toLowerCase())throw Error('Sandbox seller must match API account');
 const amount=Number(e.amount);if(!Number.isFinite(amount)||amount<=0||amount>10000000)throw Error('Invalid sandbox amount');
 return {currency:e.currency,description:`NEXORA SANDBOX ${e.id} | ${e.reference} | ${e.description}`,parties:[{role:'buyer',customer:e.buyer_email},{role:'seller',customer:'me'}],items:[{title:e.reference,description:e.description,type:'general_merchandise',inspection_period:e.inspection_seconds,quantity:1,schedule:[{amount,payer_customer:e.buyer_email,beneficiary_customer:'me'}]}]};
}
export function providerSnapshot(value,record){
 if(!value||!Number.isSafeInteger(value.id)||value.id<=0||value.currency!==record.currency||typeof value.description!=='string'||!value.description.startsWith(`NEXORA SANDBOX ${record.id} | `))throw Error('Provider response does not match sandbox record');
 return {id:value.id,currency:value.currency,description:value.description,parties:(value.parties||[]).map(p=>({role:p.role,customer:p.customer,agreed:p.agreed})),items:(value.items||[]).map(i=>({id:i.id,title:i.title,status:i.status,fees:i.fees,schedule:(i.schedule||[]).map(s=>({amount:s.amount,status:s.status}))}))};
}
export function standardFee(amount){
 if(!Number.isFinite(amount)||amount<=0)return null;
 const bands=[[5000,.026,50],[50000,.024,130],[200000,.019,1200],[500000,.015,3800],[1000000,.012,7500],[3000000,.01,12000],[5000000,.0095,30000],[10000000,.009,47500]];
 const b=bands.find(x=>amount<=x[0]);return b?Math.round(Math.max(amount*b[1],b[2])*100)/100:null;
}
export function sandboxReadiness({email='',apiKey='',allowed=[]}={}){const valid=s=>typeof s==='string'&&/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(s);const unique=[...new Set(allowed.map(s=>s.trim().toLowerCase()).filter(valid))];const checks={account:valid(email),api_key:Boolean(apiKey.trim()),test_parties:unique.length>=2&&unique.includes(email.trim().toLowerCase())};return {configured:Object.values(checks).every(Boolean),checks,environment:'sandbox',can_release_funds:false}}
export function sandboxJourney(){return ['draft','agreed','funded','shipped','inspection','completed']}
