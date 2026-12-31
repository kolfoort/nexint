# Nexora Social Media — 31 december 2026

Doelaccounts: Instagram **@nexora_int**, LinkedIn **Nexora International**.

## Voorbereid, nog niet gepubliceerd

- Nieuw gedeeld Management-onderdeel `#social`: kanaal, tekst, JPEG, lokaal publicatiemoment, voorbeeld en opgeslagen concepten.
- Afzonderlijke status voor concept, planning, publicatie in uitvoering, bevestigde publicatie en onzekere uitkomst.
- PostgreSQL-opslag met beheerder-/actieve account-/bestaande MFA-controle, revisies en eenmalige publicatieclaim. Na onzekere uitkomst geen automatische herhaling.
- Serverfunctie voor directe Instagram-single-imagepublicatie en LinkedIn-tekst/single-imagepublicatie; tokens uitsluitend server-side. Instagram-identiteit moet overeenkomen met `nexora_int`.
- Gerichte tests geslaagd met geïsoleerde PostgreSQL, JSDOM en nagebootste providers. Geen extern bericht verzonden.

## Nog nodig voor daadwerkelijke ingebruikname

- Huidig zichtbaar Meta-portfolio bevat alleen OCTNE Media / octnemedia; geen Nexora-bedrijfsmiddel getoond. Nexora-toegang moet via normale accountautorisatie worden bevestigd en publicatierechten verleend.
- Safari LinkedIn Developers is ingelogd, maar toont nog geen apps. Aanmaken van een Nexora Hub-app vereist expliciet akkoord met LinkedIn API Terms of Use. Nog geen voorwaarden geaccepteerd, app aangemaakt of rechten verleend.
- Juiste LinkedIn-pagina op 31 december gevonden via de beheerde pagina’s in de ingelogde feed: https://www.linkedin.com/company/nexinteu/ — organisatie-ID 147172503. In het appformulier geselecteerd en in de publicatiecode vastgezet, zodat een verkeerd ingestelde token niet naar een andere organisatie publiceert. Aanvraag ingevuld met Nexora Hub-logo en privacyverklaring. API-voorwaarden nog niet geaccepteerd; expliciete vraag staat open.
- Instagram: @nexora_int live bekeken en merk/website bevestigd. De huidige sessie is @octnemedia. Accountwisselen opent een inlogdialoog voor @nexora_int; gebruikersnaam ingevuld, geen wachtwoord ingevoerd of gewijzigd.
- Nog geen productie-migratie, Edge-deployment, OAuth-flow, geplande publicatiewerker, uploadbeheer/beeldbankkiezer, carrousels of reels. Een datum bewaart alleen de planning; dit staat expliciet in de testinterface.
- De nieuwe module is nog niet live. Desktop Chrome-testpagina visueel geopend en beoordeeld. Mobiele/Safari- en productiecontrole nog uitvoeren. Geen volledig werkende koppeling claimen.

## Bronbasis en documentatie

Nexora hoofdversie `1916c3d93da3d4057db6b51da120a18eb40ee816`. Alleen de nieuwe module-import/route/menuverwijzing en CSS/cacheverwijzing in de werkruimte aangepast. Bestaande mailmodules niet gewijzigd.

OCTNE hergebruiksanalyse: bestaande directe Instagram-functie heeft vaste `octnemedia`-identiteitscontrole en een Node/PostgreSQL-omgeving; Nexora gebruikt Supabase Edge. Geen OCTNE-tokens gekopieerd. In onderzochte OCTNE-bron geen overeenkomstige directe LinkedIn-publicatieservice gevonden.

Providerdocumentatie geraadpleegd:
- https://developers.facebook.com/documentation/instagram-platform/content-publishing
- https://learn.microsoft.com/en-us/linkedin/marketing/community-management/shares/posts-api?view=li-lms-2026-09
- https://learn.microsoft.com/en-us/linkedin/marketing/community-management/shares/images-api?view=li-lms-2026-09

Instagram vereist een professioneel account en publicatierechten; LinkedIn organisatiepublicatie vereist toepasselijke app-toegang en `w_organization_social` met toegestane paginarol. Ingelogd zijn op de websites geeft de Hub deze rechten niet vanzelf.
