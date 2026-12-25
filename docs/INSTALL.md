# Installare Content Manager su iPhone

Guida per l'utente. L'app si installa dal PC con **Sideloadly**.

## Prima installazione

1. Sul PC installa **iTunes** e **iCloud** scaricandoli dal sito di Apple (non le versioni del Microsoft Store). Poi installa **Sideloadly**.
2. Collega l'iPhone al PC con il cavo e, se richiesto, tocca **Autorizza** sull'iPhone.
3. Dalla pagina **Releases** del repository su GitHub scarica il file `.ipa` dell'ultima versione.
4. Trascina il file `.ipa` dentro Sideloadly, scegli l'iPhone e inserisci l'Apple ID dell'utente **solo dentro Sideloadly**. Premi **Start**.
5. Attiva il **rinnovo automatico** ("Automatic refresh") in Sideloadly. Funziona quando il PC è acceso e l'iPhone è sulla stessa Wi-Fi del PC.
6. Sull'iPhone, la prima volta, attiva la **Modalità sviluppatore**: Impostazioni › Privacy e sicurezza › Modalità sviluppatore (l'iPhone si riavvia).
7. Se l'app non si apre perché il profilo non è considerato attendibile, vai su Impostazioni › Generali › VPN e gestione dispositivi, tocca il tuo Apple ID e scegli **Autorizza**.

## Aggiornamenti

Quando esce una nuova versione, scarica il nuovo `.ipa` e trascinalo in Sideloadly, con lo **stesso Apple ID** di sempre. I dati dell'app restano al loro posto, perché l'identificatore dell'app non cambia mai. **Non eliminare mai l'app**: con un Apple ID diverso, o dopo aver eliminato l'app, diventa un'app nuova e i dati salvati e le chiavi vanno persi.

## Cose da sapere

- Con un Apple ID gratuito la firma dura **7 giorni**: Sideloadly la rinnova da solo se il rinnovo automatico è attivo, il PC è acceso e l'iPhone è sulla stessa Wi-Fi. Se non succede, ricollega l'iPhone e rinnova a mano da Sideloadly.
- Un Apple ID gratuito consente **3 app attive**.
- I dati (incluse le chiavi API salvate nel Keychain) restano dopo ogni rinnovo e ogni aggiornamento.
- La password dell'Apple ID va inserita **solo** dentro Sideloadly, mai altrove (né in pagine web né in altre app).

## Alternativa: SideStore

La sorgente SideStore resta pubblicata ed è facoltativa. Se SideStore è già installato sull'iPhone (con **iloader** dal PC), apri **Sources**, tocca **+** e incolla (una volta sola):

`https://raw.githubusercontent.com/nowfrog/content-manager/main/sidestore/source.json`

Poi apri la sorgente **Content Manager** e tocca **Free** (o **Install**). Gli aggiornamenti compaiono in SideStore con **Update**. Il rinnovo automatico di SideStore richiede l'app VPN/loopback attiva (per esempio **LocalDevVPN**). Valgono le stesse regole: stesso Apple ID, mai eliminare l'app.
