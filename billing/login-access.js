// The security RPC is explicitly permitted before MFA. Membership is not.
const checked=result=>{if(result.error)throw result.error;return result.data};
export async function loginAccess(db){
 const {session}=checked(await db.auth.getSession());
 if(!session)return {step:'login'};
 const security=checked(await db.rpc('my_portal_security'));
 if(!security?.active||!security.admin){
  checked(await db.auth.signOut({scope:'local'}));
  throw Error('Dit account heeft geen toegang tot de administratie.');
 }
 if(!security.allowed){
  const factors=checked(await db.auth.mfa.listFactors());
  const verified=(factors.totp||[]).filter(f=>f.status==='verified').sort((a,b)=>{const first=Date.parse(a.created_at),second=Date.parse(b.created_at);return Number.isFinite(first)&&Number.isFinite(second)?first-second:0;});
  const factor=verified[0];
  if(!factor)throw Error('Je account vereist aanvullende beveiliging. Rond de bestaande accountbeveiliging eerst af in je VIP-account.');
  return {step:'mfa',factorId:factor.id,factors:verified.map(f=>({id:f.id,name:f.friendly_name||'VIP Capital authenticator'}))};
 }
 const member=checked(await db.from('portal_members').select('active,is_admin').eq('user_id',session.user.id).maybeSingle());
 if(!member?.active||!member.is_admin)throw Error('Je account heeft geen toegang tot de administratie.');
 return {step:'ready'};
}
