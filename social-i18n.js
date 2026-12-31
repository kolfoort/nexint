const en={
'Social Media is beschikbaar voor Management.':'Social Media is available to Management.',
'Maak en beheer berichten voor Instagram en LinkedIn.':'Create and manage posts for Instagram and LinkedIn.',
'Nieuw bericht':'New post','Berichten':'Posts','Nog geen berichten.':'No posts yet.','Bericht bewerken':'Edit post',
'Kanaal':'Channel','Tekst':'Text','Afbeelding · openbare Nexora JPEG':'Image · public Nexora JPEG',
'Gewenst publicatiemoment · jouw lokale tijd':'Planned publication · your local time',
'Een datum bewaart je planning. Automatisch publiceren wordt pas actief nadat de koppelingen en publicatiewerker zijn geactiveerd.':'A date saves your plan. Scheduled posts are not published automatically yet.',
'Ik mag deze tekst en afbeelding namens Nexora publiceren.':'I have permission to publish this text and image on behalf of Nexora.',
'Concept opslaan':'Save draft','Publiceren':'Publish','Bekijk publicatie':'View post','Instagram verbinden':'Connect Instagram','Opnieuw verbinden':'Reconnect',
'Verbonden':'Connected','Nog niet verbonden':'Not connected',
'Publicatietoegang is aangevraagd bij LinkedIn.':'Publishing access has been requested from LinkedIn.',
'Concept opgeslagen. Er is niets gepubliceerd.':'Draft saved. Nothing has been published.',
'Publicatie bevestigd door het platform.':'Publication confirmed by the platform.',
'Niet-opgeslagen wijzigingen verlaten?':'Leave unsaved changes?',
'Sla de wijzigingen eerst op en controleer het voorbeeld.':'Save your changes first and review the preview.',
'Sla het concept eerst op.':'Save the draft first.','Log opnieuw in.':'Sign in again.',
'Ongeldige aanmeldlink.':'Invalid login link.',
'Instagram-autorisatie ontvangen. De verbindingsstatus wordt gecontroleerd.':'Instagram authorization received. Checking the connection.',
'Instagram-koppeling niet afgerond. Je kunt opnieuw verbinden.':'Instagram connection was not completed. You can try again.',
'Concept':'Draft','Gepland · nog niet vrijgegeven':'Planned · not released','Publicatie wordt verwerkt':'Publishing','Gepubliceerd':'Published','Uitkomst controleren':'Check outcome','Niet gepubliceerd':'Not published',
'Voorbeeld':'Preview','Dit bericht openbaar publiceren op ':'Publish this post publicly on ','Geldig tot ':'Valid until '
};
export function socialText(text){const lang=document.documentElement.lang||'nl';if(lang==='nl')return text;return en[text]||text;}
