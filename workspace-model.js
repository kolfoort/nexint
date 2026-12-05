export const agreementSources=[
 ['commission_agreements','Commissie','commission-agreements.html'],
 ['spa_agreements','SPA','spa-agreements.html'],
 ['jv_agreements','JVA','jv-agreements.html'],
 ['fco_agreements','FCO','fco-agreements.html']
];
export const statusLabels={draft:'Privéconcept',draft_review:'Ter beoordeling',assigned:'Vrijgegeven voor ondertekening',awaiting_client:'Wacht op wederpartij',awaiting_approval:'Nexora-beoordeling',released:'Vrijgegeven voor ondertekening',awaiting_bundle:'Definitieve PDF wordt samengesteld',completed:'Definitief',cancelled:'Geannuleerd',superseded:'Vervangen',received:'Ontvangen',in_review:'In behandeling',information_required:'Aanvulling nodig',quoted:'Offerte beschikbaar',closed:'Gesloten',approved:'Goedgekeurd',denied:'Afgewezen'};
export function needsAction(row,admin){return admin?['awaiting_approval','received','information_required'].includes(row.status):['awaiting_client','assigned','released','draft_review','information_required'].includes(row.status)}
export function agreementRow(a,label,url){return {id:a.id,type:label,title:a.data?.title||label,reference:a.transaction_code||a.id,recipient:a.recipient,status:a.status==='draft'&&a.data?.draft_shared?'draft_review':a.status,revision:a.revision,url:url+'?agreement='+encodeURIComponent(a.id),created_at:a.created_at}}
export function selectView(hash,admin){const views=['overview','transactions','tasks','agreements','documents','escrow','account',...(admin?['relations','management','staff']:[])];const v=hash.replace(/^#/,'').split('/')[0]||'overview';return views.includes(v)?v:'overview'}
