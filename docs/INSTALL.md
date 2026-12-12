# Installare Content Manager su iPhone

Guida per Stefano. Si presume che SideStore sia già installato sull'iPhone (installato con **iloader** dal PC, come ha fatto Andrea).

## Prima installazione

1. Apri **SideStore** sull'iPhone e vai su **Sources**, poi tocca **+**.
2. Incolla questo indirizzo (si fa una volta sola):

   `https://raw.githubusercontent.com/nowfrog/content-manager/main/sidestore/source.json`

3. Apri la sorgente **Content Manager** e tocca **Free** (o **Install**) accanto a Content Manager.

In alternativa, dalla pagina **Releases** del repository su GitHub scarica il file `.ipa` dall'iPhone e scegli "Apri in SideStore". Come ultima risorsa, dal PC puoi usare **iloader** > **Import IPA** e selezionare il file `.ipa`.

## Aggiornamenti

Quando esce una nuova versione compare come aggiornamento in SideStore: tocca **Update**. I dati dell'app restano al loro posto, perché l'identificatore dell'app non cambia mai. Usa sempre lo stesso Apple ID in SideStore e non eliminare mai l'app: con un Apple ID diverso, o dopo aver eliminato l'app, diventa un'app nuova e i dati salvati e le chiavi vanno persi.

## Cose da sapere

- Con un Apple ID gratuito la firma dura **7 giorni**: SideStore la rinnova da solo sul dispositivo (tienilo aggiornato e lascia che si aggiorni in background).
- Il rinnovo automatico di SideStore funziona solo con l'app VPN/loopback attiva (per esempio **LocalDevVPN**, come indicato da SideStore): se è spenta, il rinnovo fallisce.
- Un Apple ID gratuito consente **3 app attive**, compreso SideStore stesso.
- I dati (incluse le chiavi API salvate nel Keychain) restano dopo ogni rinnovo e ogni aggiornamento.
- La password dell'Apple ID va inserita **solo** dentro SideStore, mai altrove (né in pagine web né in altre app).
