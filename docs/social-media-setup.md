# Nexora Social Media — actuele toestand 31 december 2026

## Live
- Social Media staat in het Management-menu op https://hub.nexint.eu/workspace.html#social en https://nexint.eu/workspace.html#social.
- Beide ingangen laden dezelfde gedeelde workspace.js en social-modules, versie 20261231-social2. De bestaande geïnstalleerde webapp start op dezelfde Hub-ingang. Geen aparte native app gebouwd.
- Websitepublicatie 30ab7d64e2611c3469aa7e29e3944b576754d086 (PR1 merged); Hub-ingang a4a87be49d60a13165545f4cf0699c0ab0dd44e0.
- Instagram @nexora_int is echt via Meta Unified Login geautoriseerd vanuit de live Hub. Meta bevestigde “Nexora International is gekoppeld aan Nexora Hub”; callback slaagde; Hub toont Connected, geldig tot 1 maart 2027. Server controleerde business-ID, Instagram-account-ID/gebruikersnaam en beide publicatierechten voordat het token in Vault werd opgeslagen.
- Rechten: uitsluitend instagram_basic en instagram_content_publish. Geen advertentie-, privéberichten- of commentaarrechten toegevoegd.
- Beschikbaar: tekst/JPEG-URL, voorbeeld, serverconcepten, revisiecontrole, expliciete bevestiging voor directe publicatie. LinkedIn tekst of één afbeelding is voorbereid maar blijft uitgeschakeld zonder goedgekeurde toegang/token.
- Er is GEEN echt sociaal bericht gepubliceerd en geen productietestconcept aangemaakt. Publicatieproviderpad is met mocks getest; daadwerkelijke aflevering is niet met een openbare testpost getest.

## Meta / LinkedIn identifiers (geen geheimen)
- Meta app Nexora Hub 1479979337455291; portfolio Nexora International 1191982923444974; Instagram 17841467506447918 / nexora_int.
- Loginconfiguratie Nexora Instagram Publishing 1743603903907500: General, system-user token, 60 dagen, vereist Instagram-account, twee genoemde rechten.
- Redirect geregistreerd en bevestigd: https://inndqvdryjiupfzkzsdl.supabase.co/functions/v1/social-publish.
- LinkedIn app Nexora Hub 266898422, publieke client-ID 78195f34ye47cy; bedrijfspagina https://www.linkedin.com/company/nexinteu/ / 147172503. App-bedrijfsverantwoordelijkheid geverifieerd.
- Volledige Community Management API Development Tier-aanvraag ingediend, 100%/Thank you-bevestiging. Juridisch La Clava Elit B.V., Oude Apeldoornseweg 45-067, 7333 NR Apeldoorn, Gelderland, Netherlands door gebruiker bevestigd. Direct Advertiser / only owned and operated activity; Page management. Wacht op LinkedIn/Microsoft Vetting Services. Nog geen LinkedIn publicatierechten/token.

## Server en beveiliging
- Beide migraties geïnstalleerd in NexInt inndqvdryjiupfzkzsdl. SQL-resultaat social_installed=true, connections_installed=true, browser_can_read_token=false.
- Nieuwe Edge social-publish deployed, UI Successfully deployed. Alleen deze functie: legacy gateway-JWT UIT met expliciet gebruikersakkoord; POST controleert echte Hub-JWT, actieve beheerder en bestaand MFA-beleid. Publieke callback vereist onvoorspelbare éénmalige toestand, verval na 10 minuten en actieve beheerdercontrole. Instelling opgeslagen en opnieuw unchecked bevestigd. Andere functies niet gewijzigd.
- NEXORA_META_APP_SECRET rechtstreeks via UI naar Supabase Secrets overgezet met expliciet akkoord; geen sleutel in code, bestanden of tooloutput opgeslagen. OAuth-token blijft in server-Vault. Verificatiecode uit LinkedIn niet bewaard.
- Publicatieclaim is eenmalig. Onzekere provideruitkomst blijft geblokkeerd voor automatische retry. Geen OCTNE-tokens hergebruikt. LinkedIn-organisatie en Instagram-identiteit vastgezet.
- Samengevoegde gedeployde Edge-bron voorbereid op /tmp/nexora-social-edge.ts.txt. UI-deploy bevestigd; terugdownload/bytevergelijking niet voltooid (download-event liep vast). De gedeployde loginUrl heeft response_type=code, maar niet het later aan broncode toegevoegde optionele override_default_response_type=true. Echte OAuth-rondgang is wel geslaagd.

## Gecontroleerd
- Gerichte geïsoleerde PostgreSQL-tests: actieve beheerder/MFA, revisies, toekomstige planning blokkeren, eenmalige claim, onzekere uitkomst, state replay/verval, service-only tokenfuncties en rotatie (Vault-testfixture, geen echte encryptietest).
- Provider/OAuth-mocks: identiteit, business, vereiste rechten, expiry, juiste LinkedIn-organisatie en publicatiereceipt. Edge TypeScript-transpile/syntaxiscontrole.
- Nieuwe schermen desktop Safari visueel bekeken. Chrome 390px preview: documentbreedte390, geen horizontale afsnijding. Geen fysieke iOS/Android-appcontrole.
- Live Safari volledige Meta-aanmeldroute vanuit Hub doorlopen; Connected en juiste account gezien. Menu Social Media zichtbaar.
- Live HTTP: beide workspace.html-ingangen bevatten nieuwe cache/CSS-verwijzing. workspace.js, social-workspace.js, social-core.js, social-auth-core.js, social-i18n.js en social-workspace.css byte-identiek aan lokale gepubliceerde bron.
- Anonieme POST naar social-publish geeft HTTP401 / Sign in required.
- Workspace-bron buiten de Social Media-import, route, afbreekhandler en menuverwijzing byte-ongewijzigd ten opzichte van main1916c3d9. Bestaande mail/CRM-modules en records niet aangepast.

## Grenzen / later werk
- Handmatige directe publicatie; een datum bewaart alleen de planning. Geen automatische publicatiewerker, reels, carrousels of analyses.
- Afbeelding moet nu een openbare JPEG-URL onder https://nexint.eu/assets/ zijn; nog geen uploadknop of beeldbankkiezer.
- Labels Nederlands/Engels; overige talen vallen voor nieuwe labels terug op Engels. Geen volledige vijf-talige dekking geclaimd.
- Instagram heeft 60-daagse autorisatie; Reconnect en vervaldatum staan zichtbaar. Geen automatische tokenvernieuwing geïmplementeerd.
- Geen volledige OCTNE-featurepariteit geclaimd. LinkedIn blijft extern afhankelijk.

## Aanvulling na verzoek OCTNE-functionaliteit — voorbereid, NOG NIET LIVE
- Bron gecontroleerd in OCTNE server/instagram.mjs, instagram-login.mjs en legacy/worker/instagram-client.js. Werkwijze overgenomen: aparte goedkeuring, geplande status, planning intrekken voor wijzigen, periodieke verwerking, geen retry bij onzekere uitkomst; JPEG-afmetingen/ratio-controle aangepast aan Uint8Array voor Edge.
- Lokale versie social3 voegt een weekagenda, rechtstreekse JPEG/PNG/WebP-invoer, browservoorbereiding als JPEG max1440px, privé-opslag en tijdelijk ondertekende preview/providerafbeelding toe. Geen foto's of documenten vanuit de gebruikersbibliotheek geüpload.
- Nieuwe migraties 20261231160000_social_schedule_media.sql en 20261231161000_social_cron.sql. Alleen expliciet goedgekeurde status scheduled wordt verwerkt; dated draft/planned nooit. Wachtrij gebruikt per post éénmalige kortlevende tickets en atomaire claim; cron heeft geen permanente API-sleutel nodig. Actieve beheerder opnieuw gecontroleerd bij verwerking. Na stale publishing10min uncertain, nooit automatisch retry.
- Kalender, goedkeuring, slot-conflictbeveiliging, intrekken/bewerkblokkade, private media/bounded body en image-to-JPEG resize getest; oude SQL/provider/OAuth/UI-tests blijven groen. Testfix: na serverladen wordt de geselecteerde post vernieuwd; hierdoor toont een ingeplande/gepubliceerde post geen oude conceptstatus meer.
- Browserbediening 2x geblokkeerd door timeout van automatische goedkeuringscontrole (elk90sec). Dit is GEEN inhoudelijke veiligheidsafwijzing. Daardoor nog GEEN nieuwe migratie/cron/Edge of frontendversie social3 live geplaatst. Geen actuele cron/net-extensiestatus vastgesteld. Huidige live social2 en werkende Instagram-autorisatie blijven intact.
- Hervatten: browsercontrole herstellen; productie cron/net en pending counts controleren; beide migraties in volgorde installeren; nieuwe samengevoegde Edge deployen met behoud bestaande JWT-instelling/secret; server en private upload testen zonder echte publicatie; Safari/mobile bekijken; frontend social3 én Hub-ingang samen publiceren. Geen echte posts goedkeuren of inplannen zonder goedgekeurde inhoud.
