export const workspaceModules={
 'client-files.html':{label:'Klantdossiers',section:'relations',auto:true},
 'documents.html':{label:'Mijn dossier',section:'documents',auto:true},
 'document-admin.html':{label:'Instellingen',section:'management',auto:true},
 'company-profile.html':{label:'Bedrijfsprofiel',section:'account',auto:true},
 'company-representatives.html':{label:'Vertegenwoordigers & bevoegdheden',section:'relations',auto:true},
 'commission-agreements.html':{label:'Commissieovereenkomst',section:'agreements',auto:true},
 'spa-agreements.html':{label:'SPA',section:'agreements',auto:true},
 'jv-agreements.html':{label:'JVA',section:'agreements',auto:true},
 'fco-agreements.html':{label:'FCO',section:'agreements',auto:true},
 'mcnda-agreements.html':{label:'MCNDA & eigen JVA',section:'agreements',auto:true},
 'quote-requests.html':{label:'Aanvragen',section:'transactions',auto:true},
 'account-security.html':{label:'Accountbeveiliging',section:'account',auto:false},
 'request-quote.html':{label:'Nieuwe aanvraag',section:'transactions',auto:false},
 'performance-fluids-quote.html':{label:'Performance Fluids-aanvraag',section:'transactions',auto:false},
 'crude-oils-quote.html':{label:'Crude Oils-aanvraag',section:'transactions',auto:false},
 'fertilizers-feedstocks-quote.html':{label:'Fertilizers-aanvraag',section:'transactions',auto:false},
 'marine-chartering-quote.html':{label:'Marine Chartering-aanvraag',section:'transactions',auto:false}
};
export function resolveWorkspaceModule(value,base){
 try{const u=new URL(value,base),origin=new URL(base).origin,name=u.pathname.slice(1),definition=workspaceModules[name];
  if(u.origin!==origin||u.username||u.password||!definition)return null;
  // Never copy authentication callbacks or secrets into a workspace route.
  if([...u.searchParams.keys()].some(k=>/^(access_token|refresh_token|token|token_hash|code|apikey|password)$/i.test(k))||/(?:access_token|refresh_token)=/i.test(u.hash))return null;
  return {...definition,...(name==='document-admin.html'&&u.searchParams.get('view')==='documents'?{label:'Documentenbibliotheek',section:'crm/relations'}:{}),path:u.pathname+u.search+u.hash,name};
 }catch{return null}
}
export function workspaceModuleHref(value,base){const route=resolveWorkspaceModule(value,base);return route?'#module/'+encodeURIComponent(route.path):null}
export function moduleFromHash(hash,base){if(!hash.startsWith('#module/'))return null;try{return resolveWorkspaceModule(decodeURIComponent(hash.slice(8)),base)}catch{return null}}
