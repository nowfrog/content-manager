# Content Manager — Design

Data: 2026-12-12 · Stato: approvata il 2026-12-12, aggiornata il 2026-12-13 · Lingua dell'app: **solo inglese**

## 1. Cos'è e perché

Content Manager è un'app iPhone per catalogare tutto ciò che Stefano ha letto, visto e giocato. Sostituisce quattro app:

| App attuale | Sezioni che sostituisce |
|---|---|
| BookBuddy (Kimico) | Books, Comics, Mangas |
| MovieBuddy (Kimico) | Movies, TV Shows |
| Inventory: Game Collection (Moritz Scholz) | Videogames |
| TVfrog Stefy Edition (web app) | episodi visti e calendario delle serie in corso |

**Successo:** Stefano può cancellare le quattro app senza perdere niente, e da lì in poi usa solo Content Manager.

L'utente è **uno solo** (Stefano), su **un iPhone**. I dati restano sul telefono.

## 2. Obiettivi, non-obiettivi, anti-obiettivi

**Obiettivi**
- Sei sezioni: **Books, Comics, Mangas, Movies, TV Shows, Videogames**.
- Aggiunta manuale e ricerca online. La ricerca compila **solo titolo, anno e copertina**, più gli episodi per le serie TV.
- Scanner del codice ISBN per Books, Comics e Mangas.
- Funzionamento **offline**: internet serve solo per cercare titoli nuovi e per gli aggiornamenti in background.
- **Import ed export** di tutto il catalogo, copertine comprese, in un file `.zip`.
- Migrazione completa dei dati attuali: 2.094 elementi, 26 serie seguite su TVfrog, tutte le copertine.
- Serie TV gestite come in TVfrog: episodi visti uno per uno, prossimo episodio da vedere, calendario delle uscite. Il calendario è la lista **Upcoming** con "in N days", come in TVfrog, non una vista a mese.
- Aggiornamento automatico in background di serie in onda e giochi Upcoming, senza mai rallentare l'app.
- Un IPA da installare e provare alla fine di ogni fase di sviluppo.

**Non-obiettivi**
- Sincronizzazione, più utenti, catalogo condiviso, account, server propri.
- Leggere i file nativi di BookBuddy, MovieBuddy o Inventory dentro l'app: la conversione la faccio una volta sola, fuori dall'app.
- Aprire o riprodurre i file multimediali: l'app è solo un catalogo.
- Pubblicazione sull'App Store. È un'idea per il futuro: quella versione userà API commerciali già integrate, e chi la installa non dovrà inserire chiavi.
- Voti, preferiti e tag: nelle app attuali non sono mai stati usati.
- Formato fisico o digitale dei giochi.

**Anti-obiettivi** (cose che renderebbero l'app sbagliata anche se funziona)
- Compilare da sola, o proporre di compilare, attori, registi, autori, serie, lingua o qualsiasi altro campo oltre a titolo, anno e copertina.
- Sovrascrivere qualcosa che Stefano ha modificato a mano, soprattutto titoli e copertine.
- Mostrare mese o giorno di uscita: si vede solo l'anno.
- Qualsiasi testo in italiano nell'app.
- Liste che si aprono lentamente, o chiamate API ripetute a ogni apertura di una schermata.
- Errori silenziosi: quando qualcosa non va come previsto, l'app lo dice.
- Dati personali o chiavi API nella repository pubblica.

## 3. Vincoli

- **Sviluppo su Windows, senza Mac.** Compilazione, test e screenshot girano su GitHub Actions (runner macOS). La repository è pubblica: https://github.com/nowfrog/content-manager.
- **IPA non firmato.** Stefano lo installa con **Sideloadly** dal PC e un Apple ID gratuito: la firma dura 7 giorni e Sideloadly la rinnova da solo (rinnovo automatico, con il PC acceso e sulla stessa Wi-Fi dell'iPhone); massimo 3 app attive. La sorgente SideStore resta pubblicata dalla repo ma è facoltativa. iCloud e notifiche push non sono disponibili; le notifiche locali sì.
- **La repository pubblica non contiene mai** backup, il catalogo convertito, copertine personali o chiavi API.
- Durante lo sviluppo uso le chiavi personali di Stefano **solo in locale**, in un file fuori dalla repository, per vedere le risposte reali dei server.
- iOS minimo: **26** (deciso il 2026-12-12; Stefano ha iOS 27.0.1). Si compila con l'Xcode più recente (SDK iOS 27) e si usa lo stile Liquid Glass di iOS 26, come negli screenshot di riferimento.

## 4. Approcci considerati

| | Approccio | Pro | Contro |
|---|---|---|---|
| **A — scelto** | App nativa Swift + SwiftUI + SwiftData | Aspetto e comportamento da vero iPhone, come le app di riferimento. Background refresh, fotocamera e notifiche locali disponibili senza aggiunte. Pronta per un futuro App Store. | Non posso eseguirla su Windows. Rimedio: screenshot automatici dal simulatore su GitHub Actions a ogni fase. |
| B | Flutter | Posso eseguirla anche su Windows. | Aspetto meno nativo. Background e scanner passano per plugin meno affidabili. |
| C | Web app (come TVfrog) | Semplice. | Non produce un IPA vero, niente aggiornamenti in background. Scartata. |

Stefano e Andrea hanno scelto **A**.

## 5. Funzioni

### 5.1 Sezioni e stati

| Sezione | Stati | Campi inseriti a mano (diventano anche filtri) |
|---|---|---|
| Books | Unread · Being Read · Read | Authors, Series, Volume, Language |
| Comics | Unread · Being Read · Read | Authors, Series, Volume, Language |
| Mangas | Unread · Being Read · Read | Authors, Series, Volume, Language |
| Movies | Didn't Watch · Watched | Directors, Actors |
| TV Shows | Didn't Watch · Watching · Watched | Directors, Actors |
| Videogames | Upcoming · Backlog · Playing · Played | Platform, Region (PAL · NTSC · JAPAN · nessuna) |

Campi comuni a tutti gli elementi: **Title**, **Year** e **Cover**, tutti sempre modificabili a mano. Ci sono anche **Notes** (testo libero opzionale, scelta mia: BookBuddy aveva una nota) e la **data di aggiunta**, usata per l'ordinamento.

**Year** contiene un anno (es. 2027) oppure **TBA**, che vuol dire "anno non ancora annunciato". TBA è solo un valore dell'anno, mai uno stato. Per le serie l'anno è quello del primo episodio. Mese e giorno non si salvano e non si mostrano. Le date esatte degli episodi esistono solo dentro l'app, per il calendario.

**Stato delle serie TV** (scelta mia): lo stato è **salvato**, non ricalcolato di continuo, e lo decide Stefano. L'app lo cambia da sola solo in due casi, entrambi provocati da un gesto di Stefano:
- spunta il primo episodio di una serie **Didn't Watch** → diventa **Watching**;
- spunta l'ultimo episodio uscito di una serie **conclusa** → diventa **Watched**.

Gli aggiornamenti in background **non cambiano mai lo stato** di una serie.

Quando Stefano imposta lo stato a mano:
- **Watched** → l'app segna come visti tutti gli episodi già usciti;
- **Didn't Watch** → chiede se togliere anche le spunte agli episodi;
- **Watching** → le spunte restano come sono.

### 5.2 Navigazione (scelta mia, sul modello di BookBuddy e MovieBuddy)

- **Home:** elenco delle 6 sezioni, ognuna con il numero di elementi, più l'ingresso a **Settings**. In alto c'è una ricerca in tutto il catalogo.
  - Segue le linee guida grafiche Apple (HIG) di iOS 26/27: spaziature e stili di sistema.
- **Sezione:** griglia di copertine come negli screenshot. Si può ordinare per titolo, anno o data di aggiunta. I filtri sono per stato, anno e per i campi a mano della sezione, ciascuno con il conteggio (come "Directors", "Author" e "Date Published" negli screenshot). Il pulsante **+** apre l'aggiunta.
  - Gli elementi senza copertina appaiono come riquadro grigio con titolo e autore, come in BookBuddy.
- **TV Shows** ha in più due viste, sul modello di TVfrog. Entrambe mostrano **solo le serie in stato Watching**: è lo stato Watching a fare da "Following". Le serie Didn't Watch e Watched non compaiono.
  - **Watchlist:** le serie Watching con episodi usciti e non ancora visti. Per ognuna si vedono il prossimo episodio (es. "S01E18 · +29 left") con il suo titolo e il pulsante ✓ per segnarlo visto.
  - **Upcoming:** il prossimo episodio in uscita di ogni serie Watching, con "in N days" (o "TBA" se la data non c'è).
  - Scelta mia: una **notifica locale** il giorno in cui esce un episodio di una serie Watching. Si può disattivare in Settings.
- **Scheda di un elemento:** copertina grande, titolo, anno, pulsanti di stato e campi a mano. Per le serie ci sono le stagioni a tendina con il ✓ su ogni episodio e su ogni stagione intera. Ci sono anche i pulsanti per modificare, cambiare copertina, "Refresh from online" ed eliminare.
- **Settings:** chiavi API, Import, Export, stato dell'ultimo aggiornamento in background.

### 5.3 Aggiunta di un elemento

1. **+** apre la ricerca online della sezione, oppure la scansione ISBN (Books, Comics, Mangas), oppure **"Add manually"**.
2. Dalla ricerca arrivano **solo titolo, anno e copertina**. Per i giochi arriva anche l'elenco delle piattaforme, che però serve solo per la scelta. Sotto i risultati non compaiono altri dati da importare.
3. Stefano può modificare titolo e anno prima di salvare.
4. **Videogames:**
   - dopo la scelta del gioco compaiono come pulsanti **le piattaforme su cui è uscito**, più **"Other…"** con l'elenco completo. Una scheda ha una sola piattaforma; se lo stesso gioco è su due console, si aggiunge due volte;
   - poi si sceglie la **regione**. Se IGDB ha il **titolo ufficiale** per quella regione, il titolo diventa quello. Esempio: *Another Code: Two Memories* + NTSC → *Trace Memory*. Per JAPAN si usa sempre la traslitterazione in caratteri latini (rōmaji, es. *Gyakuten Kenji 2*), mai kana o kanji. Le traduzioni dei fan non si usano mai;
   - se il titolo regionale non c'è, compare un avviso: *"No official title found for region JAPAN — kept '…'. Tap to edit."*;
   - se il gioco non è ancora uscito, lo stato proposto è **Upcoming** con l'anno annunciato oppure TBA; altrimenti è **Backlog**.
5. **TV Shows:** al salvataggio l'app scarica anche l'elenco completo degli episodi.
6. **Titoli** (decisione del 2026-12-13): *Books, Comics e Mangas* tengono **esattamente il titolo che restituisce la fonte ISBN**, in qualunque lingua; *Movies e TV Shows* usano il **titolo internazionale (inglese) di TMDB**; *Videogames*: JAPAN → titolo ufficiale in **rōmaji** soltanto, PAL/NTSC → titolo ufficiale regionale (invariato). L'aggiunta manuale è sempre possibile in ogni sezione.
7. Duplicati: se esiste già un elemento con lo stesso collegamento online (per i giochi anche con la stessa piattaforma), l'app avvisa e chiede se aggiungerlo lo stesso. Questa è una scelta mia.

### 5.4 Fonti online

| Sezione | Fonte | Chiave |
|---|---|---|
| Movies | TMDB | sì (token personale di Stefano) |
| TV Shows: ricerca e copertine | TMDB | sì |
| TV Shows: episodi e aggiornamenti | **TVmaze** (la stessa di TVfrog) | no |
| Videogames | IGDB (Twitch) | sì (Client ID + Secret) |
| Comics | Open Library, con Google Books come riserva (ISBN o titolo) | no |
| Mangas | Open Library, con Google Books come riserva (ISBN o titolo) | no |
| Books e ISBN | Open Library, con Google Books come riserva | no |

- Le chiavi si inseriscono in **Settings** e vengono salvate nel Keychain. Non sono mai nel codice né nell'IPA.
- Senza chiave, la ricerca di quella sezione mostra "Add your API key in Settings", mentre l'aggiunta manuale funziona sempre.
- Ogni fonte sta dietro un'interfaccia comune (`MetadataProvider`). Così la futura versione App Store potrà cambiare fornitore senza toccare il resto dell'app.

### 5.5 Copertine

- Ogni copertina viene salvata **come file sul telefono** (scelta mia: JPEG, lato massimo circa 1000 px).
- **Le copertine non vengono mai sostituite in automatico.**
- Cambio manuale in tutte le sezioni da tre fonti: **Galleria foto**, **app File**, oppure **copertine alternative online** (per le serie anche i poster delle singole stagioni da TMDB).
- Le copertine importate restano quelle attuali (es. American Horror Story mantiene il poster dell'ultima stagione).

### 5.6 Aggiornamenti automatici

- **Le liste mostrano sempre i dati salvati.** Nessuna schermata chiama internet quando si apre.
- **Background refresh di iOS** (`BGAppRefreshTask`), circa una volta al giorno, solo con internet. Lo stesso controllo parte all'apertura dell'app se l'ultimo ha più di 24 ore, senza bloccare l'interfaccia. C'è anche il pull-to-refresh manuale.
- **Serie TV:**
  - una sola chiamata `TVmaze /updates/shows?since=day` (o `week`, se l'ultimo controllo è più vecchio);
  - per le serie salvate che risultano cambiate e non sono concluse, si riscarica solo l'elenco episodi;
  - le serie concluse non vengono più controllate.
- **Giochi Upcoming:** controllo leggero su IGDB, al massimo una volta alla settimana.
  - **Anno annunciato** (TBA → 2027): l'anno si aggiorna e il gioco resta Upcoming. Banner: *"Game X — release year announced: 2027"*.
  - **Gioco uscito:** passa da solo a **Backlog**. Banner a schermo intero: *"Game X is out! Moved to Backlog."*
- I banner vengono messi in coda e mostrati all'apertura successiva dell'app, oltre a una **notifica locale** iOS. La notifica locale è una scelta mia: funziona senza server.
- **Gli aggiornamenti cambiano solo:** episodi (titoli, numeri, date), anno degli elementi Upcoming o TBA, passaggio Upcoming → Backlog e anno di una serie ancora TBA. Non toccano mai titoli, copertine o campi inseriti a mano.

### 5.7 Avvisi quando qualcosa non va

Un solo meccanismo di avvisi per tutte le anomalie:
- titolo regionale non trovato;
- copertina non scaricata;
- serie non trovata su TVmaze;
- chiave API mancante o non valida;
- import con problemi;
- elementi della migrazione non collegati.

Gli avvisi sono pop-up e restano in una lista in Settings ("Issues") finché non vengono risolti o chiusi.

### 5.8 Import ed export

- **Export:** un file `.zip` con `catalog.json` (formato con numero di versione) e la cartella `covers/<id>.jpg`. Si condivide con il foglio di condivisione di iOS (File, AirDrop…).
- **Import:** legge lo stesso `.zip`. Scelta mia: chiede se **sostituire** l'intero catalogo o **unire** i dati, saltando i duplicati.
- Lo stesso formato serve sia per la migrazione iniziale sia come backup.

### 5.9 Migrazione iniziale (una volta sola)

Uno script di conversione, che scrivo io e che sta nella repo in `tools/migration/`, legge i file in `Desktop\Content\backup\` e produce un `.zip` da importare. Il codice dello script è pubblico; i dati restano fuori dalla repo.

- **BookBuddy** (`.backup`, cioè SQLite con le copertine): Category → Books, Comics o Mangas. Read → Read, Unread → Unread. Vengono portati anche autori, serie, volume, lingua, anno, note e data di aggiunta.
- **MovieBuddy** (`.backup` SQLite con le copertine): Movie → Movies, TV Show → TV Shows. Watched e Not Watched diventano Watched e Didn't Watch. Vengono portati registi e attori se presenti, anno (per le serie il First Air Year), data di aggiunta e copertina.
- **Inventory** (`games.csv` + cartella copertine):
  - stati: wishlist → Upcoming, backlog → Backlog, playing → Playing, completed → Played;
  - le piattaforme vengono convertite in nomi leggibili (es. `3ds` → "Nintendo 3DS");
  - regioni: PAL, NTSC, JAPAN;
  - l'anno viene preso da `releaseDate`.
- **Serie TV:**
  - ognuna viene collegata a TVmaze tramite il codice IMDb, che si ottiene dal codice TMDB, e si scaricano gli episodi;
  - le serie **Watched** entrano con tutti gli episodi visti;
  - le serie di TVfrog sono **26 in tutto**, e sono tutte già in MovieBuddy: sono le 26 con "Loaned To = Watching". Il collegamento si fa tramite il codice TVmaze ottenuto da MovieBuddy, con il titolo come controllo, perché alcuni titoli differiscono leggermente (es. "Fionna & Cake" / "Fionna and Cake"). Tutte entrano come **Watching**:
    - 10 hanno episodi arretrati: sono visti gli episodi fino a quello indicato come prossimo nella Watchlist di TVfrog (`TVFROG_20261212.json`);
    - 16 non hanno arretrati: sono visti tutti gli episodi già usciti;
  - lo script non crea serie nuove. Se una serie di TVfrog non si ritrova in MovieBuddy, finisce in "Unmatched".
- **Valori presenti nei backup** (verificati): BookBuddy ha solo Read e Unread; MovieBuddy solo Watched e Not Watched; Inventory solo wishlist, backlog, playing e completed. Qualunque altro valore, se dovesse comparire, finisce in Issues e non viene mai mappato a caso.
- **Verifica "niente perso":** lo script stampa i conteggi per sezione e per stato, prima e dopo la conversione (233 BookBuddy, 1.336 MovieBuddy, 525 Inventory), e il numero di copertine. I conteggi devono coincidere.
- **Giochi Upcoming** (12): vengono collegati a IGDB, così si aggiornano da soli.
- Gli elementi inseriti a mano nelle vecchie app vengono importati così come sono, anche quelli con solo il titolo.
- **Niente collegamenti tirati a indovinare:** quello che non si collega con certezza finisce in un elenco "Unmatched" mostrato in Issues, e lo controlla Stefano.
- Il titolo rovinato "Pok�mon" viene corretto prendendo il valore dal database SQLite.

## 6. Architettura (decisa)

- Swift 6, SwiftUI, **SwiftData**, iOS 26+ (deployment target 26.0), compilato con l'Xcode più recente disponibile su GitHub Actions.
- Progetto Xcode generato con **XcodeGen** da `project.yml`, così su Windows non si modificano file `.pbxproj`.
- Scanner ISBN: `VisionKit.DataScannerViewController`.
- Rete: `URLSession` con async/await. Ogni `MetadataProvider` ha test basati su risposte reali registrate (fixture JSON).
- **CI con GitHub Actions su macOS:**
  - genera il progetto;
  - esegue i test unitari e di interfaccia nel simulatore;
  - salva gli **screenshot** delle schermate principali come artifact;
  - compila l'**IPA non firmato** (`CODE_SIGNING_ALLOWED=NO`, cartella `Payload/` compressa);
  - alla fine di ogni fase pubblica una **GitHub Release** con l'IPA allegato.
- Bundle ID: `com.nowfrog.contentmanager` (scelta mia).

## 7. Fasi (ognuna termina con test, revisione, screenshot e un IPA)

1. **Fondamenta:** progetto, CI, IPA installabile, Home con le 6 sezioni vuote, Settings. Serve a verificare che l'installazione con Sideloadly funzioni.
2. **Catalogo locale:** modello dati, griglia, scheda, aggiunta e modifica manuale, stati, filtri, ordinamento, cambio copertina da Galleria o File.
3. **Import, export e migrazione:** formato `.zip`, script di conversione, import dei dati reali di Stefano.
4. **TV Shows come TVfrog:** episodi, ✓ per episodio e stagione, Watchlist, Upcoming, stato calcolato.
5. **Ricerca online:** tutte le fonti, scanner ISBN, piattaforma e regione dei giochi con titolo regionale, copertine alternative, avvisi.
6. **Aggiornamenti automatici:** background refresh, TVmaze updates, giochi Upcoming, banner e notifiche.
7. **Rifinitura e caccia ai bug finale:** prestazioni con oltre 2.000 elementi, casi limite, revisione completa.

Si passa alla fase successiva solo dopo l'ok di Stefano sull'IPA.

## 8. Lasciato al builder

- La struttura interna di cartelle e moduli, e i nomi dei tipi.
- La forma esatta di `catalog.json`, purché abbia un numero di versione e contenga tutto ciò che descrive la sezione 5.
- Le dimensioni della griglia e i dettagli grafici, seguendo lo stile degli screenshot in `Desktop\Content\screenshots\` (tema scuro, griglia a 3 colonne).
- La strategia di cache e paginazione per tenere fluide liste di oltre 1.000 elementi.
