export async function verifyAuthenticator(db,factorId,code){
 if(!factorId)throw Error('Kies je gekoppelde authenticator.');
 if(!/^[0-9]{6}$/.test(code))throw Error('Vul de zescijferige code uit je authenticator-app in.');
 const challenge=await db.auth.mfa.challenge({factorId});
 if(challenge.error)throw Error('De controle kon niet starten. Probeer opnieuw in te loggen.');
 const verified=await db.auth.mfa.verify({factorId,challengeId:challenge.data.id,code});
 if(verified.error){
  if(verified.error.status===429)throw Error('Te veel pogingen. Wacht even voordat je een nieuwe code probeert.');
  if(verified.error.code==='mfa_verification_failed'||/invalid|expired|totp/i.test(verified.error.message||''))
   throw Error('Deze code is niet geldig. Kies de juiste VIP Capital-authenticator, wacht op een nieuwe code en vul die direct in. Controleer ook of datum en tijd op je telefoon automatisch staan.');
  throw Error('De code kon niet worden gecontroleerd. Controleer je verbinding en probeer opnieuw.');
 }
 return verified.data;
}
