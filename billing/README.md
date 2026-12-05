# Centrale facturatie-ingang Nexora

De ingang gebruikt de bestaande gedeelde VIP/Kolfoort-database en billing_state/billing_action RPCs. Bestaande facturen, PDF's, afzendergegevens, bankgegevens, counters en gebruikers worden niet gekopieerd. Alleen bestaande actieve administratiebeheerders kunnen aanmelden, met bestaande MFA. Nexora Finance-rollen geven geen automatische toegang tot deze centrale administratie. Domeingebonden sessies kunnen een nieuwe aanmelding vereisen met hetzelfde bestaande account.

Product- en te ontvangen commissieconcepten kunnen na bewuste klantkeuze worden aangeboden aan billing_product_draft. Herhaalde import van dezelfde bron levert dezelfde centrale factuur op. Alleen de bestaande billing_action prepare_issue reserveert een definitief nummer uit admin_billing_counters. Uren, producten, commissies en credits volgen dezelfde bestaande reeks per afzenderregistratie/jaar. De nieuwe functie wijzigt de bestaande nummering of tellerstand niet.

Uitgegeven PDF's blijven onveranderlijk opgeslagen en worden met hash gecontroleerd. De PDF-generator ondersteunt naast uren ook aantallen, eenheden en eenheidsprijzen. Inkoop en uitgaande commissies zijn geen verkoopfacturen en kunnen niet via de Nexora-import worden gefactureerd.

De agent heeft geen echte factuur uitgegeven of betaalstatus gewijzigd. Alle nummeringstests zijn uitgevoerd met fictieve lokale data.
