# Centrale Nexora-administratie

Facturatie, klanten, uren, PDF's en betaalstatussen gebruiken het bestaande Nexora-project en het bestaande Nexora-beheerdersaccount met MFA. De werkruimte en facturatie delen dezelfde sessie. De oorspronkelijke administratie is na gecontroleerde migratie alleen-lezen bewaard; er wordt niet meer naar de VIP-database geschreven.

Uren-, product- en commissie-verkoopfacturen gebruiken dezelfde teller per afzenderregistratie en jaar. Nieuwe jaren starten bij 001. Bestaande nummers, jaartellerstanden en PDF-bytes blijven ongewijzigd. Boven 999 wordt het nummer volledig weergegeven. Alleen prepare_issue reserveert een definitief nummer.

De Kolfoort-app behoudt zijn installatie-identiteit en biedt alleen uren, timer en CSV. De server geeft daarvoor een beperkte weergave en accepteert uitsluitend urenacties. Inloggen gebeurt met het Nexora-account.

De migratie is gereconcilieerd op alle rijen, tellerstanden en oorspronkelijke PDF-hashes. Nummeringstests gebruiken fictieve lokale gegevens; de agent geeft geen echte facturen uit tijdens verificatie.
