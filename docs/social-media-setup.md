# Nexora Social Media — 31 december 2026

## Live
- https://hub.nexint.eu/workspace.html#social en https://nexint.eu/workspace.html#social gebruiken gedeelde versie 20261231-social3; geïnstalleerde webapp gebruikt dezelfde Hub-ingang.
- Weekagenda, concepten, JPEG/PNG/WebP-upload met browservoorbereiding als JPEG, privé-opslag en tijdelijk ondertekend voorbeeld. Alleen afzonderlijk goedgekeurde berichten met status scheduled worden automatisch verwerkt. Een datum opslaan is geen publicatiegoedkeuring. Planning intrekken opent bewerken weer.
- Instagram @nexora_int is via Meta Unified Login verbonden, geldig tot 1 maart 2027. Business/account/gebruikersnaam en instagram_basic/instagram_content_publish worden gecontroleerd; token staat in Vault. Geen automatische tokenvernieuwing.
- LinkedIn Community Management API-aanvraag volledig ingediend; publicatie blijft geblokkeerd zolang goedkeuring/token ontbreken.
- PR2 samengevoegd: nexint db8675d6cd578f68bb98e326c7ad39b90cc38774; Hub 659427eb59efce3eed74072403313de344e3b63f. Beide Pages deployments success. Beide live HTML-ingangen verwijzen naar social3; zes gewijzigde frontendbestanden via HTTP byte-identiek met lokale geteste bron.

## Server
- Nieuwe migraties 20261231160000_social_schedule_media.sql en 20261231161000_social_cron.sql geïnstalleerd. Laatste migratie verifieert cron rechtstreeks zonder browseridentiteit te vereisen.
- Edge social-publish nieuwe samengevoegde bundel /tmp/nexora-social-edge-social3.ts.txt ingezet; UI Successfully updated edge function. Bestaande legacy gateway-JWT uit behouden; browseracties vereisen echte user-JWT, actieve admin en bestaand MFA-beleid. Worker gebruikt kortlevende eenmalige tickets, niet een permanente API-sleutel.
- Cron nexora-social-publish iedere minuut actief; live controle laatste uitvoering succeeded. Nul posts en nul tickets bij controle. storage.buckets public=false; browser_worker_access=false.
- Alleen goedgekeurde due posts; atomaire claim en actieve goedkeurdercontrole. Onzekere verwerking wordt niet automatisch herhaald. Geen OCTNE-tokens hergebruikt. Andere Edge functies, mail en CRM niet gewijzigd.

## Controle
- Vier gerichte suites geslaagd: bestaande provider/SQL/UI, OAuth, nieuwe schedule/SQL/media, nieuwe kalender/approval/cancel/image resize. Geen echte providerpublicatie tijdens tests.
- Live Safari: Connected @nexora_int, Automatic scheduling active, weekagenda en nieuwe upload zichtbaar. Gegenereerde 800x800 vlakke test-JPEG geüpload en privévoorbeeld geladen. Onopgeslagen testinvoer verlaten; geen productiepost/concept aangemaakt, niets ingepland of gepubliceerd. Privétestbestand blijft als ongekoppeld opslagobject aanwezig.
- Desktop Safari uploadscherm visueel bekeken. Chrome lokale actuele preview op390px: zeven dagen, documentbreedte390 zonder horizontale overflow; volledige pagina visueel beoordeeld. Geen fysieke iOS/Android-appcontrole en geen ingelogde mobiele livecontrole.
- Serverbron niet teruggedownload/bytevergeleken; deployment-UI plus echte live status/upload bevestigen inzet van nieuwe handler. Geen volledige platformaudit of openbare publicatieproef geclaimd.

## Grenzen
- Eén afbeelding per bericht; geen reels/carrousels/analyses of volledige OCTNE-featurepariteit.
- NL/EN-labels; overige talen vallen voor nieuwe labels terug op Engels.
- LinkedIn blijft extern afhankelijk. Automatische Instagram-tokenvernieuwing niet gebouwd.
- Geen posts goedkeuren of publiceren zonder goedgekeurde inhoud. Gebruiker wil vooralsnog alleen voorbereiding.
