# Nexora CRM — productieaansluiting

De productieversie is een afzonderlijke servergekoppelde implementatie van het ontwerp. Geen prototypebestand, voorbeeldbedrijf, rolwisselknop, localStorage-dossier of testbetaalstatus wordt gepubliceerd.

## Bronnen en data

Canonieke `portal_companies`, leden, vertegenwoordigers, brokerlinks en aanvragen blijven de bron. `crm_state` geeft alleen benodigde dossiergegevens; geen bedrijfsstempel, ondertekenassets, wachtwoordstatus of bankgegevens. Bestaande contracten openen met hun originele IDs en procedures. `crm_sources` leest bestaande contractstatussen; `crm_link_source` controleert de canonieke bedrijfskoppeling.

Nieuw: `portal_crm_items` voor leads, deals, taken, communicatie, aanvullende contacten, commissie-afspraakmetadata en bronverwijzingen; `portal_crm_deal_access` voor expliciete samenvattingstoegang; private append-only CRM-events. Bestaande gegevens worden niet gekopieerd of herschreven. Bedrijfsprofielen en vertegenwoordigers worden via de bestaande beheerprocedures gewijzigd. Nieuwe onbekende bedrijven blijven eerst leads en worden via de bestaande registratie/goedkeuring verbonden aan een canoniek bedrijfsprofiel.

## Rechten

Geen directe tabelgrants. RPCs hercontroleren actieve accounts, MFA en bestaande dossierassignment. Legal/Finance-notities blijven afdelingsgebonden. Management beheert bedrijfsrollen, commissies, bronkoppelingen en externe samenvattingstoegang. Geen bronkoppeling geeft document- of ondertekenrechten. Externe CRM-respons is een vaste allowlist van titel, product, hoeveelheid, bestemming en fase; geen interne actie, eigenaar, marge, prijs of bankinformatie. Intrekking, bedrijfsblokkering, accountblokkering en gewijzigde partijbinding werken op volgende servercalls door.

Revisie vereist bij iedere wijziging; dossierkoppelingen kunnen niet stilzwijgend worden verplaatst. Conversie van een bestaande aanvraag is uniek op bron-ID. Dealfase geeft geen KYC-goedkeuring. Contract/uitvoering vereisen complete voorwaarden; uitvoering vereist een werkelijk voltooide canonieke SPA bij dezelfde bedrijfsrelatie. Commissiegegevens vormen geen getekend contract of officiële factuur.

## Navigatie

`workspace.html#crm/overview`, `#crm/leads`, `#crm/relations`, `#crm/deals`, `#crm/tasks`. Klanten/brokers houden hun bestaande portaal en krijgen `#crm-shared` voor uitsluitend expliciet gedeelde samenvattingen. De bestaande shell, oude directe links, accountbeveiliging, vijf taalkeuzes, medewerkerbeheer, documentmodules, facturatie en Escrow-sandbox blijven beschikbaar.

## Installatie

1. `20261205200000_crm_core.sql` en `20261205201000_crm_sources_access.sql` atomair toepassen. Daarna `20261205202000_crm_finance_links.sql` voor verwijzingen naar bestaande financiële concepten.
2. Serverfuncties read-only tegen echte bestaande bronnen controleren; geen productiecontract ondertekenen of echte financiële actie uitvoeren.
3. Frontend publiceren: crm-workspace.js, crm-copy.js, crm.css, workspace.js en workspace.html.
4. Bestaande gegevenshashes en aantallen vergelijken. Geen bronmigratie nodig: dezelfde IDs en canonieke bronnen worden hergebruikt.

## Verificatie op 5 december 2026

- Lokale PostgreSQL-tests met afzonderlijke fixturegebruikers: MFA, actieve assignment, afdelingsprivacy, externe allowlist, intrekking, directe tabelweigering, revisies, allowlists, idempotente bronconversie en audit.
- DOM-test: echte ID-koppeling, veilige tekstweergave, dossierbinding vergrendeld, juiste revisie in save, originele ondertekenlinks en geen financiële neveneffecten.
- Bestaande workspace-, shell- en financiële tests slagen.
- Live read-only servercontrole met transactionele SQL-testclaims: 9 bedrijven, 6 aanvragen, 4 vertegenwoordigers; contractbronnen voor alle 9 bedrijven laden; 0 voorbeelddeals. Dit is geen bewijs van een echte browserlogin/MFA-sessie.
- Bedrijfshash, facturatiehash, PDF-hash, tellers en bestaande aantallen ongewijzigd na schema-installatie. Geen echte uitnodiging, e-mail, ondertekening, factuurnummer of betaalhandeling uitgevoerd.

## Herstel

De canonieke tabellen en oude module-URLs zijn intact. Frontend kan worden teruggezet naar commit 9bf8853d7bdea289d4e7b9ecf81ef00d0a176ce8 zonder nieuwe CRM-records te verwijderen. Nieuwe tabellen blijven dan bewaard. Geen DROP/DELETE bij frontendherstel.

De financiële dealweergave toont bestaande concepten bij hetzelfde canonieke bedrijf. Koppelen maakt uitsluitend een bronverwijzing; geen financiële status, bedrag of teller wordt gewijzigd. Productverkoop opent de bestaande centrale conceptimport; inkoop/uitgaande commissies blijven in hun eigen financiële tab.

Handmatige leads gebruiken `crm_convert_lead`: bronrij wordt vergrendeld, de gekozen koper/verkoper/broker gecontroleerd, de deal eenmaal aangemaakt en de lead onveranderlijk gekoppeld/gearchiveerd. Herhalen levert dezelfde deal op. Migratie: `20261205203000_crm_lead_conversion.sql`.
