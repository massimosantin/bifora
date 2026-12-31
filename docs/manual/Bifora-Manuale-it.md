# Bifora – Manuale d'uso

*Ultimo aggiornamento: 28 dicembre 2026*

## 1. Introduzione

Bifora è un file manager "ortodosso" per macOS: due pannelli affiancati, una riga di comando sotto di essi e ogni operazione a portata di tastiera. Per tasti e comportamento segue soprattutto Total Commander, adattato alle convenzioni del Mac, e prende spunto anche da Norton Commander, Midnight Commander e FAR Manager.

È un'app nativa scritta in Swift con AppKit; l'unica parte di terzi è Sparkle, che la tiene aggiornata. L'interfaccia è disponibile in italiano e in inglese.

### Che cosa fa

- Due pannelli con schede; ogni scheda ricorda la propria cartella, il cursore, la selezione, l'ordinamento e la cronologia.
- Copia, sposta, rinomina, elimina e Cestino, con operazioni che possono proseguire in secondo piano.
- Archivi (zip, tar, 7z e altri) che si aprono come cartelle, con compressione ed estrazione.
- Ricerca dei file per nome, contenuto, dimensione e data.
- Una riga di comando che usa il tuo `zsh` e un terminale a un tasto di distanza.
- Git integrato: stato di ogni file, stage, differenze, commit, modifiche scartate, cronologia, branch, merge, stash, tag, remote e worktree, il confronto con qualsiasi branch o commit, e i conflitti di merge risolti uno alla volta.
- Cartelle di un server via SFTP, e i file dei contenitori Docker e Podman, in un pannello come tutte le altre.
- Temi di colori, già pronti o tuoi, chiari e scuri, e i font che preferisci.
- Strumenti per sviluppatori: un visualizzatore con i colori della sintassi, il confronto dei file, il tuo editor su F4, la ricerca nel testo dei file, Vai al file, la rinomina multipla e i checksum.
- Aiuti per lavorare con gli agenti AI: file copiati come contesto per un modello linguistico, un agente avviato nella cartella, Bifora come server MCP e un avviso prima che i segreti escano dal Mac.
- I comandi del progetto presi da `package.json`, dai Makefile e da altri file di progetto, e comandi personali.
- Un comando `bifora`, per aprire in un pannello una cartella del terminale.
- Che cosa occupa spazio sul disco, e la pulizia delle cartelle di build.
- Aggiornamenti che si installano da soli, firmati da Bifora.

### Requisiti

- macOS 14 (Sonoma) o successivo.
- `git`, per le funzioni Git. Lo installano Xcode o i Command Line Tools di Apple; senza, il resto di Bifora funziona e Impostazioni → Per sviluppatori → Git segnala che manca.
- Per il resto, gli strumenti che usi già, se sono installati: `ssh` e `sftp` di macOS per i server, il tuo editor, il tuo agente e gli strumenti dei tuoi progetti (npm, make, swift, cargo…).
- Per compilare dai sorgenti: un'installazione completa di Xcode. I soli Command Line Tools non bastano.

### Compilazione e avvio

Dalla cartella del progetto, compila e apri l'app:

```bash
Scripts/build-app.sh --run
```

Il comando compila la configurazione release in `build/Bifora.app` con una firma ad hoc e la apre. `Scripts/build-app.sh debug` compila invece la configurazione di debug. Per tenerla, copia `Bifora.app` nella cartella Applicazioni.

Poiché la firma è ad hoc, dopo ogni ricompilazione macOS chiede di nuovo i permessi già concessi (Scrivania, Documenti, rete locale). Per evitarlo esegui una volta `Scripts/make-signing-identity.sh`: crea un certificato autofirmato nel portachiavi di login, e da allora ogni build è firmata con quello e conserva i permessi. Concedili: senza, i pannelli non possono elencare quelle cartelle. Per sentirtelo chiedere una volta sola, e non cartella per cartella, dai a Bifora l'accesso completo al disco: Impostazioni → Per sviluppatori → File → **Accesso ai file** dice come stanno le cose e apre quell'elenco di Impostazioni di Sistema; accendi Bifora lì, poi chiudilo e riaprilo.

### Tenere Bifora aggiornato

**Bifora → Controlla aggiornamenti…** cerca una nuova versione. Al secondo avvio Bifora chiede se da allora cercarle da solo; Impostazioni → Aggiornamenti cambia quella risposta, e può fargli scaricare e installare gli aggiornamenti senza chiedere. Una nuova versione viene mostrata con le sue note; il pulsante di installazione la scarica, controlla che porti la firma di Bifora e riavvia Bifora sulla nuova versione. Una versione senza quella firma non viene mai installata.

Una copia scaricata da GitHub è firmata con un certificato di Bifora, non con uno rilasciato da Apple, e non è autenticata, quindi macOS ne blocca il primo avvio. Aprila una volta, poi scegli **Apri comunque** in Impostazioni di Sistema → Privacy e sicurezza; oppure togli il contrassegno di quarantena nel Terminale:

```bash
xattr -dr com.apple.quarantine /Applications/Bifora.app
```

Una copia compilata da te dai sorgenti si aggiorna allo stesso modo; una build avviata dal terminale (`swift run`) no.

### Dove Bifora conserva il suo stato

Impostazioni, segnalibri, schede, cartelle e disposizione della finestra stanno nel dominio di preferenze `it.santin.Bifora` e vengono ripristinati all'avvio successivo.

### Convenzioni

Nel manuale i nomi dei tasti sono abbreviati così: **Cmd** (⌘), **Opzione** (⌥), **Ctrl** (⌃), **Maiusc** (⇧), **Invio** (↩), **Canc** per la cancellazione in avanti (⌦) e **Backspace** per quella all'indietro (⌫). I nomi di menu e pulsanti sono quelli dell'interfaccia italiana.

## 2. La finestra principale

La finestra è una cornice con due aperture: un pannello sinistro e uno destro, ognuno con le sue schede, e sotto una riga di comando e una barra di pulsanti in comune. Un solo pannello alla volta è attivo; Tab passa all'altro.

![La finestra principale di Bifora con due pannelli; nel pannello sinistro due elementi sono selezionati in rosso](images/it/main-window.png)

*La finestra principale. Il pannello sinistro è attivo, con due elementi selezionati (in rosso) e il cursore su bilancio.xlsx; la riga di stato conta la selezione.*

Dall'alto in basso la finestra contiene:

1. **Barra strumenti** – pulsanti per i comandi più usati. Vista → Mostra barra strumenti la nasconde; Vista → Personalizza barra strumenti… la modifica.
2. **Intestazione del pannello** (una per pannello) – il menu dei luoghi e la stella dei segnalibri, ognuno su un suo colore per staccarli dalle schede (l'aspetto si sceglie in Impostazioni → Aspetto), la fila delle schede con il pulsante **+** e il percorso della cartella mostrata. Dentro un repository git l'intestazione mostra anche il branch, con i commit da inviare e da ricevere.
3. **Elenco dei file** – una riga per elemento, con le colonne Nome, Est., Dimensione e Modificato, più una colonna Git dentro un repository. La prima riga, `..`, porta alla cartella superiore. Un valore troppo lungo per la sua colonna finisce con `…`: fermaci sopra il mouse per leggerlo intero.
4. **Riga di stato** (una per pannello) – quanti file e cartelle contiene la cartella e la loro dimensione totale, oppure, se ci sono file selezionati, "Selezionati *n* di *m* — *dimensione* di *dimensione*". Mostra anche lo spazio libero sul volume.
5. **Terminale** – un vero terminale sotto i pannelli, dove gira la riga di comando (Ctrl+O lo mostra o lo nasconde); l'output dei comandi di progetto e personali ha un pannello a parte (Ctrl+Maiusc+O).
6. **Riga di comando** – un prompt `zsh` nella cartella del pannello attivo (sezione 9).
7. **Barra dei tasti funzione** – F2 Aggiorna, F3 Visualizza, F4 Modifica, F5 Copia, F6 Sposta, F7 Nuova cartella, F8 Elimina. Ognuno è anche un pulsante cliccabile. Il clic destro (o Ctrl+clic) su un pulsante elenca cosa fa il suo tasto da solo e insieme a Maiusc, Opzione, Ctrl e Cmd, per esempio Rinomina (Maiusc+F6) e Ordina per dimensione (Ctrl+F6) su F6; scegli una voce per eseguirla. Mentre tieni premuto Maiusc o Opzione i pulsanti mostrano cosa fanno i tasti con quel modificatore (F6 Rinomina, F8 Elimina definitivamente…) e il clic esegue quello; i tasti che non fanno nulla appaiono attenuati.

### Pannello attivo e pannello inattivo

I comandi agiscono sul pannello **attivo**: sui file selezionati o, se non ce ne sono, sul file sotto il cursore. Copia e sposta mandano i file nella cartella del pannello **inattivo**. Fai clic in un pannello o premi Tab per renderlo attivo.

### Schede

Ogni pannello può contenere più schede. Una scheda ricorda la propria cartella, il cursore, la selezione, l'ordinamento e la cronologia avanti/indietro, e legge la sua cartella solo la prima volta che viene mostrata. Il titolo di una scheda è il nome della sua cartella o, su una cartella nei segnalibri, il nome del segnalibro (salvo disattivarlo in Impostazioni → Segnalibri); sulla cartella di un'unità cloud è il nome del servizio (**OneDrive** per `OneDrive-Personal`). Il suggerimento mostra sempre il percorso completo.

| Azione | Tasto |
| --- | --- |
| Nuova scheda sulla stessa cartella | Cmd+T |
| Apri la cartella sotto il cursore in una nuova scheda | Cmd+Invio |
| Chiudi la scheda | Cmd+W |
| Chiudi le altre schede | Opzione+Cmd+W |
| Riapri l'ultima scheda chiusa | Maiusc+Cmd+T |
| Scheda successiva / precedente | Ctrl+Tab / Ctrl+Maiusc+Tab |

Trascina una scheda lungo la barra per metterla in un altro punto fra le schede; una linea mostra dove andrà. Lasciala sulla barra delle schede dell'altro pannello per spostarla lì, in quel punto, con la sua cartella e il suo ordinamento; tieni premuto **Opzione** mentre la lasci per copiarla invece. L'unica scheda di un pannello viene sempre copiata, perché un pannello ne tiene sempre una.

Con il tasto destro su una scheda puoi duplicarla, aprirla o spostarla nell'altro pannello, copiarne il percorso, chiuderla, chiudere le altre o quelle alla sua destra, o riaprire l'ultima chiusa. Schede, cartelle e disposizione della finestra tornano all'avvio successivo.

### Menu

Ogni comando è nella barra dei menu con la sua scorciatoia:

| Menu | Che cosa contiene |
| --- | --- |
| File | Apri, Visualizza, Confronta file, Modifica, Nuova cartella, Nuovo file, Copia, Sposta, Rinomina, Rinomina multipla, Cestino ed Elimina, il sottomenu **Archivio** (Comprimi, Estrai) e **Copia negli appunti** (Copia percorso, Copia come contesto), Mostra nel Finder |
| Composizione | Annulla, Taglia, Copia, Incolla, Seleziona tutto, per i campi di testo |
| Selezione | Seleziona e deseleziona per modello, inverti, seleziona tutto |
| Vista | Aggiorna, file nascosti, modifiche evidenziate, ordinamento, dimensioni delle cartelle, barra strumenti |
| Pannelli | Le schede, Riapri la scheda chiusa, Cambia pannello, Scambia pannelli, Destinazione = origine |
| Strumenti | Cerca file, Cerca nel testo, Confronta e Sincronizza cartelle, Cosa occupa spazio, Pulisci le cartelle di build, Checksum, collegamenti simbolici, bit di esecuzione |
| Comandi | La riga di comando, l'output, Comandi personali, Comandi del progetto, il terminale e l'agente |
| Git | Il repository del pannello attivo (sezione 8); c'è quando le funzioni git sono attive |
| Vai | Luoghi, cronologia, Vai alla cartella, Vai al file, server SFTP, segnalibri |
| Finestra | Contrai, Ridimensiona, Operazioni in corso, Porta tutto in primo piano |
| Aiuto | Il manuale (Cmd+?), Scorciatoie da tastiera, Novità di questa versione, Bifora su GitHub, Segnala un problema, Riconoscimenti (le licenze di ciò che Bifora usa) |

**Aiuto → Scorciatoie da tastiera** elenca tutti i tasti dei menu, con il menu in cui stanno, e quelli dell'elenco dei file; scrivi nel suo campo per trovare un comando o un tasto. **Aiuto → Manuale di Bifora** apre questo manuale, il PDF che sta dentro l'app, nella lingua dell'interfaccia, con l'app che apre i PDF (Anteprima, se non l'hai cambiata); una copia senza il PDF apre invece il manuale su GitHub. Il campo di ricerca in cima al menu Aiuto, aggiunto da macOS, trova qualsiasi voce dei menu per nome.

### Menu col tasto destro

Il tasto destro (o Ctrl-clic) apre un menu di ciò che serve dove clicchi:

| Dove | Che cosa offre |
| --- | --- |
| Un file o una cartella | Apri, Apri in una nuova scheda, Apri nell'altro pannello, **Apri con** (le applicazioni che aprono il file, prima la solita), Visualizza, **Anteprima nell'altro pannello** (con la spunta quando è attiva), Modifica, Confronta file, le operazioni sui file, Comprimi o Estrai, un sottomenu **Git** dentro un repository, **Comandi personali**, Mostra nel Finder, Copia percorso, Copia come contesto, Calcola la dimensione di una cartella, Checksum di un file |
| La parte vuota di un elenco, o `..` | Nuova cartella, Nuovo file, Incolla, Aggiorna, Ordina, Mostra file nascosti, Apri il Terminale qui, Avvia l'agente qui, Calcola le dimensioni delle cartelle, Cosa occupa spazio, Copia il percorso della cartella, Mostra la cartella nel Finder, Aggiungi ai segnalibri |
| Il percorso sopra un pannello | Tutte le cartelle in cui sta, fino al disco (su un server, fino a `/`): scegline una per andarci; tenendo premuto **Opzione** si apre nell'altro pannello. Poi Copia il percorso della cartella, Apri nell'altro pannello, Apri il Terminale qui, Mostra la cartella nel Finder, Aggiungi ai segnalibri |
| Il branch sopra un pannello | Stato, Mostra file modificati, Commit, Fetch, Pull, Push, Branch |
| Una scheda | Vedi Schede, sopra |
| Un commit di una cronologia | Apri il commit, Mostra differenze, Apri sul sito del remote, Nuovo branch da qui, Nuovo tag qui, cherry-pick, revert, Copia l'hash, Copia il messaggio |
| La riga di comando | Oltre a Taglia, Copia e Incolla: **Cronologia** con i comandi eseguiti di recente, Inserisci nome del file, percorso o cartella corrente, Esegui nel Terminale, Svuota la riga |
| Il pannello dell'output | Copia tutto, Salva l'output…, Ripeti il comando, Interrompi, Cancella output |
| Il visualizzatore | Apri nell'editor a questa riga, Copia percorso e riga, Vai alla riga…, Cerca… |
| Confronta file | Apri questo lato nell'editor, differenza successiva e precedente, Scambia i lati |
| Cerca nel testo | Apri nell'editor, Visualizza, Mostra nel pannello, Copia percorso, Copia percorso e riga |
| Cerca file | Vai al file, Visualizza, Modifica, Mostra nel Finder, Copia percorso |
| La finestra Stato di Git | Vai al file, Aggiungi allo stage, Togli dallo stage, Scarta le modifiche, Copia percorso |
| Un tasto della barra dei tasti funzione | Che cosa fa il tasto da solo e con Maiusc, Opzione, Ctrl e Cmd |
| L'intestazione delle colonne | Le colonne da mostrare |

Nel visualizzatore e in Confronta file il tasto destro sposta prima il cursore dove hai cliccato, così «questa riga» è la riga sotto il puntatore.

### Trascinamento

Trascina i file da un pannello all'altro, oppure tra Bifora e il Finder o altre app. Un trascinamento che parte da un file selezionato porta con sé tutti i selezionati, e l'icona sotto il puntatore mostra quanti sono; se parte da un file non selezionato porta solo quello.

### L'icona nel Dock

Un clic destro (o un clic lungo) sull'icona di Bifora nel Dock apre un menu che funziona anche quando Bifora è dietro altre finestre; ogni scelta lo porta in primo piano.

- **Cosa succede**: le copie e gli spostamenti in corso in secondo piano, con il punto a cui sono arrivati (sceglierne uno mostra il pannello Operazioni in corso), e il repository del pannello attivo: branch, modifiche, commit da inviare o da ricevere (sceglierlo apre la finestra Stato). La sezione compare solo quando c'è qualcosa da mostrare.
- **Apri**: **Nuova finestra di Bifora** avvia un altro Bifora accanto a questo; **Nuova scheda a sinistra** o **a destra** apre una scheda sulla cartella mostrata da quel lato; **Cartella del Finder in primo piano** apre in una nuova scheda ciò che il Finder sta mostrando (la Scrivania se non c'è nessuna finestra del Finder). La prima volta macOS chiede se Bifora può controllare il Finder; la risposta si cambia in Impostazioni di Sistema → Privacy e sicurezza → Automazione.
- **Vai a**: le ultime dieci **Cartelle recenti**, i **Segnalibri** e le **Posizioni** (le cartelle preferite, i dischi, i server SFTP salvati e usati di recente e i contenitori in esecuzione), poi **Vai alla cartella…**. Una cartella si apre nel pannello attivo; tenendo premuto **Opzione**, nell'altro.

Le cartelle trascinate sull'icona nel Dock si aprono in nuove schede.

## 3. Navigazione

Sposta il cursore con le frecce e premi Invio per aprire ciò che c'è sotto; Backspace torna su. Tutto quello che segue funziona anche dal menu **Vai**.

### Spostare il cursore

| Tasto | Porta a |
| --- | --- |
| Freccia su / giù | Riga precedente / successiva |
| Inizio / Fine | Prima / ultima riga |
| Pag↑ / Pag↓ | Una schermata su / giù |

### Aprire gli elementi

- **Invio** (o doppio clic) su una cartella vi entra. Su un file lo apre con la sua app predefinita.
- Su un link simbolico fa ciò che farebbe su quello a cui il link porta. Una cartella in cui si entra da un link mantiene il percorso del link, quindi **Backspace** torna dove si trova il link.
- Su un archivio (zip, tar, 7z…) Invio lo apre come una cartella (sezione 6).
- Su un'app o un altro pacchetto, Invio la avvia. **Maiusc+Cmd+Freccia giù** o **Ctrl+Pag↓** entra invece nel pacchetto (File → Mostra contenuto pacchetto); su un file, gli stessi tasti lo aprono come archivio (sezione 6).
- **Backspace**, **Cmd+Freccia su**, **Ctrl+Pag↑** o Invio sulla riga `..` portano alla cartella superiore, con il cursore sulla cartella da cui si proveniva.

### Cronologia

Ogni scheda ricorda le cartelle visitate. **Opzione+Freccia sinistra** torna indietro e **Opzione+Freccia destra** va avanti, come in un browser.

### Cartelle recenti (Opzione+Freccia giù)

Vai → **Cartelle recenti…** (**Opzione+Freccia giù**, e anche un sottomenu del menu col tasto destro sul percorso sopra un pannello) elenca le ultime 40 cartelle visitate in qualsiasi pannello e scheda, la più recente per prima, server e contenitori compresi. Scegline una per andarci nel pannello attivo; tenendo premuto **Opzione**, ogni voce la apre nell'altro pannello. **Svuota l'elenco**, in fondo, lo cancella.

### Luoghi standard

| Luogo | Tasto |
| --- | --- |
| Inizio (cartella Inizio) | Maiusc+Cmd+H |
| Scrivania | Maiusc+Cmd+D |
| Documenti | Maiusc+Cmd+O |
| Download | Opzione+Cmd+L |
| Applicazioni | Opzione+Cmd+A |
| Volumi | Maiusc+Cmd+C |
| Radice del disco | Cmd+/ |
| Vai alla cartella… | Maiusc+Cmd+G |

Vai alla cartella… accetta un percorso assoluto, uno relativo al pannello o uno che inizia con `~`. Se il percorso indica un file, il pannello apre la sua cartella con il cursore sul file.

### Menu dei luoghi

Il menu a sinistra nell'intestazione di ogni pannello elenca, come la barra laterale del Finder: dischi e volumi con il loro spazio libero, unità cloud (iCloud Drive, OneDrive, Proton Drive, Google Drive, Dropbox…), cartelle preferite e i file server trovati sulla rete locale. **Opzione+F1** apre quello del pannello sinistro, **Opzione+F2** quello del destro. Un servizio cloud ha il proprio nome, con l'account solo quando ne ha più di uno, e compare una volta sola anche se accanto alla sua cartella c'è un link che vi porta (come quello creato da OneDrive). La scheda del pannello usa lo stesso nome; l'elenco dei file mostra i nomi sul disco.

Scegliendo un volume o un'unità cloud si torna all'ultima cartella vista su di esso. **Connetti al server…** chiede un indirizzo come `smb://server/condivisione`; macOS chiede la password e monta la condivisione, che si apre in quel pannello. Il campo tiene gli ultimi dieci indirizzi che hai scritto: apri l'elenco per sceglierne uno, o comincia a scrivere e lo completa; **Togli dall'elenco** toglie quello mostrato. Un indirizzo che comincia con `https://` (o `http://`) è una cartella WebDAV, montata allo stesso modo: una cartella di Nextcloud o di un NAS, o una raccolta di un server SharePoint, il cui indirizzo si può incollare così come lo mostra il browser. SharePoint Online (`….sharepoint.com`) vuole l'accesso di Microsoft 365, che il WebDAV di macOS non sa fare: sincronizza la raccolta con OneDrive e la trovi tra le unità cloud.

Un server della rete locale apre un sottomenu con le sue condivisioni, lette la prima volta che lo si indica. Scegliendo una condivisione la si monta e la si apre nel pannello; se serve, macOS chiede la password. Un server che mostra le condivisioni solo dopo l'accesso lo dice: **Connetti…**, in fondo al sottomenu, lascia a macOS la richiesta della password e della condivisione.

Nelle cartelle di un servizio cloud, le icone dicono dove si trova un file:

| Segno | Significato |
| --- | --- |
| Nuvoletta blu | Solo nel cloud: macOS scarica il file quando qualcosa lo apre. Su una cartella: il suo elenco non è mai stato letto su questo Mac |
| Spunta verde | Il file è disponibile su questo Mac |

Una cartella già letta non ha segni, perché il contenuto può essere da una parte o dall'altra. Ferma il mouse sull'icona per leggere lo stato. I segni seguono i download entro un paio di secondi, e mostrarli non scarica nulla. «Conserva sempre su questo dispositivo» di OneDrive appare come un qualsiasi file disponibile su questo Mac. Impostazioni → Aspetto (pagina Tema) disattiva i segni.

### Segnalibri

I segnalibri sono un elenco di cartelle condiviso dai due pannelli.

- **Ctrl+D**, o un clic sulla stella nell'intestazione del pannello, mostra l'elenco. Scegline uno per andarci.
- **Cmd+D** aggiunge ai segnalibri la cartella del pannello attivo. La stella piena indica che la cartella mostrata è già un segnalibro; lo stesso menu permette di rimuoverla.
- **Rinomina «nome»…** nello stesso menu dà un altro nome al segnalibro della cartella mostrata; tenendo premuto **Opzione** ogni segnalibro del menu diventa Rinomina, così da lì si può rinominare uno qualsiasi. Un nome vuoto riporta il nome della cartella.
- **Gestisci segnalibri…** (anche in Impostazioni → Segnalibri) aggiunge, rimuove, rinomina e riordina con Sposta su / Sposta giù.
- Una scheda su una cartella nei segnalibri mostra il nome del segnalibro; il suggerimento mostra comunque il percorso completo.

### Lavorare con i due pannelli

| Azione | Tasto |
| --- | --- |
| Cambia pannello | Tab o Maiusc+Tab |
| Scambia le cartelle dei due pannelli | Cmd+U |
| Apri la stessa cartella nell'altro pannello (Destinazione = origine) | Cmd+E |

### Ordinamento e visualizzazione

Fai clic sull'intestazione di una colonna per ordinare in base a essa; un altro clic inverte l'ordine. Da tastiera:

| Ordina per | Tasto |
| --- | --- |
| Nome | Ctrl+F3 |
| Estensione | Ctrl+F4 |
| Data | Ctrl+F5 |
| Dimensione | Ctrl+F6 |

Le cartelle restano sopra i file e la riga `..` resta la prima. **Maiusc+Cmd+.** mostra o nasconde i file nascosti. **F2** o **Cmd+R** rilegge entrambi i pannelli; Bifora si aggiorna comunque da solo quando i file cambiano.

### Filtro rapido (Opzione+Cmd+F)

Vista → **Filtro rapido** apre un campo sopra l'elenco: ciò che scrivi lascia solo i nomi che lo contengono, senza badare a maiuscole e accenti; con `*`, `?` o `;` è un modello, come in Seleziona gruppo (`*.swift;*.ts`). La riga di stato dice quante righe sono nascoste. Le selezioni restano anche sulle righe nascoste, e i comandi agiscono su ciò che vedi. **Esc** nel campo, o di nuovo Opzione+Cmd+F, lo chiude e mostra tutto; anche andare in un'altra cartella lo chiude.

### Dimensione delle cartelle

La colonna Dimensione mostra \<DIR> per le cartelle e \<PKG> per le app e gli altri pacchetti. Premi **Spazio** su una cartella per calcolarne la dimensione; Spazio la seleziona anche (sezione 4).

**Vista → Calcola le dimensioni delle cartelle** (**Opzione+Cmd+Invio**) calcola la dimensione di tutte le cartelle del pannello, una riga alla volta, e alla fine la riga di stato dà il totale. Con l'ordinamento per dimensione, anche le cartelle si ordinano poi per la loro. Per vedere che cosa riempie una cartella, livello per livello, usa Cosa occupa spazio (sezione 11).

## 4. Selezione dei file

Bifora distingue il **cursore** (la riga evidenziata) dalla **selezione** (i file scelti per un'operazione, mostrati in rosso). Un comando agisce sui file selezionati del pannello attivo; se non ce ne sono, agisce sul file sotto il cursore. La riga di stato mostra quanti file sono selezionati e la loro dimensione totale.

### Selezionare un file alla volta

| Tasto | Effetto |
| --- | --- |
| Ins | Seleziona o deseleziona il file sotto il cursore e scende |
| Spazio | Seleziona o deseleziona il file sotto il cursore e scende; su una cartella ne calcola anche la dimensione |
| Maiusc+Freccia giù / Maiusc+Freccia su | Seleziona o deseleziona e scende / sale, per selezionare una serie di file |

### Selezionare per modello

| Comando | Tasto |
| --- | --- |
| Seleziona gruppo… | + del tastierino o Cmd++ |
| Deseleziona gruppo… | − del tastierino o Cmd+− |
| Inverti selezione | \* del tastierino o Cmd+\* |
| Seleziona tutto | Cmd+A |
| Deseleziona tutto | Maiusc+Cmd+A |

Seleziona gruppo… e Deseleziona gruppo… chiedono un modello dei nomi. I modelli usano i caratteri jolly della shell e non distinguono maiuscole e minuscole:

- `*` sta per una sequenza qualsiasi di caratteri, `?` per un solo carattere.
- Più modelli si separano con `;`, per esempio `*.jpg; *.png`.
- `*.*` corrisponde a tutti i file, con o senza estensione.

La riga `..` non viene mai selezionata. La selezione appartiene alla scheda: ogni scheda ha la sua.

### Confrontare i due pannelli (Maiusc+F2)

Strumenti → **Confronta cartelle** confronta per nome gli elenchi dei due pannelli e seleziona in ciascuno:

- ciò che manca nell'altro pannello, file e cartelle;
- il più recente di due file con lo stesso nome (date distanti meno di due secondi contano come uguali);
- entrambi i file quando hanno la stessa data ma dimensioni diverse, ed entrambi gli elementi quando un file in un pannello ha il nome di una cartella nell'altro.

Nelle cartelle presenti in entrambi i pannelli non si guarda dentro: per confrontarne il contenuto c'è Sincronizza cartelle (capitolo 5). I nomi corrispondono senza badare a maiuscole e minuscole quando uno dei due volumi non le distingue, come di solito i volumi di macOS. Quando non c'è nessuna differenza, un messaggio dice che i pannelli hanno gli stessi file.

È una selezione come le altre: **F5** in ciascun pannello copia poi dall'altra parte ciò che manca o è più recente.

## 5. Operazioni sui file

Ogni operazione agisce sui file selezionati del pannello attivo, o sul file sotto il cursore se non c'è selezione. Copia e sposta propongono come destinazione la cartella dell'altro pannello.

| Operazione | Tasto | Note |
| --- | --- | --- |
| Copia | F5 | Nell'altro pannello o in qualsiasi percorso scritto |
| Sposta/Rinomina | F6 | Sposta; con un solo file e un nome nuovo, lo rinomina |
| Rinomina | Maiusc+F6 | Rinomina sul posto il file sotto il cursore |
| Nuova cartella | F7 | Crea una cartella nel pannello attivo |
| Nuovo file | Maiusc+F4 | Crea un file vuoto e lo apre nel tuo editor |
| Sposta nel Cestino | F8, Canc o Cmd+Backspace | Chiede prima conferma |
| Elimina definitivamente | Maiusc+F8 o Maiusc+Canc | Non si può annullare |
| Copia i file negli appunti | Cmd+C | Come nel Finder |
| Incolla i file dagli appunti | Cmd+V | Li copia nel pannello attivo |
| Copia percorso | Opzione+Cmd+C | I percorsi completi, uno per riga |
| Copia come contesto | Opzione+Maiusc+Cmd+C | I file con il loro contenuto, per un modello linguistico (sezione 12) |
| Mostra nel Finder | Maiusc+Cmd+R | Seleziona l'elemento in una finestra del Finder |
| Rinomina multipla… | Ctrl+M | Rinomina insieme molti file secondo un modello |
| Crea collegamento simbolico… | Ctrl+Maiusc+F5 | Un collegamento all'elemento, nella cartella dell'altro pannello |

### Copiare e spostare

1. Seleziona i file, o metti il cursore su uno di essi.
2. Premi **F5** per copiare o **F6** per spostare. Una finestra mostra che cosa verrà copiato e propone la cartella dell'altro pannello.
3. Correggi la destinazione se serve e premi **Invio** (o fai clic su Copia / Sposta). Premi **Opzione+Invio**, o fai clic su **In secondo piano**, per eseguirla in secondo piano.

Come viene interpretata la destinazione:

- È una cartella **in cui** copiare quando termina con `/`, quando è una cartella esistente, o quando si copia più di un file.
- Altrimenti, con un solo file, è il suo nuovo nome completo: F6 con un nome nuovo rinomina, o sposta e rinomina.
- I percorsi relativi partono dalla cartella del pannello attivo e `~` indica la cartella Inizio.
- Una cartella non può essere copiata o spostata dentro sé stessa, nemmeno attraverso un link simbolico o con maiuscole diverse.

Sullo stesso volume la copia viene clonata quando il file system lo permette (APFS): è istantanea e non occupa spazio in più.

### Quando un file esiste già

Se nella destinazione c'è un file con lo stesso nome, Bifora mostra entrambi, con dimensione e data, e chiede:

| Pulsante | Effetto |
| --- | --- |
| Sovrascrivi | Sostituisce questo file |
| Sovrascrivi tutti | Sostituisce questo e tutti i casi successivi |
| Salta | Lascia questo file com'è |
| Salta tutti | Lascia com'è ogni caso successivo |
| Annulla | Interrompe l'operazione |

Quando un elemento non può essere copiato, per esempio un socket o un dispositivo, la finestra di errore offre Salta, Salta tutti o Annulla; l'operazione prosegue con l'elemento successivo, a meno che tu non annulli.

### Rinomina e Nuova cartella

**Maiusc+F6** chiede il nuovo nome con selezionato solo il nome di base, così l'estensione resta se non la cambi. Un nome non può contenere `/`.

Con il mouse, premi un file o una cartella e tieni fermo il pulsante per un momento (meno di un secondo): il nome si apre in un campo sopra la riga, con selezionato il nome di base. **Invio** rinomina; **Esc**, o un clic in qualsiasi altro punto, lascia il nome com'era. Se muovi il mouse tenendo premuto, l'elemento si trascina come sempre. Funziona anche sui luoghi remoti, non negli archivi né in una cronologia.

**F7** chiede un nome. Un percorso come `a/b/c` crea anche le cartelle intermedie. Un nome che esiste già è rifiutato.

### Rinomina multipla (Ctrl+M)

File → **Rinomina multipla…** rinomina insieme i file selezionati, o tutti i file dell'elenco se non c'è selezione. Il nome nuovo si compone con due maschere, una per il nome e una per l'estensione, dove questi segnaposto stanno per parti del nome vecchio:

| Segnaposto | Sta per |
| --- | --- |
| `[N]` | Il nome, senza l'estensione |
| `[N1-3]` | Le lettere da 1 a 3 del nome |
| `[N4-]` | Il nome dalla quarta lettera in poi |
| `[E]` | L'estensione |
| `[C]` | Un contatore: inizio, passo e cifre si scelgono sotto le maschere |
| `[P]` | Il nome della cartella in cui sta il file |
| `[Y]-[M]-[D]` | La data di modifica del file |
| `[h].[m].[s]` | L'ora di modifica |

Il menu **Segnaposto** li inserisce. Più sotto, **Cerca** e **Sostituisci con** cambiano un testo in tutti i nomi, anche come espressione regolare (`$1` nella sostituzione sta per il primo gruppo) e con **Maiuscole e minuscole distinte**, e **Lettere** sceglie le maiuscole: Come sono, tutte minuscole, TUTTE MAIUSCOLE, Iniziale maiuscola o Iniziali Delle Parole.

![Il foglio Rinomina multipla che rinomina sei foto in Venice-001.JPG e seguenti](images/it/multi-rename.png)

*Rinomina multipla: sei foto rinominate con la maschera `Venice-[C]` e un contatore a tre cifre.*

L'elenco mostra ogni nome vecchio e nuovo mentre scrivi. I nomi che si scontrerebbero, o che un file non può avere, sono in rosso con il motivo, e **Rinomina** resta disattivato finché ce ne sono. I nomi scambiati tra file funzionano. Dopo la rinomina, **Annulla la rinomina** rimette i nomi vecchi finché il foglio è aperto e, quando sono tornati tutti, chiude il foglio.

### Date, permessi, proprietario ed etichette (Cmd+I)

Strumenti → **Modifica attributi…** (**Cmd+I**, anche nel menu col tasto destro di un file) cambia, per il file sotto il cursore o per quelli selezionati:

- le **date di modifica e di creazione**, ognuna con la sua casella, e **Adesso** per il momento presente;
- i **permessi**, come una griglia di lettura, scrittura ed esecuzione per proprietario, gruppo e altri, con accanto il valore ottale; una casella che è diversa tra i file mostra un trattino e resta com'è finché non la tocchi;
- il **proprietario** e il **gruppo**, scelti fra gli utenti di questo Mac (e root) e i suoi gruppi; quando i file sono diversi, **Diversi: restano come sono** li lascia com'erano;
- le **etichette del Finder**: sono mostrate quelle comuni a tutti, e puoi aggiungerne e toglierne.

Puoi dare i tuoi file a qualsiasi gruppo di cui fai parte. Darli a un altro utente, o a un gruppo di cui non fai parte, richiede un amministratore: Bifora cambia il resto, poi macOS chiede la password di un amministratore nella sua finestra (Bifora non la vede) e cambia proprietario e gruppo; se annulli, restano com'erano e la finestra lo dice.

Se fra i file ci sono cartelle, **Anche il contenuto delle cartelle** cambia anche ciò che contengono. Viene scritto solo ciò che hai toccato; il resto rimane com'era su ogni file.

### Checksum, collegamenti e bit di esecuzione

- Strumenti → **Checksum…** calcola MD5, SHA-1, SHA-256 e SHA-512 dei file selezionati; il menu in alto sceglie quale mostrare. Incolla un valore in **Confronta con** per verificarlo: il file che corrisponde è segnato in verde. **Copia** e **Salva…** scrivono i checksum come fa `shasum`. Su un file di checksum, come `SHA256SUMS` o `nome.sha256`, lo stesso comando controlla tutti i file che elenca.
- Strumenti → **Crea collegamento simbolico…** (**Ctrl+Maiusc+F5**) crea, nella cartella dell'altro pannello, un collegamento all'elemento sotto il cursore.
- Strumenti → **Rendi eseguibile o no** attiva i bit di esecuzione dei file selezionati, o li toglie se ci sono già tutti.

![La finestra Checksum con lo SHA-256 di un file zip, uguale al valore incollato](images/it/checksums.png)

*Checksum: lo SHA-256 di un download confrontato con il valore pubblicato.*

### Cestino ed eliminazione definitiva

**F8** sposta gli elementi nel Cestino dopo una conferma che li elenca. **Maiusc+F8** li elimina per sempre, dopo una conferma che avvisa che l'operazione non può essere annullata.

Alcuni volumi non hanno un Cestino, come accade di solito con le condivisioni di rete. Quando un elemento non può andare nel Cestino, Bifora chiede prima: **Elimina** (questo elemento per sempre), **Elimina tutti**, **Salta** o **Annulla**. Senza quella risposta non viene eliminato nulla.

### Operazioni in secondo piano

Copia, sposta, comprimi ed estrai possono proseguire in secondo piano, una accanto all'altra, mentre la finestra resta utilizzabile.

- Avviane una in secondo piano con **In secondo piano** oppure **Opzione+Invio** nella sua finestra.
- Un'operazione già avviata mostra un foglio di avanzamento; il suo pulsante **In secondo piano** la manda in secondo piano e libera la finestra.
- Il pannello **Operazioni in corso** (menu Finestra, **Opzione+Cmd+O**) le elenca con la destinazione, una barra di avanzamento e un pulsante per interromperle. Compare quando ne parte una e si chiude dopo l'ultima.
- L'icona nel Dock mostra quante sono in corso.
- Quando un'operazione passa in secondo piano, la selezione nel suo pannello viene tolta, così il pannello è libero per il lavoro successivo.
- Uscire mentre ci sono operazioni in corso chiede prima conferma: **Interrompi ed esci** le ferma, e ciò che hanno già fatto resta.

### Sincronizzare le cartelle (Opzione+Cmd+S)

Strumenti → **Sincronizza cartelle…** apre una finestra che confronta le cartelle del pannello sinistro e destro, sottocartelle comprese, e le rende uguali. Non è modale: i pannelli restano utilizzabili mentre è aperta.

![La finestra Sincronizza cartelle: file da copiare a sinistra, file da spostare nel Cestino barrati in rosso, file uguali con il segno uguale](images/it/sync-folders.png)

*Sincronizza cartelle: da sinistra a destra, eliminando a destra ciò che a sinistra manca.*

Le due cartelle vengono confrontate appena la finestra si apre; **Confronta** lo rifà, e lo stesso succede a ogni cambio delle opzioni qui sotto. Durante il confronto Confronta diventa **Interrompi**, e Interrompi o Esc lo fermano; quando non è in corso nulla, Esc chiude la finestra.

| Opzione | Cosa fa |
| --- | --- |
| Sinistra, Destra | Le due cartelle. Il pulsante accanto le scambia |
| Sottocartelle | Confronta gli alberi interi; senza, solo i file delle due cartelle |
| Per contenuto | Legge i file della stessa dimensione e li confronta byte per byte. Più lento, ma esatto: due file con lo stesso contenuto sono uguali qualunque sia la loro data |
| Ignora la data | Contano solo dimensione (e contenuto) |
| Ignora differenze di un'ora esatta | Date distanti un'ora contano come uguali, come capita ai dischi FAT dopo il cambio dell'ora legale |
| File nascosti | Comprende file e cartelle nascosti |
| File | Confronta solo i file che corrispondono a questi modelli, come `*.jpg; *.png`. Le cartelle si confrontano sempre |

Ogni riga è un file o una cartella che sta da una parte sola, oppure da tutte e due; le cartelle presenti da entrambe le parti non hanno una riga propria, solo il loro contenuto. Il nome ha il colore di ciò che si è trovato: blu dove quello di sinistra è solo o più recente, verde per quello di destra, rosso quando i due sono diversi senza che si possa dire quale sia più recente (stessa data, dimensione diversa) o quando un file si trova di fronte a una cartella, grigio quando sono uguali, arancione per una cartella che da una parte non si può leggere (il suo suggerimento lo dice), che resta com'è. La colonna in mezzo mostra cosa farà la sincronizzazione:

| Segno | Azione |
| --- | --- |
| → | Copia a destra, sostituendo ciò che c'è |
| ← | Copia a sinistra, sostituendo ciò che c'è |
| ✕ | Sposta nel Cestino; la parte che se ne va è barrata in rosso |
| = | Niente: i file sono uguali |
| ≠ | Niente, anche se i file sono diversi |
| ! | Niente: la cartella non si può leggere |

La **Direzione** stabilisce l'azione da cui parte ogni riga:

- **Nei due sensi**: ciò che sta da una parte sola, o è più recente, viene copiato dall'altra parte. I file diversi con la stessa data restano come sono.
- **Da sinistra a destra** o **Da destra a sinistra**: ciò che nella destinazione manca, è più vecchio o è diverso dall'origine con la stessa data viene copiato lì; ciò che nella destinazione è più recente, e ciò che c'è solo nella destinazione, resta com'è.
- Con **Elimina dalla destinazione ciò che manca nell'origine**, solo in un senso, la destinazione diventa una copia esatta dell'origine: i file in più vanno nel Cestino, e ogni file diverso viene sostituito, anche se più recente.

**Mostra** nasconde o mostra le righe solo a sinistra, solo a destra, diverse e uguali (quelle uguali all'inizio sono nascoste).

Per cambiare cosa succede ad alcune righe, selezionale (Cmd-clic e Maiusc-clic ne selezionano più d'una) e:

| Tasto o azione | Effetto |
| --- | --- |
| → oppure > | Copia a destra |
| ← oppure < | Copia a sinistra |
| = | Nessuna azione |
| Backspace | Sposta nel Cestino, per i file che stanno da una parte sola |
| Spazio | Torna all'azione proposta dalla direzione |
| Clic sulla colonna in mezzo | Azione successiva: →, ←, nessuna |
| Clic destro | Tutte queste, comprese Elimina a sinistra ed Elimina a destra, poi Azione proposta e Mostra nei pannelli |
| Doppio clic, Invio | Mostra il file nei due pannelli |

L'azione data a una cartella va anche a tutto ciò che contiene. Cambiare la direzione ridà a ogni riga l'azione proposta.

La riga di stato conta le righe e riassume cosa succederà. **Sincronizza…** (Cmd+Invio) mostra lo stesso riepilogo e chiede prima di cominciare; quando c'è qualcosa da eliminare la domanda lo dice. Poi i file vengono copiati, le cartelle copiate solo in parte vengono create, e le eliminazioni vanno nel Cestino (dove non c'è, come sui volumi di rete, Bifora chiede prima di eliminare definitivamente). Una barra di avanzamento e **Interrompi** (o Esc) accompagnano il lavoro, e nel frattempo la finestra non si può chiudere. Alla fine le cartelle vengono confrontate di nuovo e i due pannelli aggiornati.

### Errori e dischi pieni

Se la destinazione si riempie, o una condivisione di rete scompare, la copia si ferma con un errore invece di riprovare all'infinito. I file già copiati restano; l'errore indica quale file non è riuscito.

### Annullare

Le operazioni sui file non si possono annullare dal menu Composizione. Nel dubbio usa il Cestino (F8) invece dell'eliminazione definitiva.

## 6. Archivi

Gli archivi si aprono come cartelle: premi Invio su uno di essi per girarci dentro. Bifora li legge con il `tar` di sistema (libarchive), quindi non serve installare altro.

| Formato | Estensioni | Apertura ed estrazione | Creazione |
| --- | --- | --- | --- |
| Zip | `.zip`, `.jar` (solo apertura) | Sì | `.zip` |
| Tar | `.tar` | Sì | Sì |
| Tar + gzip | `.tar.gz`, `.tgz` | Sì | Sì |
| Tar + bzip2 | `.tar.bz2`, `.tbz`, `.tbz2` | Sì | `.tar.bz2`, `.tbz` |
| Tar + xz | `.tar.xz`, `.txz` | Sì | Sì |
| Tar + zstd | `.tar.zst` | Sì | No |
| 7-Zip | `.7z` | Sì | Sì |
| RAR | `.rar` | Sì | No |
| cpio | `.cpio` | Sì | No |

### Navigare in un archivio

- **Invio** su un archivio vi entra; `..` al suo livello più alto torna alla cartella che lo contiene.
- **Apri come archivio** (**Maiusc+Cmd+Freccia giù**, o **Ctrl+Pag↓** come in Total Commander) entra in qualsiasi file come in un archivio, qualunque sia il suo nome: per esempio un `.pak`, `.apk`, `.docx` o `.epub` che è uno zip. File → Apri come archivio mostra questo nome quando il cursore è su un file. Se il file non è un archivio che Bifora sa leggere, un messaggio lo dice e il pannello resta dov'era. Funziona anche sui server e nei contenitori, attraverso una copia.
- **F3** mostra l'anteprima di un file dell'archivio, da una copia estratta a parte.
- **Invio** su un file dentro un archivio lo estrae in una posizione temporanea e lo apre.
- Un archivio viene letto una volta e ricordato finché il file non cambia, quindi spostarsi tra le sue cartelle è rapido.

![Il pannello sinistro mostra la cartella Foto dentro Foto.zip](images/it/archive.png)

*Dentro un archivio: il percorso attraversa Foto.zip come se fosse una cartella.*

### Cambiare il contenuto di un archivio

Negli archivi di questo Mac in un formato che Bifora sa creare (`.zip`, `.tar`, `.tar.gz`, `.tgz`, `.tar.bz2`, `.tbz`, `.tar.xz`, `.txz`, `.7z`) si possono aggiungere, togliere e sostituire file:

- **F5** con un archivio aperto nell'altro pannello copia i file dentro, nella cartella dell'archivio mostrata; **F6** ce li sposta: quando l'archivio è stato scritto, gli originali vengono eliminati definitivamente, non spostati nel Cestino. Funzionano anche Cmd+V e il trascinamento sul pannello dell'archivio. Se un file con lo stesso nome è già nell'archivio, Bifora chiede prima di sostituirlo.
- **F8** (o Cmd+Backspace) dentro un archivio elimina i file selezionati. Negli archivi non c'è il Cestino, quindi l'eliminazione è definitiva e la conferma lo dice.
- **F6** dentro un archivio sposta i file fuori: vengono estratti nell'altro pannello e poi tolti dall'archivio. Quelli saltati per un conflitto restano nell'archivio.

Bifora estrae l'archivio in una cartella temporanea accanto a esso, applica la modifica e lo ricomprime nello stesso formato; l'archivio vero viene sostituito solo quando quello nuovo è completo, quindi un'operazione annullata o fallita lo lascia com'era. Su un archivio grande ci vuole il tempo di estrarlo e ricomprimerlo tutto. Uno zip protetto da password resta protetto, con la stessa password.

Rinominare e creare cartelle dentro un archivio non si può, e nemmeno cambiare un archivio che si può solo leggere: un `.rar`, `.cpio`, `.tar.zst`, `.jar` o `.tbz2`, un archivio aperto dentro un altro archivio, o la copia di un archivio presa da un server, da un contenitore o da un pod (sezione 10). Bifora lo dice con il messaggio "Questo archivio si può solo leggere…". In quei casi estrai, modifica e comprimi di nuovo.

### Estrarre

- Dentro un archivio, seleziona i file e premi **F5** (o **Opzione+F9**). Vengono estratti nell'altro pannello, mantenendo le loro cartelle.
- Fuori, seleziona uno o più archivi e premi **Opzione+F9** (File → Archivio → Estrai…). Conferma o correggi la cartella di destinazione; il contenuto va direttamente lì.
- Più archivi vengono estratti uno dopo l'altro, fermandosi al primo errore.

### Comprimere

1. Seleziona i file e le cartelle da comprimere.
2. Premi **Opzione+F5** (File → Archivio → Comprimi…). La finestra propone la cartella dell'altro pannello e un nome: quello del file senza estensione per un solo file, il nome intero per una sola cartella (`Nuwa.Lindale.App` diventa `Nuwa.Lindale.App.zip`), quello della cartella corrente per più elementi, con `.zip`.
3. Cambia l'estensione per scegliere il formato, per esempio `foto.tar.gz` o `foto.7z`. Una destinazione che termina con `/` mantiene il nome proposto.
4. Premi **Invio**, oppure **Opzione+Invio** per il secondo piano.

Se l'archivio esiste già, Bifora chiede prima di sostituirlo. L'archivio viene scritto con un nome temporaneo e messo al suo posto solo quando è completo, quindi una compressione annullata o fallita non lascia file a metà. I percorsi dentro l'archivio sono relativi alla cartella mostrata.

### Archivi protetti da password

Uno zip protetto da password si apre come gli altri: i nomi si leggono anche senza password. La prima volta che un file deve uscire (F5, Opzione+F9, Invio, F3), Bifora chiede la password in un campo che la nasconde; se è sbagliata la richiede. La password resta ricordata per quell'archivio finché Bifora è aperto, e non viene scritta da nessuna parte. Se la password non viene data, non si estrae nulla e non restano file a metà.

File → Archivio → **Comprimi con password…** (anche nel menu col tasto destro) comprime come Comprimi, in un `.zip` i cui file sono cifrati con AES-256: la password si scrive due volte. Senza di essa i file non si possono aprire, e Bifora non la conserva. I nomi dei file restano leggibili, come in ogni zip. Gli zip AES-256 si aprono con Bifora, 7-Zip, Keka e The Unarchiver; Utility Archivio del Finder non li apre.

Si possono proteggere solo gli zip: i 7z, rar e gli altri formati cifrati non si possono aprire né creare con lo strumento di sistema che Bifora usa.

## 7. Visualizzazione, modifica e ricerca

F3 mostra il file sotto il cursore, Maiusc+F3 confronta due file, F4 lo apre nel tuo editor, e tre ricerche trovano i file per nome, le righe per il loro testo e qualsiasi file di un progetto da poche lettere.

### Visualizzare (F3)

**F3** apre l'anteprima Quick Look del file sotto il cursore; un altro F3 la chiude. Con l'anteprima aperta, Freccia su, Freccia giù, Inizio, Fine, Pag↑ e Pag↓ continuano a muoversi nell'elenco e l'anteprima segue il cursore. Funziona anche con i file dentro un archivio.

Con Impostazioni → Per sviluppatori → Visualizzatore → **F3 apre i file nel visualizzatore di Bifora**, F3 apre invece il testo nel visualizzatore di Bifora, mentre immagini, PDF, audio e video restano in Quick Look. File → **Visualizza con Bifora** apre il visualizzatore qualunque cosa dica l'impostazione.

![Il visualizzatore di Bifora su un file Swift, con i colori della sintassi e i numeri di riga](images/it/viewer.png)

*Il visualizzatore su un file Swift: colori, numeri di riga e, in basso, righe, dimensione, codifica, fine riga e linguaggio.*

Il visualizzatore mostra:

- **Testo**, con i colori della sintassi e i numeri di riga per il codice (Swift, C, C++, Objective-C, C#, Java, Kotlin, JavaScript, TypeScript, Go, Rust, Python, Ruby, PHP, script di shell, SQL, JSON, YAML, TOML, XML, HTML, CSS, Markdown, Makefile e Dockerfile), e la codifica scelta da sé o dal menu.
- **Esadecimale**, qualsiasi file come byte in esadecimale e come testo.
- **Formattato**, JSON e property list (anche binarie) impaginati con i rientri, e il Markdown come si legge: titoli, grassetto e corsivo, elenchi, citazioni, codice, tabelle, immagini e link. Testo mostra lo stesso Markdown come sorgente, con i suoi segni colorati. Un JSON oltre 16 MB non viene impaginato: Formattato resta disattivato.

Un file che si può impaginare si apre in Formattato, con un margine attorno che lo rende più leggibile; Testo ed Esadecimale sono a un clic o a un tasto di distanza. Un file binario si apre in Esadecimale, tutto il resto in Testo.

In un documento Markdown le immagini tenute in file accanto al documento sono disegnate al loro posto; quelle in rete non vengono scaricate, e mostrano la loro descrizione come link. Un clic su un link lo segue: a un titolo dello stesso documento, a un altro file (in un viewer suo, così chiudendolo si torna indietro), a una cartella (nel pannello attivo), o al browser per un indirizzo web.

I testi fino a 16 MB sono letti per intero; quelli più grandi, come i log lunghi, si aprono subito e si mostrano una riga alla volta. **Segui** continua a mostrare ciò che si aggiunge in fondo al file mentre cresce, come fa `tail -f`, e rilegge il file quando un log viene ruotato. Segui è disattivato in Formattato, e scegliere Formattato lo spegne.

| Tasto | Nel visualizzatore |
| --- | --- |
| Cmd+1 / Cmd+2 / Cmd+3 | Testo / Esadecimale / Formattato |
| Cmd+F | Cerca; Cmd+G e Maiusc+Cmd+G trovano il successivo e il precedente |
| Cmd+L | Vai a una riga; in Esadecimale, a un offset |
| Cmd+R | Rilegge il file |
| Cmd+= / Cmd+− / Cmd+0 | Testo più grande / più piccolo / alla dimensione solita |
| F4 | Apre il file nel tuo editor alla riga che stai leggendo |
| Cmd+W | Chiude |

In Esadecimale, e in un file grande mostrato una riga alla volta, **Cmd+F** chiede il testo in una finestra e lo cerca nei byte del file a partire dalla riga selezionata, senza badare alle maiuscole; **Cmd+G** trova il successivo, mentre **Maiusc+Cmd+G** lì emette solo un suono. In Esadecimale **Cmd+L** chiede un offset in esadecimale (con o senza `0x`) e va alla sua riga.

**Colori**, **Numeri di riga** e **A capo** sono interruttori in alto nella finestra; i loro valori iniziali sono in Impostazioni → Per sviluppatori → Visualizzatore.

### Anteprima accanto all'elenco (Ctrl+Q)

Vista → **Anteprima nell'altro pannello** (**Ctrl+Q**, anche nel menu col tasto destro di un file) trasforma l'altro pannello in un'anteprima del file sotto il cursore, che segue il cursore mentre ti sposti: testo e codice sorgente, il primo megabyte, con i numeri di riga e con i colori fino a 512 KB; tutto il resto (immagini, PDF, documenti, audio e video, cartelle) con Quick Look. Sotto, l'altro pannello conserva la sua cartella: di nuovo Ctrl+Q, o Tab per andarci, lo fa riapparire.

JSON e property list sono impaginati, Markdown si legge come un documento con le sue immagini e i suoi link, i testi RTF e le immagini SVG sono disegnati. **Testo** e **Formattato**, in alto nell'anteprima di questi file, scelgono tra questa forma e il file così com'è scritto; la scelta resta per i file successivi. Un JSON, una property list o un Markdown oltre 1 MB, e un JSON non valido, si vedono come testo.

### Confrontare i file (Maiusc+F3)

File → **Confronta file** (**Maiusc+F3**) mostra due file affiancati: i due selezionati, oppure il file sotto il cursore e quello con lo stesso nome (o sotto il cursore) nell'altro pannello.

![Due versioni di Forecast.swift affiancate, con le righe cambiate in giallo e quelle tolte in rosso](images/it/compare-files.png)

*Confronta file: le righe cambiate in giallo con le parole cambiate segnate, le righe che ha un solo lato in rosso o in verde di fronte a uno spazio vuoto.*

Le righe che ha un solo file stanno di fronte a uno spazio vuoto nell'altro, così i due lati scorrono insieme. **Cmd+Freccia giù** e **Cmd+Freccia su** vanno alla differenza successiva e alla precedente, e il titolo dice a quale sei. **Ignora gli spazi** tralascia i cambiamenti di soli spazi. **Ricarica** (**Cmd+R**) rilegge i due file. **F4** apre nel tuo editor il lato che ha la tastiera, alla riga del cursore. Il clic destro su un lato offre **Scambia i lati**, che riapre il confronto con i file di sinistra e di destra scambiati.

Il confronto mostra le differenze; non cambia i file. I file oltre 16 MB e quelli binari si confrontano byte per byte: la finestra dice se sono uguali e dove cominciano a differire.

### Modificare (F4)

**F4** apre nel tuo editor i file selezionati, o il file sotto il cursore. Lo scegli in Impostazioni → Per sviluppatori → Editor e agente, che elenca gli editor che conosce e sono installati: Visual Studio Code (anche nell'edizione Insiders), VSCodium, Cursor, Windsurf, Zed, Sublime Text, Xcode, TextMate, BBEdit, Nova, CotEditor, gli IDE JetBrains (IntelliJ IDEA, PyCharm, WebStorm, GoLand, CLion, Rider, RubyMine, PhpStorm) e Android Studio, poi **Altra applicazione…** per qualsiasi altro. Senza una scelta, F4 usa l'app che macOS usa per il testo semplice, o TextEdit.

**Opzione+F4** (File → **Apri la cartella nell'editor**) apre una cartella come progetto: quella sotto il cursore, altrimenti il repository in cui sei, altrimenti la cartella mostrata. Dal visualizzatore, dal confronto dei file e da Cerca nel testo, F4 apre il file alla riga giusta, negli editor che lo permettono: tutti quelli qui sopra tranne Nova e CotEditor.

F4 non fa nulla sulle cartelle, dentro gli archivi o in un elenco della cronologia. Su un server SFTP modifica una copia e rimanda al server ogni salvataggio (sezione 10).

### Cercare i file (Cmd+F oppure Opzione+F7)

La finestra Cerca file cerca per impostazione predefinita nella cartella del pannello attivo. Non è modale: i pannelli restano utilizzabili durante la ricerca e i risultati restano lì per tornarci.

![La finestra Cerca file con quattro PDF trovati](images/it/find-files.png)

*Cerca file: ricerca di "pdf" in una cartella e nelle sue sottocartelle.*

| Campo | Che cosa fa |
| --- | --- |
| Cerca | Nomi o modelli separati da `;`. Una parola senza `*` o `?` corrisponde in qualsiasi punto del nome: `rel` trova `relazione-finale.txt`. Vuoto trova tutti i file. |
| In | La cartella da cui partire |
| Testo contenuto | Testo facoltativo che il file deve contenere. I file vengono letti a pezzi, come UTF-8 o UTF-16 |
| Dimensione | Qualsiasi dimensione, Almeno o Al massimo, in byte, KB, MB o GB; 1 KB vale 1.000 byte, 1 MB un milione |
| Modificato | Qualsiasi data, Oggi, Ultimi 7 giorni, Ultimi 30 giorni, Ultimo anno o Tra due date |
| Sottocartelle | Cerca in tutto l'albero, o solo nella cartella stessa |
| File nascosti | Include file e cartelle nascosti |
| Dentro i pacchetti | Cerca anche dentro le app e gli altri pacchetti |
| Distingui maiuscole e minuscole | Rende la ricerca del testo contenuto sensibile alle maiuscole |
| Con | La ricerca di Bifora nella cartella, Spotlight nella cartella, o Spotlight in tutto il Mac |

**Spotlight** risponde subito dall'indice che macOS tiene, per i nomi e per il testo dentro i documenti, ma trova solo ciò che ha indicizzato: non le cartelle nascoste, non la maggior parte delle cartelle di build, non i dischi esterni esclusi da Spotlight. Strumenti → **Cerca con Spotlight…** (**Opzione+Maiusc+Cmd+F**) apre la finestra già impostata su tutto il Mac.

Fai clic su **Avvia ricerca**. L'elenco mostra nome, cartella, dimensione e data di ogni file man mano che viene trovato. **Esc** ferma una ricerca in corso, e chiude la finestra quando non ce n'è nessuna. Una ricerca si ferma dopo 20.000 risultati; se compare quel messaggio, restringila.

Con i risultati:

- **Vai al file** apre la cartella del file nel pannello attivo con il cursore sul file.
- **Mostra nel pannello** trasforma tutti i risultati nell'elenco del pannello attivo. Da lì puoi copiarli, spostarli, comprimerli o eliminarli insieme con i soliti tasti.

### Cercare nel testo dei file (Maiusc+Cmd+F)

Strumenti → **Cerca nel testo…** cerca un testo nei file della cartella del pannello attivo, riga per riga, come fa `grep`.

![Cerca nel testo con le righe che contengono "temperature" in un progetto, raggruppate per file](images/it/search-in-files.png)

*Cerca nel testo: "temperature" come parola intera, con una riga di contesto intorno a ogni risultato.*

- **Cerca** è il testo; **Espressione regolare**, **Maiuscole e minuscole distinte** e **Parola intera** cambiano il modo di confrontarlo.
- **Nei file** limita la ricerca ad alcuni nomi, per esempio `*.swift; *.ts`.
- **Righe intorno** mostra altrettante righe prima e dopo ogni risultato.
- **Salta i file che git ignora** tralascia ciò che nomina `.gitignore`; fuori da un repository, i file nascosti e le cartelle delle dipendenze e delle build.

I risultati arrivano raggruppati per file, con ogni corrispondenza segnata. **Invio** (Apri nell'editor) apre il file nel tuo editor alla riga, **F3** lo mostra nel visualizzatore alla riga, e **Mostra nel pannello** porta il pannello attivo nella cartella del file selezionato, con il cursore sul file.

### Vai al file (Cmd+P)

Vai → **Vai al file…** trova qualsiasi file del repository in cui è il pannello (della sua cartella, fuori da un repository) da poche lettere del nome, come l'apertura rapida di un editor. Basta che le lettere compaiano nell'ordine: `fore` trova `Forecast.swift` e `ForecastTests.swift`.

![Vai al file con "fore" scritto e due file trovati](images/it/go-to-file.png)

*Vai al file: le lettere scritte sono segnate in ogni nome.*

**Invio** porta il pannello sul file, **Cmd+Invio** lo apre nel tuo editor, **Opzione+Invio** nel visualizzatore, ed **Esc** chiude il riquadro.

## 8. Integrazione con Git

Le funzioni git sono spente finché non le attivi: spunta Impostazioni → Per sviluppatori → Git → **Attiva le funzioni git**. Fino ad allora non ci sono il menu Git, i pulsanti Git nella barra degli strumenti né i segni nei pannelli.

Dentro un repository git i pannelli mostrano lo stato di ogni file, e il menu **Git** aggiunge allo stage, confronta, fa commit e sincronizza. I comandi agiscono sul repository del pannello attivo e sui suoi file selezionati, o sul file sotto il cursore. Fuori da un repository sono disponibili solo Crea repository… e Clona repository…. Le funzioni Git richiedono `git` installato (sezione 16).

Un repository può portare con sé impostazioni che fanno eseguire dei comandi a git, alcune anche solo per leggerne lo stato. Quando Bifora ne trova, nel repository o nei suoi submodule, le elenca e chiede prima di usare git in quel punto. Scegli **Fidati e usa git** solo se sai da dove viene il repository. Bifora ricorda il sì finché quelle impostazioni non cambiano; dopo un no non usa git in quel repository, e lo chiede di nuovo quando riavvii Bifora o le impostazioni cambiano.

### Che cosa mostrano i pannelli

L'intestazione del pannello mostra il branch accanto al percorso, seguito da:

- `↑n` – commit da inviare; `↓n` – commit da ricevere; `●n` – percorsi modificati.
- Con una HEAD staccata compare l'identificativo breve del commit tra parentesi invece del branch.
- Passandoci sopra con il mouse si leggono il percorso del repository, il branch remoto seguito e i conteggi a parole.

La colonna **Git** contrassegna ogni file con le lettere di `git status`:

| Segno | Significato |
| --- | --- |
| Lettera verde | Modifica in stage: M modificato, A aggiunto, D eliminato, R rinominato, C copiato, T tipo cambiato |
| Lettera arancione | Lo stesso, non in stage. Un file può averle entrambe, per esempio M verde e M arancione |
| `?` arancione | Non tracciato |
| `U` rossa | In conflitto |
| `●` su una cartella | Modifiche al suo interno: rosso con conflitti, arancione con modifiche non in stage, verde con sole modifiche in stage |
| Nome attenuato | Ignorato da git |

Passa con il mouse su un segno per leggerne il significato. I segni seguono il repository mentre cambia, anche per modifiche fatte fuori da Bifora.

![Un repository nel pannello sinistro con la colonna Git, e la cronologia di style.css nel pannello destro](images/it/git-panel.png)

*A sinistra: la colonna Git e il branch nell'intestazione (main, 4 percorsi modificati). A destra: la cronologia di style.css, aperta con Ctrl+L.*

### Stage e commit

| Comando | Tasto | Che cosa fa |
| --- | --- | --- |
| Aggiungi allo stage | Ctrl+S | Aggiunge le modifiche dei file scelti. Una cartella vale per tutto ciò che contiene, file eliminati compresi |
| Togli dallo stage | Ctrl+U | Toglie dall'indice i file scelti; i file stessi non vengono toccati |
| Aggiungi tutto allo stage | – | Aggiunge allo stage ogni modifica del repository |
| Scarta le modifiche… | – | Riporta i file scelti all'ultimo commit |
| Commit… | Maiusc+Cmd+K | Fa il commit di ciò che è in stage |

La finestra del commit indica il branch, conta i file in stage e quelli con modifiche non in stage, e chiede il messaggio. Spunta **Includi tutte le modifiche, anche i file nuovi** per aggiungere prima tutto allo stage.

![La finestra del commit con il campo del messaggio e la casella Includi tutte le modifiche](images/it/git-commit.png)

*La finestra del commit (il messaggio è un esempio).*

Spunta **Correggi l'ultimo commit invece di farne uno nuovo** per correggere l'ultimo commit: il suo messaggio è lì da cambiare, e ciò che è in stage, se c'è, vi si aggiunge. Quando non c'è nulla di cui fare il commit, Commit… si apre già pronto per la correzione. Se l'ultimo commit è già stato inviato la finestra avvisa: git rifiuta il push successivo, che va forzato dalla riga di comando (`git push --force-with-lease`).

### Scartare le modifiche

Git → **Scarta le modifiche…** (anche nel sottomenu Git del menu col tasto destro e nella finestra Stato) riporta all'ultimo commit i file selezionati, o quello sotto il cursore, comprese le modifiche in stage. I file eliminati ricompaiono, quelli rinominati riprendono il vecchio nome e quelli nuovi lasciano la cartella; su una cartella vale per tutto ciò che contiene.

Bifora prima chiede, e mette i file come sono ora nel **Cestino**: se cambi idea, riprendili da lì. I file in conflitto non vengono toccati.

### Vedere che cosa è cambiato

- **Stato** (**Ctrl+T**) apre una finestra con ciò che dice `git status`: il branch, come sta rispetto al remote e ogni file modificato. Prima i conflitti, poi i file in stage, quelli non in stage e quelli non tracciati; sono elencati anche i file eliminati e rinominati. La finestra segue il repository finché resta aperta. **Vai al file** (o Invio) porta al file in un pannello; **Mostra nel pannello a fianco** passa l'intero elenco al pannello accanto a quello attivo.
- **Mostra file modificati** (**Ctrl+G**) fa di tutti i file modificati del repository l'elenco del pannello attivo, per selezionarli, aggiungerli allo stage e confrontarli lì.
- **Mostra differenze** (**Opzione+F3**) apre una finestra con le modifiche dall'ultimo commit, colorate come una patch: righe aggiunte in verde, righe tolte in rosso, parti in stage e non in stage separate. Sulla riga `..` riguarda tutta la cartella mostrata. Le patch molto lunghe vengono tagliate; per il resto usa `git diff` dalla riga di comando.
- **Mostra gli autori delle righe (blame)** apre una finestra con le righe di un file, ognuna con il commit che l'ha cambiata per ultimo, la data e l'autore. Ferma il puntatore su un commit per leggerne il messaggio; fai clic per vedere tutto ciò che ha cambiato, nella finestra delle differenze. Le righe cambiate dopo l'ultimo commit dicono "non in un commit".

![La finestra Stato con quattro file modificati](images/it/git-status.png)

*La finestra Stato (Ctrl+T).*

![La finestra delle differenze con le modifiche in stage, non in stage e non tracciate, a colori](images/it/git-diff.png)

*La finestra delle differenze (Opzione+F3) sull'intero repository.*

### Cronologia

**Mostra cronologia** (**Ctrl+L**) elenca i commit nel pannello accanto a quello attivo, una riga per commit, fino ai 2.000 più recenti.

- Con dei file selezionati, o il cursore su un file, è la loro cronologia; un singolo file viene seguito anche attraverso le rinomine.
- Sulla riga `..` è la cronologia della cartella mostrata.
- **Invio** su un commit apre i suoi file com'erano allora, come una cartella. **F5** copia fuori una vecchia versione; **Opzione+F3** mostra che cosa ha cambiato quel commit.

Con il cursore su un commit, il tasto destro e Git → **Commit sotto il cursore** offrono:

- **Nuovo branch da qui…** crea un branch da quel commit e ci passa; **Nuovo tag qui…** dà un nome al commit.
- **Applica al branch in uso (cherry-pick)…** aggiunge al branch in cui sei un nuovo commit con le stesse modifiche: con aperta la cronologia di un altro branch, è il modo di prenderne un solo commit.
- **Annulla con un nuovo commit (revert)…** aggiunge un commit che toglie quelle modifiche; l'originale resta nella cronologia.

Per vedere la cronologia di un altro branch senza passarci, scegli Git → Branch → **Mostra la cronologia di**.

I vecchi commit vengono conservati come archivi in cache, quindi una scheda lasciata dentro un commit si riapre all'avvio successivo. La cache si svuota dopo una settimana di inutilizzo.

### Confrontare con un branch, un tag o un commit

Git → **Confronta con un branch o un commit…** chiede un nome (`main`, `v1.0`, `HEAD~3`, l'hash di un commit; viene proposto l'ultimo usato) e trasforma il pannello attivo nell'elenco dei file della sua cartella che ne differiscono: cambiati, nuovi (compresi quelli non tracciati) e rimossi, con i conteggi nella riga di stato. L'altro pannello apre la stessa cartella com'era lì, così **F3** e **Confronta cartelle** funzionano fra i due. **Maiusc+F3** su un file lo confronta con la sua versione di allora; **F5** dall'altro pannello ricopia una versione vecchia.

### Risolvere i conflitti di merge

Dopo un merge, un pull o uno stash che si ferma per un conflitto, i file coinvolti sono segnati nella colonna Git. Git → **Risolvi conflitto…** (anche nel sottomenu Git del menu col tasto destro) apre uno di questi file in una finestra sua:

- un conflitto alla volta, **la nostra** versione (il branch in uso) a sinistra e **la loro** a destra, ognuna col nome che le dà git; **Cmd+Freccia su** e **Cmd+Freccia giù** passano da un conflitto all'altro;
- **Usa la nostra**, **Usa la loro**, **Entrambe, prima la nostra** ed **Entrambe, prima la loro** (da **Cmd+1** a **Cmd+4**) decidono quello mostrato e passano al successivo ancora aperto;
- sotto, il file che ne risulta, col conflitto mostrato evidenziato e in vista;
- **Salva e segna risolto** (**Cmd+S**), attivo quando tutti i conflitti sono decisi, scrive il file e lo aggiunge allo stage, che è il modo in cui git sa che è risolto; **Apri nell'editor** serve invece per finire a mano.

![La finestra Risolvi conflitto: la nostra versione e la loro affiancate, le quattro scelte, e il file che ne risulta col secondo conflitto evidenziato](images/it/merge-conflict.png)

*Risolvi conflitto: il primo conflitto preso da "rounding", il secondo ancora da decidere.*

Poi fai il commit come sempre per completare il merge, anche quando il risultato è uguale all'ultimo commit: la finestra del commit dice che completa il merge.

Un file che contiene ancora segni di conflitto non si può aggiungere allo stage, perché per git vorrebbe dire che è risolto: Aggiungi allo stage, Aggiungi tutto allo stage e Commit… dicono quali file sono e lasciano tutto com'era.

Anche un **rebase** si ferma sui conflitti, per esempio in un pull quando git è impostato per il rebase. Finché qualcosa è interrotto a metà, due voci del menu Git ne dicono il nome:

- **Continua il rebase** prosegue quando i conflitti sono risolti e in stage; può fermarsi di nuovo al commit successivo. Per un merge, **Continua il merge…** apre la finestra del commit.
- **Abbandona il rebase…** (o **merge…**) riporta tutto a prima che iniziasse, dopo una domanda: i conflitti già risolti vanno persi.

### Fetch, pull e push

| Comando | Che cosa fa |
| --- | --- |
| Fetch | Scarica le novità dai remote senza toccare i tuoi file |
| Pull | Scarica le novità e aggiorna il branch |
| Push | Invia al remote i commit del branch |

Durante l'esecuzione compare un foglio con un pulsante per interrompere; i messaggi di git finiscono nel pannello dell'output. Un branch che non segue un branch remoto viene inviato a `origin`, o all'unico remote che c'è, e da allora lo segue. Push rifiuta solo quando i remote sono più di uno e nessuno si chiama `origin`: in quel caso fai il primo push dalla riga di comando.

**Apri sul sito del remote** apre nel browser la pagina del file o della cartella sotto il cursore, su GitHub, GitLab, Bitbucket, oppure Gitea, Forgejo e Codeberg; su `..` quella della cartella mostrata, e su un commit di una cronologia quella del commit. Si apre solo ciò che è già sul remote: prima fai il push. Se manca pur avendolo inviato da un'altra parte, scegli Fetch.

### Branch, stash e remote

Il sottomenu **Branch**, che si apre anche facendo clic sul branch nell'intestazione di un pannello, elenca i branch locali e quelli dei remote per passare dall'uno all'altro, più **Nuovo branch…** ed **Elimina branch**. Eliminare un branch con commit che non stanno in nessun altro branch chiede una seconda conferma, con **Elimina comunque**. L'eliminazione è solo locale.

**Unisci in «main»** (il nome è quello del branch in cui sei) elenca gli altri branch: scegline uno per portare i suoi commit nel tuo. Bifora prima chiede; se il merge si ferma sui conflitti, risolvili come descritto sopra, oppure abbandonalo. **Mostra la cronologia di** apre la cronologia di un altro branch nell'altro pannello.

Il sottomenu **Stash** mette da parte le modifiche e le riprende:

- **Metti da parte le modifiche…** toglie dalla cartella ogni modifica, file nuovi compresi, e la conserva, con una descrizione facoltativa.
- **Metti da parte i file scelti…**, anche nel menu col tasto destro, fa lo stesso con i soli file selezionati, o con quello sotto il cursore. Le altre modifiche restano dove sono, anche quelle in stage.
- **Riprendi le ultime messe da parte** riporta le più recenti.
- Ogni stash ha **Applica e conserva**, **Riprendi**, **Mostra differenze** ed **Elimina…**. Uno stash eliminato è perso.

Il sottomenu **Tag** dà un nome ai commit, di solito le versioni:

- **Nuovo tag…** dà un nome al commit in cui sei; con un messaggio, il tag conserva anche chi l'ha fatto e quando.
- Ogni tag ha **Mostra cronologia**, **Invia al remote** ed **Elimina…**. Il push da solo non invia i tag; un tag viene eliminato solo qui, non sul remote.

Il sottomenu **Remote** aggiunge un remote, ne cambia l'indirizzo o lo rimuove. Rimuovere un remote fa solo sì che il repository lo dimentichi.

### Worktree

Un worktree è un'altra cartella dello stesso repository, con un altro branch, così che due branch siano aperti insieme. Il sottomenu **Worktree** li elenca, con un segno su quello in cui sei; sceglierne uno lo apre in una nuova scheda.

- **Nuovo worktree…** chiede un branch (un nome che non esiste ancora crea un branch nuovo da quello attuale) e la cartella, che non deve esistere; Bifora ne propone una accanto al repository.
- **Rimuovi worktree** rimuove uno degli altri, con la sua cartella, dopo una domanda. Le modifiche senza commit che contiene vanno perse, e git rifiuta se ce ne sono finché non confermi di nuovo.
- **Dimentica i worktree spariti** compare quando la cartella di un worktree è stata cancellata a mano.

### Creare e clonare repository

- **Crea repository…** trasforma in repository la cartella mostrata. I file restano come sono: Bifora aggiunge la cartella nascosta `.git` e, se manca, un `.gitignore` che esclude i file `.DS_Store` del Finder.
- **Clona repository…** chiede un indirizzo, come `git@github.com:nome/progetto.git`, e lo clona in una nuova cartella dentro quella mostrata.
- **Aggiungi a .gitignore** scrive i file e le cartelle scelti nel `.gitignore` del repository, come nomi esatti. Se alcuni sono già tracciati git continua a tracciarli, e Bifora propone di smettere.
- **Smetti di tracciare…** toglie dal repository i file scelti e li lascia sul tuo disco. Il prossimo commit li toglie per tutti: chi lo riceve con un pull se li vede eliminare.

## 9. Riga di comando e terminale

La riga sotto i pannelli esegue i comandi in un vero `zsh`, nella cartella del pannello attivo. Invio esegue un comando dentro Bifora; Maiusc+Invio lo esegue in una finestra di terminale.

### Scrivere un comando

Non serve fare clic sulla riga di comando. Con **Scrivi nella riga di comando dai pannelli** attivo (menu Comandi, attivo per impostazione predefinita), ogni tasto stampabile premuto in un elenco di file va nella riga di comando, mentre l'elenco mantiene il focus. Spazio seleziona ancora i file finché la riga è vuota, e i tasti di selezione del tastierino (+, − e \*) vanno sempre all'elenco, anche con del testo nella riga.

| Tasto | Nell'elenco dei file, con del testo nella riga |
| --- | --- |
| Invio | Esegue il comando nel terminale sotto i pannelli |
| Maiusc+Invio | Esegue il comando nel terminale scelto nelle Impostazioni |
| Backspace | Cancella l'ultimo carattere |
| Freccia sinistra / destra | Entra nella riga per modificarla |
| Esc | Svuota la riga; con la riga vuota, nasconde il terminale o l'output |

**Cmd+L** porta il focus nella riga. Lì Freccia su e Freccia giù scorrono i comandi precedenti, e Tab, o Esc con la riga vuota, torna all'elenco dei file.

### Inserire nomi e percorsi

| Comando | Tasto |
| --- | --- |
| Inserisci nome del file (sotto il cursore) | Ctrl+Invio |
| Inserisci percorso del file (completo) | Ctrl+Maiusc+Invio |
| Inserisci cartella corrente | Ctrl+P |

I nomi con spazi o caratteri che la shell interpreterebbe vengono racchiusi tra apici singoli.

### Terminale o output dei comandi

La riga di comando lavora in uno di due modi, scelto in Impostazioni → Terminale → **Riga di comando**:

- **Nel terminale integrato** (il predefinito): la riga viene scritta in una vera shell sotto i pannelli, tenuta aperta, dove funzionano i programmi interattivi. Vedi *Il terminale* qui sotto.
- **Nell'output dei comandi**: ogni riga viene eseguita per conto suo, da una `zsh` a parte, e il suo output va nel pannello dell'output con il codice di uscita. Vedi *L'output dei comandi* qui sotto.

Entrambi i pannelli ci sono sempre: **Ctrl+O** mostra o nasconde quello in cui scrive la riga di comando, **Ctrl+Maiusc+O** l'altro (le voci del menu spostano i loro tasti quando la scelta cambia). I comandi di progetto e i comandi personali usano sempre il pannello dell'output.

### Il terminale

Con il terminale integrato scelto, la riga di comando scrive in un vero terminale sotto i pannelli: la tua `zsh`, avviata una volta e tenuta aperta, con i tuoi `.zprofile` e `.zshrc`, il tuo prompt, gli alias, la cronologia e i colori. Funzionano i programmi che occupano lo schermo o fanno domande: `vi`, `top`, `less`, `htop`, `git commit` che apre il tuo editor, `sudo` che chiede la password.

- **Invio** sulla riga di comando scrive la riga nel terminale, che si apre sotto i pannelli. Un comando che finisce subito lascia la tastiera ai pannelli; uno ancora in corso dopo mezzo secondo (`vi`, `top`, una domanda) riceve la tastiera, e la restituisce ai pannelli quando finisce. I pannelli vengono riletti quando la shell torna al prompt.
- Se nel terminale sta ancora girando un programma, Invio emette un suono, tiene la riga e dà la tastiera al terminale.
- Pannello e shell si seguono: un `cd` nella shell (o `pushd`, un salto di `zoxide`) sposta il pannello attivo, e spostare il pannello porta la shell nella stessa cartella, purché la shell aspetti al prompt (Bifora scrive il `cd` per te, con uno spazio davanti, così resta fuori dalla cronologia dove zsh è impostata così).
- Dentro un archivio la shell è nella cartella che contiene l'archivio.
- Con la tastiera, il terminale riceve ogni tasto senza Cmd, anche quelli dei menu (tasti F, Ctrl+C, Esc, Tab); i tasti con Cmd vanno sempre ai menu.
- La shell sa di girare in Bifora: `TERM_PROGRAM` vale `Bifora`. Bifora la avvia con `ZDOTDIR` su una sua cartella (in Application Support), i cui file leggono i tuoi da dove li tieni e aggiungono un solo hook che comunica la cartella a ogni prompt; avviata la shell, `ZDOTDIR` torna il tuo.
- Se la shell termina (`exit`), la riga successiva ne apre una nuova.

| Comando | Tasto |
| --- | --- |
| Mostra o nasconde il terminale, con la tastiera | Ctrl+O (Ctrl+Maiusc+O con l'output dei comandi scelto) |
| Torna ai pannelli, dal prompt | Ctrl+O |
| Tastiera al terminale, o di nuovo ai pannelli, qualunque cosa giri | Ctrl+Cmd+O |
| Terminale a tutta finestra (pannelli nascosti), e ritorno | Ctrl+Opzione+O, o il pulsante di zoom della sua barra |
| Stacca il terminale in una finestra | Ctrl+Opzione+Cmd+O, o il pulsante con la freccia della sua barra |
| Nasconde il terminale | Esc nell'elenco dei file, o il suo pulsante di chiusura |

**Stacca** sposta la shell mostrata, con ciò che vi gira, in una finestra sua, e ne avvia un'altra sotto i pannelli. La shell staccata non segue più i pannelli (la sua finestra ha per titolo la sua cartella); continua finché non termina, e chiudere la sua finestra la termina. Se ne possono staccare più d'una.

Il font è quello della riga di comando, e i colori sono quelli del tema, gli stessi dell'output dei comandi: in Impostazioni → Aspetto → Colori, **Sfondo del terminale e dell'output**, **Testo del terminale e dell'output** e **Cursore del terminale e comandi**. Un prompt che usa i simboli di un Nerd Font ha bisogno di quel font, scelto lì.

### Su un server o in un contenitore

Quando il pannello attivo è su un server SFTP, in un contenitore o in un pod di Kubernetes, il terminale mostra invece una shell lì: `ssh` con un terminale sul collegamento che il pannello ha già, avviata nella cartella del pannello (per un contenitore, `docker exec -it`; per un pod, `kubectl exec -it` con il contesto, il namespace e il contenitore del pannello; in entrambi i casi con bash se c'è). Ogni posto tiene la sua shell finché gira, e il terminale mostra quella del pannello attivo. Bifora non può sapere quando una shell su un server, in un contenitore o in un pod aspetta al prompt, quindi una riga mandata lì dà subito la tastiera al terminale, e il pannello non segue un `cd` fatto lì.

Un server che offre solo SFTP, senza shell, non accetta comandi, in nessuno dei due modi, e nemmeno le ConfigMap e i Secret di un namespace (sezione 10): la riga di comando è disattivata e dice perché («Questo server offre solo SFTP: niente comandi», «Qui non si eseguono comandi»), Apri il Terminale qui è disattivato, e il terminale mostra la shell di questo Mac. Tornano attivi appena il pannello attivo è altrove.

### L'output dei comandi

Con l'output dei comandi scelto, ogni riga della riga di comando viene eseguita per conto suo:

- zsh parte come shell di login interattiva, quindi `.zprofile` e `.zshrc` valgono: PATH, alias e funzioni funzionano come nel Terminale.
- Pipe, caratteri jolly e variabili funzionano tutti. Dietro il comando non c'è un terminale: lo standard input è vuoto, e output ed errori arrivano insieme. Per i programmi interattivi come `vim`, `top` o `ssh` usa Maiusc+Invio, o passa al terminale integrato.
- Quando il comando termina, il pannello segue la shell nella cartella in cui è finita, quindi `cd`, `cd .. && make`, `pushd` o un salto di `zoxide` spostano il pannello.
- Dentro un archivio, i comandi vengono eseguiti nella cartella che contiene l'archivio.
- Si esegue un comando alla volta; **Ctrl+C** (Comandi → Interrompi comando) lo interrompe.
- Su un server SFTP, in un contenitore o in un pod il comando viene eseguito lì, con `sh` nella cartella del pannello, sul collegamento che il pannello ha già (per un contenitore, con `docker exec`; per un pod, con `kubectl exec`); un `cd` sposta il pannello sul server. Gli alias della tua shell di login lì non valgono, perché il comando lo esegue `sh`. Interrompi chiude il collegamento del comando; un programma sul server che non scrive nulla può continuare finché non termina.

Il pannello dell'output, dove scrivono anche i comandi di progetto e i comandi personali, conserva l'output dei comandi precedenti, con il codice di uscita di ognuno e un pulsante per fermare quello in corso. Colori e sequenze di escape vengono tolti. Mostra le ultime righe man mano che arrivano, anche dopo che si apre o si ingrandisce; scorrere indietro per leggere lo ferma, e scorrere fino in fondo lo fa ripartire.

![Il pannello dell'output sotto i pannelli con il risultato di du -sh](images/it/command-output.png)

*Il pannello dell'output dopo aver eseguito `du -sh *` dalla riga di comando.*

| Comando | Tasto |
| --- | --- |
| Mostra o nasconde l'output | Ctrl+O con l'output dei comandi scelto, altrimenti Ctrl+Maiusc+O |
| Nasconde l'output | Esc |
| Cancella output | Cmd+K |
| Interrompe il comando | Ctrl+C |

### Finestre di terminale

- **Maiusc+Invio** esegue la riga di comando in una nuova finestra di terminale, nella cartella del pannello attivo.
- **Apri il Terminale qui** (**Opzione+Cmd+T**) apre un terminale in quella cartella.
- Su un server, in un contenitore o in un pod, entrambi aprono `ssh` (o `docker exec -it`, o `kubectl exec -it`) nella cartella del pannello.

Entrambi usano il terminale scelto in Impostazioni → Terminale → **Terminale esterno**: Terminale, iTerm2, Ghostty, kitty, WezTerm o Alacritty se installati, oppure qualsiasi altra app scelta con **Altra applicazione…**. Un'app che Bifora non conosce riceve uno script da aprire, come quando lo si apre dal Finder. Se il terminale scelto viene disinstallato, si usa Terminale e le Impostazioni lo segnalano.

### Aprire Bifora da un terminale

Impostazioni → Terminale → **Installa il comando bifora…** mette un collegamento chiamato `bifora` all'app in una cartella del tuo PATH: propone quelle in cui puoi scrivere, prima `~/.local/bin`, poi `~/bin`, la cartella di Homebrew e `/usr/local/bin`. Se in nessuna si può scrivere, dà il comando `sudo ln -sf …` da copiare in un terminale. Poi:

| Comando | Che cosa fa |
| --- | --- |
| `bifora -l` | La cartella corrente del terminale in una nuova scheda a sinistra |
| `bifora -r ~/progetti` | Una cartella in una nuova scheda a destra |
| `bifora note.txt` | La sua cartella in una nuova scheda del pannello attivo, con il cursore sul file |
| `bifora -s -l ..` | La scheda mostrata a sinistra va lì, invece di una scheda nuova |
| `bifora --view main.swift:42` | Il visualizzatore, alla riga 42 |
| `bifora --compare vecchio.txt nuovo.txt` | Confronta file sui due |
| `bifora --left=~/a --right=~/b` | Una cartella per lato, in nuove schede |
| `bifora -- -bozza.txt` | Dopo `--` ogni argomento è un percorso, anche se comincia con `-` |
| `bifora -h` o `--help`, `bifora -v` o `--version` | Le opzioni; la versione |

I percorsi partono dalla cartella del terminale; valgono anche gli indirizzi `sftp://`, `docker://` e `k8s://`. La richiesta va al Bifora in primo piano; se non ce n'è, all'ultimo usato; se nessuno è in esecuzione, Bifora si apre con la richiesta, staccato dal terminale. Il comando passa la richiesta ed esce subito: non resta in esecuzione nessun altro processo. Un percorso che non esiste dà un errore e il codice d'uscita 1.

Anche le cartelle trascinate sull'icona di Bifora nel Dock, o passate a `open -a Bifora`, si aprono in nuove schede del pannello attivo.

## 10. Server SFTP e contenitori

Un pannello può mostrare una cartella di un server raggiunto con SSH, o i file di un contenitore in esecuzione, e la maggior parte dei comandi funziona lì come su questo Mac.

### Collegarsi

Vai → **Connetti a un server SFTP…** (**Ctrl+Cmd+K**) apre la finestra **Server SFTP**. Elenca i server che hai salvato, per gruppo, poi quelli usati di recente e gli host di `~/.ssh/config`. Scegline uno e premi **Connetti** (o Invio, o fai doppio clic) per aprirlo nel pannello attivo, oppure **Nell'altro pannello**. Per andare in un posto che non è nell'elenco, scrivi il suo indirizzo in **Indirizzo**, in una di queste forme:

- `utente@server`, che apre la tua cartella Inizio sul server;
- `utente@server:/var/www`, oppure `server:cartella` per una cartella sotto quella Inizio;
- `sftp://utente@server:2222/var/www`, con una porta;
- un host di `~/.ssh/config`, con il suo nome.

**Nuovo…** salva un server con un nome (ciò che è scritto in Indirizzo lo precompila), e **Modifica…** cambia quello scelto; su un server usato di recente o un host di `~/.ssh/config` il pulsante è **Salva…** e lo conserva. **Elimina** (o Backspace, con l'elenco selezionato) toglie la riga scelta: un server salvato dopo una conferma, uno usato di recente o un host di `~/.ssh/config` subito. Il file `~/.ssh/config` non viene toccato, e l'host si apre ancora scrivendone il nome in Indirizzo. Per ogni server:

- **Nome** e **Gruppo**: il gruppo (Lavoro, Casa, Clienti…) raccoglie i server nell'elenco; lascialo vuoto per nessuno;
- **Server**, **Utente**, **Porta** e **Cartella iniziale**: un utente vuoto è quello di questo Mac, o quello che dà `~/.ssh/config`; una cartella vuota è la cartella Inizio;
- **Chiave SSH**: una chiave privata solo per questo server (**Scegli…** apre `~/.ssh`); vuota, ssh usa le chiavi che trova da sé, `ssh-agent` e `~/.ssh/config`;
- **Password**: dice se ce n'è una salvata nel Portachiavi; **Dimentica** la toglie, e una nuova scritta sotto viene salvata lì;
- **Note**: ciò che vale la pena ricordare, mostrato nell'elenco e come suggerimento nei menu.

**Duplica** copia un server, per farne uno simile; **Elimina** toglie un server salvato (il server resta raggiungibile con il suo indirizzo, e una password nel Portachiavi resta finché non la dimentichi) o ne toglie uno da quelli usati di recente.

Il menu dei luoghi di ogni pannello elenca, sotto SFTP, i server salvati per nome, con il loro gruppo, poi quelli usati di recente e gli host di `~/.ssh/config`; il menu del Dock li ha in Vai a → Posizioni. Una scheda lasciata su un server si ricollega all'avvio successivo.

Bifora usa `ssh` e `sftp` di macOS, così le tue chiavi, `ssh-agent` e `~/.ssh/config` funzionano come nel Terminale, e un solo collegamento serve tutto ciò che si fa sullo stesso server. La prima volta che incontra un server, Bifora ne mostra la chiave e chiede se fidarsi. Una passphrase o una password si chiedono nella finestra di Bifora; **Ricorda nel Portachiavi** conserva la password per la volta successiva.

### Lavorare sul server

| Tasto | Su un server |
| --- | --- |
| F3, Invio | Copia il file su questo Mac e lo mostra nel visualizzatore, o lo apre nella sua applicazione |
| Invio su un archivio | Copia l'archivio su questo Mac e ci entra come in una cartella; `..` al suo livello più alto torna alla cartella del server, e la copia viene cancellata. La copia si può solo leggere: estrarre sì, cambiarla no, perché non cambierebbe l'archivio sul server |
| F4 | Lo modifica: vedi sotto |
| F5 / F6 | Copia / sposta tra il server e questo Mac, o tra due server |
| Maiusc+F6 | Rinomina |
| F7 | Nuova cartella |
| F8 | Elimina, dopo una domanda: un server non ha il Cestino |

Copie e spostamenti vanno file per file: l'avanzamento nomina ogni file e, prima di copiare qualsiasi cosa, Bifora chiede di ogni file che c'è già (Sovrascrivi, Sovrascrivi tutti, Salta, Salta tutti, Annulla), con dimensione e data di entrambi. Un file non può sostituire una cartella né una cartella un file: quelli restano fuori e alla fine vengono nominati. Uno spostamento toglie dall'origine solo ciò che è stato copiato. Tra due cartelle dello stesso server uno spostamento è una rinomina; tra due server i file passano da questo Mac.

**F4** copia il file in una cartella temporanea e lo apre nel tuo editor. Ogni volta che lo salvi, circa un secondo dopo, il file torna sul server, e la riga di stato del pannello lo dice. Funziona finché Bifora è aperto, e sostituisce il file sul server senza controllare se qualcun altro lo ha cambiato nel frattempo.

I comandi che hanno bisogno di file su questo Mac, come comprimere, i checksum, git o Cerca nel testo, sono disattivati mentre il pannello attivo è su un server. La riga di comando invece lavora sul server (sezione 9).

### Server senza SFTP

Alcuni server lasciano entrare con `ssh` ma non offrono SFTP: router, NAS e piccoli dispositivi con Dropbear o BusyBox, o server dove è stato disattivato. Bifora se ne accorge collegandosi e ci lavora invece attraverso la loro shell, con lo stesso indirizzo, le stesse chiavi e niente da installare. La riga di stato del pannello dice allora **Senza SFTP, con la shell**.

Tutto ciò che è descritto sopra funziona allo stesso modo: il pannello si elenca con `ls`, i file viaggiano con `cat` sul collegamento ssh, con i loro permessi e la loro data, e nuove cartelle, rinomine ed eliminazioni usano `mkdir`, `mv` e `rm`. Il server ha bisogno di una `sh` POSIX (qualunque sia la shell di login dell'utente) e di quei comandi, che ha anche BusyBox. Le date sono esatte al minuto per i file recenti e al giorno per quelli più vecchi, come le scrive `ls`, e un nome con un a capo non si può copiare.

### Contenitori Docker e Podman

Vai → **Apri un contenitore Docker…** elenca i contenitori in esecuzione e chiede una cartella (vuota: la cartella di lavoro del contenitore); anche la sezione **Contenitori** del menu dei luoghi li elenca, con la loro immagine. Il pannello mostra allora `docker://contenitore/cartella` e funziona come su un server SFTP: stessi tasti, copie e spostamenti file per file nei due sensi con le stesse domande, F4 con ogni salvataggio rimandato nel contenitore, F8 dopo una domanda (un contenitore non ha il Cestino).

Bifora usa il comando `docker` (di Docker Desktop, OrbStack, Rancher Desktop o Homebrew) o, se manca, `podman`. Dentro il contenitore esegue `ls`, `mkdir`, `mv` e `rm`: le immagini prive di qualsiasi strumento di shell non si possono sfogliare. Un contenitore fermo non viene avviato: Bifora dice che non è in esecuzione.

Si vedono quando **Contenitori Docker e Podman** è attivo in Impostazioni → **Contenitori**, come lo è finché non lo si spegne.

### Pod di Kubernetes

Con **Pod di Kubernetes** attivo in Impostazioni → **Contenitori** (è spento finché non lo si accende), i file di un contenitore di un pod in esecuzione si aprono in un pannello come quelli di un server:

- La sezione **Kubernetes** del menu dei luoghi, intitolata con il contesto attuale di kubectl, elenca i pod in esecuzione di tutti i namespace, `namespace/pod`, con una voce per ogni contenitore di un pod che ne ha più d'uno. Vai → **Apri un pod Kubernetes…** chiede un contesto (uno qualsiasi di `~/.kube/config`), un pod in esecuzione, un contenitore e, se vuoi, una cartella.
- Il pannello mostra `k8s://contesto/namespace/pod/contenitore:cartella`, partendo dalla cartella di lavoro del contenitore. I tasti, le copie e gli spostamenti nei due sensi, F3, F4 con ogni salvataggio rimandato, F7, Maiusc+F6 e F8 funzionano come su un server o un contenitore Docker. I file viaggiano con `cat` attraverso `kubectl exec`, con la loro data e i loro permessi, quindi al contenitore non serve `tar`; servono `sh`, `ls`, `cat`, `mkdir`, `mv` e `rm`, e le immagini senza strumenti di shell (distroless) non si possono sfogliare.
- Il terminale sotto i pannelli, la riga di comando e Apri il Terminale qui eseguono `kubectl exec -it` nel contenitore, nella cartella del pannello, con bash se c'è.
- Bifora usa il `kubectl` di questo Mac, trovato nel PATH della tua shell di login o dove lo mettono Homebrew, Docker Desktop, Rancher Desktop e OrbStack, e il tuo `~/.kube/config` (o `KUBECONFIG`), quindi contesti, credenziali e plugin di EKS, GKE e AKS funzionano come nel Terminale.

**Contesti di produzione.** In Impostazioni → Contenitori, **Contesti di produzione** elenca nomi di contesti con `*` e `?`, separati da punto e virgola (`*prod*` finché non lo cambi). Su un pod di uno di questi la barra del pannello è rossa, e ogni scrittura chiede conferma nominando il contesto: copiare o spostare nel pod, spostare fuori da esso, Nuova cartella, Rinomina, Elimina, e F4 prima che il file si apra nell'editor.

### Kubernetes: log, configurazione, manifesti, port-forward

Comandi → **Kubernetes**, presente quando i pod di Kubernetes sono attivi in Impostazioni → Contenitori, ha il resto:

- **Log del contenitore** apre nel visualizzatore il log del contenitore del pannello attivo, le ultime 5.000 righe e poi ogni nuova man mano che arriva (Segui è attivo); chiudere il visualizzatore, o Bifora, lo ferma. **Log del contenitore precedente** mostra il log del contenitore prima dell'ultimo riavvio, quello andato in crash. Con il pannello altrove, entrambi chiedono un contenitore di qualsiasi pod del contesto attuale, in esecuzione o no.
- **ConfigMap e Secret…** apre nel pannello attivo il namespace del suo pod (o uno scelto) come due cartelle, `configmaps` e `secrets`, con una cartella per oggetto e un file per chiave, che contiene il suo valore; quello di un Secret è decodificato. Si possono vedere e copiare, non cambiare: la riga di stato dice Sola lettura, e la riga di comando è disattivata. La cartella in cima viene riletta ogni volta che viene mostrata.
- **Render con Kustomize** mostra nel visualizzatore i manifesti che una kustomization costruisce (`kubectl kustomize`), per la cartella sotto il cursore, o quella mostrata quando il cursore è su `..`. **Render con Helm** fa lo stesso per un chart con `helm template`, se helm è installato.
- **Confronta col cluster** mostra nel visualizzatore ciò che `kubectl diff` trova tra i manifesti segnati (o una kustomization) e il contesto attuale, o dice che non ci sono differenze.
- **Applica al cluster…** chiede prima, nominando il contesto (e ancora una volta su un contesto di produzione), poi esegue `kubectl apply` nel pannello dell'output, con il codice di uscita.
- **Port-forward…**, su un pod, chiede una porta di questo Mac e una del pod (`8080:80`) ed esegue `kubectl port-forward` finché non lo si ferma: **Port-forward attivi** nello stesso menu, e Cosa succede nel menu del Dock, li elencano, ognuno con una voce che lo ferma. Chiudere Bifora li ferma tutti.

## 11. Spazio su disco

Tre comandi mostrano dove va lo spazio e restituiscono quello che gli strumenti di build sanno rifare.

### Dimensione delle cartelle

**Vista → Calcola le dimensioni delle cartelle** (**Opzione+Cmd+Invio**) misura tutte le cartelle del pannello (sezione 3).

### Cosa occupa spazio

Strumenti → **Cosa occupa spazio…** legge una volta la cartella del pannello attivo, fino in fondo, e mostra ciò che contiene, dal più grande, con la quota di ogni elemento come barra.

![Cosa occupa spazio dentro un progetto, con web e .build le cartelle più grandi](images/it/what-takes-space.png)

*Cosa occupa spazio: le cartelle e i file di un progetto, dal più grande.*

**Invio** o un doppio clic entra in una cartella, e **Backspace** o la freccia in alto torna su. **Mostra nel pannello** porta il pannello attivo sull'elemento; **Sposta nel Cestino** lo sposta nel Cestino dopo una domanda, e le dimensioni sopra di lui calano. Le dimensioni sono quelle che i file occupano sul disco.

### Pulire le cartelle di build

Strumenti → **Pulisci le cartelle di build…** cerca, sotto la cartella del pannello attivo, le cartelle che gli strumenti di build e i gestori di pacchetti rifanno da soli. Ognuna conta solo accanto al file del suo progetto, così una cartella che per caso ha lo stesso nome viene lasciata stare:

| Cartella | Accanto a | Strumento |
| --- | --- | --- |
| `node_modules`, `.next`, `.nuxt`, `.turbo`, `.parcel-cache` | `package.json` | Node.js |
| `.build` | `Package.swift` | Swift Package Manager |
| `target` | `Cargo.toml` o `pom.xml` | Cargo, Maven |
| `bin`, `obj` | un `.csproj`, `.fsproj` o `.vbproj` | .NET |
| `build`, `.gradle` | `build.gradle` o `settings.gradle` | Gradle |
| `build`, `.dart_tool` | `pubspec.yaml` | Flutter, Dart |
| `__pycache__` | file `.py` | Python |
| `.venv`, `venv` | `pyvenv.cfg` al suo interno | Python |
| `Pods` | `Podfile` | CocoaPods |
| `DerivedData` | un `.xcodeproj` o `.xcworkspace` | Xcode |

![Pulisci le cartelle di build con node_modules e .build di un progetto, entrambe spuntate](images/it/build-folders.png)

*Pulisci le cartelle di build: ciò che può andare, con la dimensione e la data dell'ultima modifica.*

**Anche la DerivedData di Xcode** aggiunge le cartelle di `~/Library/Developer/Xcode/DerivedData`, una per progetto. Una cartella in cui git tiene dei file appare attenuata e non si può spuntare. **Sposta nel Cestino** sposta nel Cestino le cartelle spuntate; la prossima installazione o build le rifà.

## 12. Lavorare con agenti e modelli linguistici

Bifora aiuta nei due sensi: passa i file a una chat o a un agente, e lascia che un agente veda e ti mostri ciò su cui stai lavorando.

![Pannelli dentro un repository: tre file modificati da poco con lo sfondo giallo, gli stati git e .env in viola](images/it/developer-panels.png)

*Un progetto nei due pannelli: i file modificati da poco hanno lo sfondo giallo, `.env` ha il nome in viola perché contiene segreti.*

### Copia come contesto (Opzione+Maiusc+Cmd+C)

File → Copia negli appunti → **Copia come contesto** mette negli appunti i file selezionati, ognuno con il suo percorso e il suo contenuto, pronti da incollare in una chat con un modello linguistico. Una cartella porta i file che contiene: in un repository quelli che git non ignora, altrove tutti tranne i nascosti e le cartelle delle dipendenze e delle build. Restano fuori i file binari e quelli oltre 256 KB, e il testo si ferma a 1 MB. La riga di stato dice quanti file sono stati copiati e circa quanti token fanno.

Il formato è Markdown, con ogni file in un blocco di codice, oppure XML con i tag `<document>`, come scelto in Impostazioni → Per sviluppatori → File.

### File modificati da poco

Con Impostazioni → Per sviluppatori → File → **Evidenzia i file modificati da poco**, le righe dei file modificati nel periodo scelto (gli ultimi minuti, ore o giorno), e delle cartelle che ne contengono, hanno lo sfondo giallo, e la riga di stato le conta. Vista → **Evidenzia le modifiche da adesso** conta solo ciò che cambia da quel momento: comodo prima di lasciar lavorare un agente o di avviare una build, per vedere a colpo d'occhio che cosa ha toccato.

### Segreti

I file che di solito contengono segreti hanno il nome in viola: `.env` e le sue varianti (non `.env.example`), le chiavi private SSH, certificati e chiavi (`.pem`, `.p12`…), gli archivi di password, e credenziali come `.npmrc`, `.netrc` o `credentials.json`. Prima che questi file siano copiati come contesto, mandati su un server SFTP, messi in un archivio o aggiunti allo stage di git, Bifora li nomina e chiede; nei file piccoli riconosce anche chiavi e token di AWS, GitHub, OpenAI, Anthropic, Slack, Google e Stripe. Copia come contesto offre **Lasciali fuori** (gli altri file vengono copiati), **Includili comunque** o Annulla; gli altri comandi **Continua comunque** o Annulla. Impostazioni → Per sviluppatori → File lo disattiva.

### Avvia l'agente qui (Ctrl+Cmd+A)

Comandi → **Avvia l'agente qui** avvia un agente di programmazione nel terminale scelto in Impostazioni → Terminale, con la configurazione della tua shell, come se lo scrivessi tu. Impostazioni → Per sviluppatori → Editor e agente sceglie Claude Code, Codex, Gemini CLI, Aider, OpenCode o qualsiasi altro comando (con le sue opzioni, come `claude --continue`), e se parte dalla cartella del pannello o dalla radice del suo repository. L'agente deve essere installato.

### Bifora per gli agenti (MCP)

Bifora può fare da server MCP, così che un agente come Claude Code chieda quali file hai selezionato e quali cartelle stai guardando, e ti mostri delle cose in Bifora. Non può modificare, spostare né cancellare file.

1. Spunta Impostazioni → Per sviluppatori → Editor e agente → **Gli agenti possono leggere i pannelli e mostrarti i file (MCP)**.
2. Fai clic su **Copia il comando per Claude Code** ed eseguilo in un terminale; aggiunge Bifora a Claude Code per tutti i progetti. Per altri agenti (Claude Desktop, Cursor, Codex…), fai clic su **Copia la voce JSON** e incollala nella sezione `mcpServers` della loro configurazione.
3. Chiedi all'agente, per esempio, «quali file ho selezionato in Bifora?».

![La pagina Editor e agente delle impostazioni Per sviluppatori, con l'opzione degli agenti spuntata](images/it/settings-developers.png)

*Impostazioni → Per sviluppatori → Editor e agente: l'editor di F4, l'agente di Ctrl+Cmd+A e il server MCP.*

L'agente avvia il programma di Bifora con `--mcp`, che passa ogni richiesta al Bifora che vedi attraverso un collegamento che solo il tuo utente del Mac può aprire; se Bifora non è aperto, lo apre. Gli strumenti che offre:

| Strumento | Che cosa fa |
| --- | --- |
| `get_selection` | I file selezionati di un pannello, o il file sotto il cursore |
| `get_state` | I due pannelli: posizione, tipo (`folder`, `archive`, `list of files`, `git history`, o lo schema di un posto remoto: `sftp`, `docker`, `k8s`, oppure `k8scfg` per ConfigMap e Secret), lato attivo, cursore e file selezionati |
| `show_path` | Mostra in un pannello una cartella, o un file con il cursore sopra, mostrando i file nascosti se l'elemento è nascosto; l'indirizzo di un server, di un contenitore o di un pod (`sftp://`, `docker://`, `k8s://`) lo apre |
| `mark_files` | Seleziona file di una cartella in un pannello, mostrando i file nascosti se uno di essi è nascosto |
| `show_files` | Elenca nel pannello attivo file di qualsiasi cartella, per esempio quelli cambiati dall'agente |
| `view_file` | Apre un file nel visualizzatore, a una riga |
| `compare_files` | Apre il confronto di due file |

Con l'opzione spenta, all'agente viene detto dove attivarla, e Bifora non viene aperto.

## 13. Comandi del progetto e comandi personali

### Comandi del progetto

Comandi → **Comandi del progetto** elenca, ogni volta che si apre, i comandi dei file di progetto nella cartella del pannello attivo e nelle cartelle sopra di essa, fino alla radice del repository (fuori da un repository, solo della cartella):

| File di progetto | Comandi |
| --- | --- |
| `package.json` | I suoi script, eseguiti con npm, pnpm, yarn o bun come usa il progetto (il suo `packageManager`, o il suo file di lock) |
| `deno.json`, `deno.jsonc` | I suoi task |
| `GNUmakefile`, `makefile` o `Makefile` (il primo che trova, come fa make) | I suoi target; un `## commento` sulla riga diventa il suggerimento |
| `justfile`, `Justfile` o `.justfile` | Le sue ricette che non chiedono argomenti, tranne quelle private; il commento sopra una ricetta diventa il suggerimento |
| `Package.swift` | build, test, build (release), e run per un eseguibile: con più eseguibili, un run per ciascuno, col suo nome |
| `Cargo.toml` | build, check, test, run |
| `go.mod` | build, test, vet, e run con un `main.go` |
| `.csproj`, `.fsproj`, `.vbproj`, `.sln`, `.slnx` | build, test, e run per un progetto; con più di uno di questi file nella cartella, un build e un test per ogni file e un run per ogni progetto |

Ogni sezione del menu mostra al massimo 60 comandi. Il suggerimento di un comando mostra la riga che esegue e, quando il file lo dice, che cosa fa: il corpo di uno script o di un task, il commento di un target o di una ricetta.

Un comando gira nella cartella del suo file di progetto, con l'output nel pannello dell'output, come dalla riga di comando; **Ctrl+C** lo ferma. Tieni premuto **Opzione** con il menu aperto per eseguirlo invece nel terminale. **Ripeti l'ultimo comando del progetto** (**Ctrl+Cmd+R**) esegue di nuovo l'ultimo.

### Comandi personali

Impostazioni → **Comandi** conserva comandi che scrivi tu. Ognuno ha un nome, una riga di comando, il posto in cui si esegue e **Chiedi prima di eseguirlo**. Nella riga di comando, dei segnaposto stanno per ciò che c'è nei pannelli quando il comando parte:

| Segnaposto | Sta per |
| --- | --- |
| `{files}` | I file selezionati, o il file sotto il cursore |
| `{file}` | Il file sotto il cursore |
| `{name}`, `{base}`, `{ext}` | Il suo nome, il nome senza l'estensione, l'estensione |
| `{dir}` | La cartella del pannello attivo |
| `{other}` | La cartella dell'altro pannello |
| `{otherFile}` | Il file sotto il cursore dell'altro pannello |
| `{repo}` | La radice del repository git |
| `{ask:Domanda}` | Un valore chiesto quando il comando parte |

Bifora mette ogni valore tra virgolette per la shell, quindi scrivi i segnaposto senza virgolette: `code {files}`, `rsync -av {files} {other}`, `tar czf {ask:Nome dell'archivio}.tar.gz {files}`. `{{` e `}}` stanno per le parentesi stesse.

![La sezione Comandi delle Impostazioni, con quattro comandi e ciò che il primo eseguirebbe adesso](images/it/settings-commands.png)

*Impostazioni → Comandi: sotto il comando, ciò che eseguirebbe con i pannelli come sono adesso.*

Un comando si esegue:

- **Nel pannello dell'output dei comandi**;
- **Nel Terminale**, per i programmi che fanno domande;
- **In secondo piano**, senza vederlo: la riga di stato dice quando ha finito, e se non riesce un messaggio mostra la fine del suo output.

**Aggiungi** crea un comando vuoto o uno dagli esempi. I comandi sono in Comandi → **Comandi personali**, e i primi nove si eseguono anche con **Ctrl+Opzione+1** fino a **9**. Un comando con un segnaposto che non ha niente da mettere (nessun file nell'altro pannello, nessun repository) non parte, e un messaggio dice perché.

## 14. Impostazioni

Apri le Impostazioni con **Cmd+,** (Bifora → Impostazioni…). Hanno dieci sezioni, in ordine alfabetico nella lingua dell'interfaccia: Aggiornamenti, Aspetto, Colonne, Comandi, Contenitori, Formati, Lingua, Per sviluppatori, Segnalibri e Terminale. Le modifiche valgono subito, tranne la lingua.

### Aspetto

**Aspetto** sceglie come appare Bifora, in quattro pagine scelte in alto: **Tema**, **Colori**, **Colori dei nomi** e **Font**. Ognuna mostra una piccola anteprima disegnata con ciò che è scelto.

- **Aspetto** (pagina Tema): Come il sistema, Chiaro o Scuro, solo per Bifora.
- **Tema** (pagina Tema): i colori dei pannelli (sfondo, nomi, cartelle, file nascosti e ignorati, file selezionati, segreti, link interrotti, il cursore nel pannello attivo e in quello inattivo, i file modificati da poco), della barra sopra ogni pannello, del menu dei luoghi e della stella dei segnalibri, delle lettere di Git, della riga di comando e del suo output, e del visualizzatore e del suo codice. Quattro sono già pronti: **Sistema** (i colori di macOS, come prima dei temi), **Classico blu** (sfondo blu e nomi azzurri, come nei commander del DOS, con gli stessi colori in chiaro e in scuro), **Solarized** e **Alto contrasto**, questi due in versione chiara e scura. Classico blu e Solarized hanno anche regole che colorano i nomi di archivi, script e immagini; Sistema e Alto contrasto non hanno regole per i colori dei nomi. I temi già pronti restano come sono: il primo colore o la prima regola che cambi in uno di essi ne crea una copia tua, chiamata «(personalizzato)», e la mette in uso; **Duplica** fa una copia in qualsiasi momento. I temi tuoi si possono rinominare ed eliminare. **Esporta…** scrive un tema in un file JSON e **Importa…** ne legge uno, per passare i temi fra Mac e persone.
- **Intestazione** (pagina Tema): come si distinguono dalle schede il menu dei luoghi e la stella dei segnalibri. **Normale** usa i controlli di macOS; **Colori tenui**, la scelta iniziale, e **Colori pieni** danno a ognuno il suo colore; **Zona a parte** li mette su uno sfondo diverso, chiuso da una linea; **Schede unite al percorso** li lascia normali e unisce la scheda scelta alla barra del percorso, con il suo colore; **Stella nella barra del percorso** sposta la stella in fondo al percorso, accanto alla cartella a cui si riferisce.
- **Cloud** (pagina Tema): segna sulle icone i file solo nel cloud e quelli su questo Mac; attivo se non lo disattivi.
- **Colori** (pagina Colori): l'elenco delle parti di Bifora, a gruppi (pannelli, intestazione, Git, riga di comando, visualizzatore, colori del codice), ognuna con un riquadro per l'aspetto **Chiaro** e uno per lo **Scuro**; un clic sul riquadro ne sceglie il colore. Per il menu dei luoghi e per i segnalibri basta un colore, usato con i Colori tenui e i Colori pieni dell'intestazione: sfondo, bordo e testo ne derivano. ↺ torna al colore che lì usa macOS.
- **Regole** (pagina Colori dei nomi): regole che danno un colore ai file in base al nome. Ogni regola ha i suoi modelli (come in Seleziona gruppo, per esempio `*.zip;*.7z`, scritti nel campo e confermati con Invio) e un colore chiaro e uno scuro; vince la prima regola che corrisponde, e i file selezionati, nascosti e segreti tengono i loro colori. **Aggiungi regola** ne aggiunge una, con un colore leggibile sullo sfondo del tema; − la toglie.
- **Pannelli**, **Riga di comando** e **Visualizzatore** (pagina Font): la famiglia del font (quella di sistema, o una qualsiasi installata; solo a larghezza fissa per la riga di comando e il visualizzatore) e la dimensione; le righe dei pannelli crescono e calano con il loro font. La dimensione del visualizzatore si cambia anche nel visualizzatore con Cmd+= e Cmd+−.

Tutto vale subito. Le finestre già aperte con del testo, come il visualizzatore, prendono il nuovo tema la prossima volta che si aprono.

### Colonne

Quali colonne mostra ogni pannello, e in che ordine: spunta le colonne e trascinale. Oltre a Nome, Est., Dimensione e Modificato ci sono Tipo, Creato, Attributi cambiati, Ultimo accesso, Aggiunto, Permessi, Proprietario, Gruppo, Destinazione link, Etichette, Su disco, Flag e Link fisici. Ogni pannello ha le sue colonne, uguali per tutte le sue schede; si scelgono anche con il tasto destro sulle intestazioni delle colonne.

### Comandi

I tuoi comandi personali (sezione 13).

### Contenitori

**Contenitori Docker e Podman** (attivo finché non lo si spegne) e **Pod di Kubernetes** (spento finché non lo si accende) scelgono se i contenitori e i pod in esecuzione compaiono nel menu dei luoghi e nel menu Vai (sezione 10); una nota sotto dice dove è stato trovato kubectl, o come installarlo. **Contesti di produzione** elenca i contesti di Kubernetes in cui ogni scrittura chiede conferma.

### Formati

Come vengono scritte date, numeri e dimensioni dei file, indipendentemente dalla lingua dell'interfaccia. La riga **Esempio** mostra il risultato.

| Impostazione | Scelte |
| --- | --- |
| Date | Del sistema; 31/12/2026 23:59; 12/31/2026 11:59 PM; 2026-12-31 23:59; 31.12.2026 23:59; Personalizzato |
| Modello (date personalizzate) | d giorno, M mese, y anno, H ora (h con AM/PM, a), m minuti, s secondi; per esempio `dd/MM/yyyy HH:mm` |
| Numeri | Del sistema; 1.234,56; 1,234.56; 1 234,56; 1'234.56 |
| Dimensioni dei file | Abbreviate (1,2 MB) o In byte (1.234.567) |

![La sezione Formati della finestra Impostazioni](images/it/settings-formats.png)

*Impostazioni → Formati.*

### Lingua

**Lingua** sceglie italiano, inglese o la lingua del sistema (inglese se il sistema non usa né l'una né l'altra). La nuova lingua si usa dal prossimo avvio; **Riavvia ora** riavvia subito Bifora.

### Per sviluppatori

Quattro pagine, scelte in alto:

- **Visualizzatore**: se F3 apre il visualizzatore di Bifora, e i valori iniziali di colori della sintassi, numeri di riga e a capo (sezione 7).
- **Editor e agente**: l'editor di F4 e Opzione+F4 (sezione 7), l'agente di Avvia l'agente qui e da dove parte, e il server MCP per gli agenti (sezione 12).
- **File**: i segreti, l'evidenziazione dei file modificati da poco con il suo periodo, e il formato di Copia come contesto (sezione 12).
- **Git**: **Attiva le funzioni git** (spento finché non lo si accende) mostra il menu Git, i suoi pulsanti nella barra degli strumenti, il branch nell'intestazione del pannello, la colonna Git e i file ignorati attenuati (sezione 8). Se `git` manca, la pagina lo segnala: lo installano Xcode e i Command Line Tools di Apple.

Tieni il puntatore su un'opzione per saperne di più.

### Segnalibri

L'elenco delle cartelle nei segnalibri, con le colonne Nome e Percorso. **Aggiungi…** sceglie una cartella; **Rinomina** modifica nella sua riga il nome del segnalibro selezionato (Invio lo conferma, Esc lo lascia com'era; nome e percorso si modificano anche con un clic); **Rimuovi**, **Sposta su** e **Sposta giù** modificano l'elenco. **Sulle schede, il nome del segnalibro al posto di quello della cartella** (attiva in partenza) dà a una scheda su una cartella nei segnalibri il nome del segnalibro; disattivata, le schede mostrano il nome della cartella. Il suggerimento della scheda mostra in ogni caso il percorso completo. Lo stesso elenco si apre dalla stella di ogni pannello (Ctrl+D), e Cmd+D aggiunge la cartella del pannello attivo.

### Aggiornamenti

**Aggiornamenti** mostra la versione di Bifora e se cerca da solo le nuove versioni, e in tal caso se le scarica e installa senza chiedere. **Controlla ora** cerca subito; sotto c'è la data dell'ultimo controllo.

### Terminale

**Riga di comando** sceglie come la riga di comando esegue una riga: **Nel terminale integrato** (il predefinito) o **Nell'output dei comandi** (sezione 9).

**Terminale esterno** sceglie l'app usata da Maiusc+Invio nella riga di comando e da Apri il Terminale qui (Opzione+Cmd+T). Elenca i terminali conosciuti che sono installati, più **Altra applicazione…** per qualsiasi altra app (sezione 9).

**Installa il comando bifora…** mette il comando `bifora` in una cartella del tuo PATH; la nota sotto dice dov'è e se porta a questa copia di Bifora (sezione 9).

### Altre preferenze

Alcune scelte stanno nei menu invece che nelle Impostazioni, e vengono ricordate anch'esse:

- **Comandi → Scrivi nella riga di comando dai pannelli** (attivo per impostazione predefinita).
- **Vista → Mostra file nascosti** (Maiusc+Cmd+.).
- **Vista → Mostra barra strumenti** e **Personalizza barra strumenti…**, per aggiungere, togliere e riordinare i pulsanti.
- Ordinamento, schede, cartelle e dimensione della finestra, ripristinati per pannello e per scheda.

## 15. Scorciatoie da tastiera

Tutte le scorciatoie di Bifora, raggruppate come nella barra dei menu. I tasti di Cursore, Apertura e Selezione agiscono sull'elenco di file che ha il focus; ogni altro comando è anche nei menu.

| Area | Azione | Tasto |
| --- | --- | --- |
| Pannelli | Cambia pannello | Tab, Maiusc+Tab |
| Pannelli | Scambia pannelli | Cmd+U |
| Pannelli | Destinazione = origine | Cmd+E |
| Pannelli | Aggiorna | F2, Cmd+R |
| Pannelli | Mostra file nascosti | Maiusc+Cmd+. |
| Pannelli | Ordina per nome / estensione / data / dimensione | Ctrl+F3 / F4 / F5 / F6 |
| Pannelli | Calcola le dimensioni delle cartelle | Opzione+Cmd+Invio |
| Pannelli | Filtro rapido | Opzione+Cmd+F |
| Pannelli | Anteprima nell'altro pannello | Ctrl+Q |
| Cursore | Prima / ultima riga | Inizio / Fine |
| Cursore | Pagina su / giù | Pag↑ / Pag↓ |
| Apertura | Apri l'elemento | Invio |
| Apertura | Entra in un'app o un pacchetto; apre un file come archivio | Maiusc+Cmd+Freccia giù, Ctrl+Pag↓ |
| Apertura | Cartella superiore | Backspace, Cmd+Freccia su, Ctrl+Pag↑ |
| Vai | Indietro / Avanti | Opzione+Freccia sinistra / Opzione+Freccia destra |
| Vai | Inizio | Maiusc+Cmd+H |
| Vai | Scrivania | Maiusc+Cmd+D |
| Vai | Documenti | Maiusc+Cmd+O |
| Vai | Download | Opzione+Cmd+L |
| Vai | Applicazioni | Opzione+Cmd+A |
| Vai | Volumi | Maiusc+Cmd+C |
| Vai | Radice del disco | Cmd+/ |
| Vai | Vai alla cartella… | Maiusc+Cmd+G |
| Vai | Vai al file… | Cmd+P |
| Vai | Cartelle recenti… | Opzione+Freccia giù |
| Vai | Connetti a un server SFTP… | Ctrl+Cmd+K |
| Vai | Luoghi del pannello sinistro / destro | Opzione+F1 / Opzione+F2 |
| Vai | Segnalibri | Ctrl+D |
| Vai | Aggiungi ai segnalibri | Cmd+D |
| Schede | Nuova scheda | Cmd+T |
| Schede | Apri cartella in una nuova scheda | Cmd+Invio |
| Schede | Chiudi scheda | Cmd+W |
| Schede | Chiudi le altre schede | Opzione+Cmd+W |
| Schede | Riapri la scheda chiusa | Maiusc+Cmd+T |
| Schede | Scheda successiva / precedente | Ctrl+Tab / Ctrl+Maiusc+Tab |
| Selezione | Seleziona e scendi | Ins |
| Selezione | Seleziona e scendi (e calcola la dimensione di una cartella) | Spazio |
| Selezione | Seleziona e scendi / sali | Maiusc+Freccia giù / Maiusc+Freccia su |
| Selezione | Seleziona gruppo… | + del tastierino, Cmd++ |
| Selezione | Deseleziona gruppo… | − del tastierino, Cmd+− |
| Selezione | Inverti selezione | \* del tastierino, Cmd+\* |
| Selezione | Seleziona tutto / Deseleziona tutto | Cmd+A / Maiusc+Cmd+A |
| Selezione | Confronta cartelle | Maiusc+F2 |
| File | Visualizza (Quick Look o il visualizzatore di Bifora) | F3 |
| File | Confronta file | Maiusc+F3 |
| File | Modifica nel tuo editor | F4 |
| File | Apri la cartella nell'editor | Opzione+F4 |
| File | Copia | F5 |
| File | Sposta/Rinomina | F6 |
| File | Rinomina sul posto | Maiusc+F6 |
| File | Nuova cartella | F7 |
| File | Nuovo file | Maiusc+F4 |
| File | Sposta nel Cestino | F8, Canc, Cmd+Backspace |
| File | Elimina definitivamente | Maiusc+F8, Maiusc+Canc |
| File | Copia / incolla file tramite gli appunti | Cmd+C / Cmd+V |
| File | Copia percorso | Opzione+Cmd+C |
| File | Copia come contesto | Opzione+Maiusc+Cmd+C |
| File | Rinomina multipla… | Ctrl+M |
| File | Crea collegamento simbolico… | Ctrl+Maiusc+F5 |
| File | Mostra nel Finder | Maiusc+Cmd+R |
| File | Modifica attributi… | Cmd+I |
| Archivi | Comprimi | Opzione+F5 |
| Archivi | Estrai | Opzione+F9 |
| Operazioni | Esegui in secondo piano (in una finestra) | Opzione+Invio |
| Operazioni | Operazioni in corso | Opzione+Cmd+O |
| Ricerca | Cerca file | Cmd+F, Opzione+F7 |
| Ricerca | Cerca nel testo… | Maiusc+Cmd+F |
| Ricerca | Cerca con Spotlight | Opzione+Maiusc+Cmd+F |
| Comandi | Sincronizza cartelle… | Opzione+Cmd+S |
| Comandi | Avvia l'agente qui | Ctrl+Cmd+A |
| Comandi | Ripeti l'ultimo comando del progetto | Ctrl+Cmd+R |
| Comandi | Comandi personali, i primi nove | Ctrl+Opzione+1 … 9 |
| Riga di comando | Porta il focus nella riga di comando | Cmd+L |
| Riga di comando | Esegui in Bifora / nel terminale | Invio / Maiusc+Invio |
| Riga di comando | Inserisci nome / percorso completo del file | Ctrl+Invio / Ctrl+Maiusc+Invio |
| Riga di comando | Inserisci cartella corrente | Ctrl+P |
| Riga di comando | Interrompi il comando | Ctrl+C |
| Riga di comando | Mostra o nasconde il terminale | Ctrl+O |
| Riga di comando | Terminale o pannelli | Ctrl+Cmd+O |
| Riga di comando | Terminale a tutta finestra | Ctrl+Opzione+O |
| Riga di comando | Mostra o nasconde l'output dei comandi | Ctrl+Maiusc+O |
| Riga di comando | Cancella output | Cmd+K |
| Riga di comando | Svuota la riga, poi nasconde l'output | Esc |
| Riga di comando | Apri il Terminale qui | Opzione+Cmd+T |
| Git | Aggiungi allo stage / Togli dallo stage | Ctrl+S / Ctrl+U |
| Git | Commit… | Maiusc+Cmd+K |
| Git | Finestra dello stato | Ctrl+T |
| Git | Mostra differenze | Opzione+F3 |
| Git | Mostra file modificati | Ctrl+G |
| Git | Mostra cronologia | Ctrl+L |
| Risolvi conflitto | Conflitto precedente / successivo | Cmd+Freccia su / Cmd+Freccia giù |
| Risolvi conflitto | La nostra / la loro / entrambe, prima la nostra / entrambe, prima la loro | Cmd+1 / 2 / 3 / 4 |
| Risolvi conflitto | Salva e segna risolto | Cmd+S |
| Visualizzatore | Testo / Esadecimale / Formattato | Cmd+1 / Cmd+2 / Cmd+3 |
| Visualizzatore | Cerca, successivo, precedente | Cmd+F, Cmd+G, Maiusc+Cmd+G |
| Visualizzatore | Vai a una riga | Cmd+L |
| Visualizzatore | Testo più grande / più piccolo / solito | Cmd+= / Cmd+− / Cmd+0 |
| Visualizzatore, Confronto | Apri nell'editor alla riga | F4 |
| Visualizzatore, Confronto | Rileggi i file | Cmd+R |
| Confronto | Differenza successiva / precedente | Cmd+Freccia giù / Cmd+Freccia su |
| App | Impostazioni | Cmd+, |
| App | Manuale di Bifora | Cmd+? |
| App | Contrai | Cmd+M |
| App | Nascondi Bifora / Nascondi altre | Cmd+H / Opzione+Cmd+H |
| App | Esci | Cmd+Q |

Su una tastiera Mac i cui tasti funzione hanno altre etichette, tieni premuto **fn** per usare F1–F12, oppure attiva "Usa i tasti F1, F2 ecc. come tasti funzione standard" in Impostazioni di Sistema → Tastiera. Senza tastierino numerico usa Cmd++, Cmd+− e Cmd+\* per la selezione per gruppi. La maggior parte delle tastiere Mac non ha il tasto Ins: per selezionare usa Spazio o Maiusc+Freccia giù.

## 16. Risoluzione dei problemi e domande frequenti

La maggior parte dei problemi viene dai permessi di macOS, da `git` mancante o da un limite che Bifora pone di proposito. Cerca il sintomo qui sotto.

| Sintomo | Causa | Che cosa fare |
| --- | --- | --- |
| macOS chiede di nuovo l'accesso a Scrivania, Documenti o rete locale | L'app è stata ricompilata con una firma ad hoc, che cambia a ogni build | Concedi di nuovo l'accesso, oppure esegui una volta `Scripts/make-signing-identity.sh`: le build tengono poi una sola firma |
| Una cartella appare vuota o non si apre | La protezione della privacy di macOS ha negato l'accesso | Consentilo in Impostazioni di Sistema → Privacy e sicurezza → File e cartelle (o Accesso completo al disco) |
| Un repository non mostra il branch e i suoi comandi Git sono attenuati | Non ti sei fidato dei comandi nelle sue impostazioni | Riavvia Bifora, entra nel repository e scegli Fidati e usa git, se sai da dove viene |
| Non ci sono il menu Git né i pulsanti Git | Le funzioni git sono spente | Spunta Impostazioni → Per sviluppatori → Git → Attiva le funzioni git |
| I comandi Git sono disattivati, tranne Crea repository… e Clona repository… | Il pannello attivo non è dentro un repository | Entra nel repository |
| Non compaiono il branch né la colonna Git | `git` non è installato, o l'opzione è disattivata | Installa Xcode o i Command Line Tools (`xcode-select --install`), poi controlla Impostazioni → Per sviluppatori → Git |
| F8 chiede di eliminare definitivamente | Il volume non ha un Cestino, come la maggior parte delle condivisioni di rete | Conferma solo se sei sicuro; altrimenti annulla e copia prima i file altrove |
| "Questo archivio si può solo leggere…" | Dentro un archivio non si può rinominare né creare nulla, e non si può cambiare nulla in un `.rar`, `.cpio`, `.tar.zst`, `.jar` o `.tbz2`, in un archivio dentro un altro, o nella copia dell'archivio di un server | Estrai, modifica e comprimi di nuovo |
| "formato non supportato" durante la compressione | Quell'estensione non si può scrivere | Usa .zip, .tar, .tar.gz, .tgz, .tar.bz2, .tar.xz o .7z |
| Un programma interattivo (vim, top, ssh) si blocca o non stampa nulla | La riga di comando non ha un terminale e ha l'input vuoto | Premi Ctrl+C, poi eseguilo con Maiusc+Invio |
| Un comando non fa nulla con Invio | Un altro comando è ancora in corso | Aspetta, o fermalo con Ctrl+C |
| Maiusc+Invio apre Terminale e non il tuo terminale | Il terminale scelto non è più installato | Scegline un altro in Impostazioni → Terminale |
| "Mostrati i primi 20000 risultati" | La ricerca ha raggiunto il limite | Restringi nome, cartella, dimensione o data |
| La cronologia mostra "I 2000 commit più recenti" | La cronologia elenca al massimo 2.000 commit | Per quelli più vecchi usa `git log` dalla riga di comando |
| Una differenza termina con "il resto è stato tagliato" | Le patch molto lunghe vengono tagliate per mantenere reattiva la finestra | Esegui `git diff` dalla riga di comando |
| Il push fallisce: "invialo la prima volta dalla riga di comando" | Il branch non segue un branch remoto, e i remote sono più di uno e nessuno si chiama `origin` | Esegui una volta `git push -u <remote> <branch>` |
| Il push non riesce dopo aver corretto un commit: "rejected", "non-fast-forward" | Il commit corretto era già sul remote | Se nessun altro lavora su quel branch, esegui `git push --force-with-lease` dalla riga di comando |
| L'annullamento (revert) o il cherry-pick non riesce: "is a merge but no -m option was given" | Git deve sapere quale lato di un merge tenere | Esegui `git revert -m 1 <commit>` dalla riga di comando |
| Apri sul sito del remote: la pagina non esiste | Il sito è privato e non hai fatto l'accesso, oppure usa un programma che Bifora non riconosce dal nome | Accedi al sito; altrimenti cerca lì il file |
| Apri sul sito del remote: "non è su un sito che si possa aprire" | Il remote è una cartella, o il suo indirizzo usa un nome della tua configurazione di ssh | Dai al remote l'indirizzo completo: Git → Remote → Cambia indirizzo… |
| Una copia si ferma con un errore a metà | Il disco è pieno o una condivisione è scomparsa | Libera spazio o ricollegati, poi copia di nuovo; scegli Salta tutti per i file già presenti |
| La lingua non è cambiata | Vale dal prossimo avvio | Fai clic su Riavvia ora in Impostazioni → Lingua |
| Uscendo, Bifora chiede delle operazioni in corso | Ci sono ancora operazioni in secondo piano | Aspetta, o scegli Interrompi ed esci; il lavoro già fatto resta |
| F3 apre Quick Look, non il visualizzatore | Il visualizzatore di Bifora è spento | Spunta Impostazioni → Per sviluppatori → Visualizzatore → F3 apre i file nel visualizzatore di Bifora, o usa File → Visualizza con Bifora |
| F4 apre TextEdit | Non è stato scelto un editor | Sceglilo in Impostazioni → Per sviluppatori → Editor e agente |
| Un server SFTP non si raggiunge, o rifiuta l'accesso | ssh non riesce a collegarsi con ciò che sa | Prova `ssh utente@server` nel Terminale: Bifora usa le stesse chiavi e lo stesso `~/.ssh/config` |
| Comprimere, i checksum o git sono disattivati | Il pannello attivo è su un server SFTP | Copia prima i file su questo Mac |
| L'agente dice che Bifora non accetta richieste | L'opzione MCP è spenta | Spunta Agenti in Impostazioni → Per sviluppatori → Editor e agente |
| Comandi del progetto dice «Nessun file di progetto qui» | Nessun file di progetto nella cartella, né sopra di essa dentro il repository | Vai nella cartella del progetto |
| «Niente da mettere al posto di {other}» | Un segnaposto non ha niente da mettere, qui perché l'altro pannello è su un server | Cambia i pannelli, o il comando |

### Domande frequenti

**Posso annullare una copia, uno spostamento o un'eliminazione?** No. Preferisci F8 (Cestino) a Maiusc+F8, che non si può annullare.

**Dove sono salvate le impostazioni?** Nel dominio di preferenze `it.santin.Bifora`. Per farne una copia o azzerare Bifora usa `defaults export it.santin.Bifora copia.plist` e `defaults delete it.santin.Bifora` mentre l'app non è in esecuzione.

**Perché F4 apre l'editor sbagliato?** F4 usa l'editor scelto in Impostazioni → Per sviluppatori → Editor e agente e, senza una scelta, l'app predefinita per il testo semplice.

**Posso sfogliare un commit come una cartella?** Sì. Ctrl+L mostra la cronologia nell'altro pannello; Invio su un commit apre i suoi file com'erano allora.

**Un agente collegato via MCP vede tutti i miei file?** No: solo ciò che mostrano i pannelli e ciò che selezioni. Può mostrarti dei file, ma non modificarli, spostarli o cancellarli, e solo i programmi del tuo utente possono raggiungere Bifora.
