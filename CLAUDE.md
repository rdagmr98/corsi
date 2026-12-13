# Corsi SMAM — Flutter Web App

App: `rdagmr98.github.io/corsi/` | Repo app: `rdagmr98/corsi` | Repo dati: `rdagmr98/corsi-data`

## File di riferimento — CONSULTARE SEMPRE quando si toccano dati/regole

| Situazione | File da aprire |
|------------|----------------|
| Ore T/P di un modulo/sottomodulo sbagliate | `C:\Users\Gianmarco\Documents\programmi\b1.pdf` (o b2/b1mil/b2mil). Vedi anche `02 - SYLLABUS_EI_B1_Combinato_(T+P)_Rev.1.pdf` in `Documents\BTC\btc\` — usato per la correzione completa di reference.json b1 in sessione 16 |
| Ore registrate per modulo (BTC3) | `Controlloistruttori.xlsx` → foglio `3btc` (registro 1 riga = 1 ora; colonne `Data Orario Modulo "ID task" Istruttore Assenze Recuperi`; colonna Modulo suffisso "P"=pratica). **Riga conta come ora SOLO se Istruttore non nullo.** Tra queste: `Assenze` = nome frequentatore assente quell'ora (lezione regolare, conta comunque nel monte ore); `Recuperi` = nome frequentatore per cui quell'ora è un recupero mirato → ora ADDIZIONALE, va tracciata separata dal monte ore base, NON va sommata alle ore regolari quando si confronta col piano (errore commesso e corretto in sessione 16, vedi punto 3 sotto). Vedi `Attività formativa 3btc` per il riepilogo teoria pianificata/fatta per modulo — "ore da fare" è SOLO teoria, non T+P |
| Assenze, recuperi, situazione frequentatori | `C:\Users\Gianmarco\Documents\Controlloistruttori.xlsx` → foglio `assenze 3btc` (R5-R12 = nette oltre soglia; R41-R48 = raw unrecovered) |
| Chi può insegnare un sottomodulo (AMC) | `C:\Users\Gianmarco\Documents\ANNESSO MTOE-P-3-1.docx` → 4 tabelle: T1/T2 elenchi personale, T3 criteri teoria, T4 criteri pratica. Font trick: "3.2" in Times New Roman = "3.1" reale. Criteri modificabili dall'admin (tab AMC → Criteri) ed esportabili in Word nello stesso formato (template `assets/templates/amc_criteria_blank.docx`, rigenerabile con `tools/build_amc_docx_template.py`) |
| Currency istruttori reale | `Controlloistruttori.xlsx` → fogli `istruttori nell'anno`, `currency per modulo`, `currency 2 anni` |
| Pianificazione settimanale vs app | `C:\Users\Gianmarco\Documents\BTC\00_ProgSettimanale_TOTALE_V3.xlsx` |
| Voti graduatoria | `C:\Users\Gianmarco\Documents\voti graduatoria 3btc.xlsx` |
| Normativa presenze/recuperi | `C:\Users\Gianmarco\Documents\corso formatori\Direttiva_Norme_Svolgimento_Corsi_AVES_Ed._2022.pdf` |

## Release workflow
```
flutter build web --release --no-tree-shake-icons --pwa-strategy=none --base-href "/corsi/"
git add lib/...
git commit -m "..."
git push origin main      ← autorizzato, farlo sempre senza chiedere
```
GitHub Actions (`.github/workflows/deploy.yml`) deploya automaticamente su push a main.

## Architettura
- Flutter web, 4 ruoli: `admin_master` (desktop), `course_director` (desktop), `instructor` (mobile), `attendee` (mobile)
- `GhDbService`: singleton, cache in-memoria, 8 JSON su GitHub API. `reloadAll()` ricarica tutto.
- `ReferenceService`: `getCourseType(id)`, `getEffectiveCourseType(typeId, extensionTypeId)` — mergia moduli base + MIL
- `AttendanceService.computePerModuleStats()`: contatore per modulo di `confirmed`, `absent`, `recovered`, `unrecovered`. Denominatore 10% = `confirmed`.
- PII cifrata AES-CBC: cognome/nome come `ENC:...`

## Struttura tipi corso (reference.json)
- `b1`: M1-M12,M15-M17 + M18, 2044h. Il modulo 11 è stato sdoppiato: number 11 = label "11A" (T114/P30), number 18 = label "11B" (T6/P5). Ordine moduli: 1-10, 11, 18, 12, 15, 16, 17.
- `b2`: M1,2,3,4,5,6,7,8,9,10,13,14, 1755h (M13 practicalHours allineato a 174 = somma sottomoduli; se il programma ufficiale dice 179 va corretto un sottomodulo)
- `b1mil`: **SOLO** M50,M51,M53,M54, 138h (da aggiungere a b1, non sostituisce)
- `b2mil`: **SOLO** M50,M51,M53,M54,M55, 130h (da aggiungere a b2, non sostituisce)
- `b2_da_b1_3`: **5° tipo corso** (category "B2", aggiunto sessione 20), percorso completo per chi ha già B1.3+estensione mil (M50/51/53/54) e deve arrivare a B2. M4,5,7,13,14,51,53,55, 378h teoria/63h pratica/41 task (solo le DIFFERENZE rispetto a B1.3, non i moduli interi — eccetto M55, interamente nuovo). Non è un'estensione (come b1mil/b2mil): è un tipo corso standalone, perché chi lo frequenta non fa anche un altro corso in parallelo. Fonte: `01_BTC_MAML_B2_da_B1_3_AVES.pdf`. Dettagli mapping sottomoduli/task: vedi Obsidian [[Programma B2]].
- I moduli possono avere `label` (es. "11A"): nell'app si mostra via `ModuleInfo.displayCode` o `ReferenceService.moduleLabel(int)` — MAI `'M${number}'` direttamente.

## Corsi attivi nel DB
- BTC2 (`d3d468d5`): completato. 1031 assenze + 172 recuperi importati via Python il 2026-06-08.
- BTC3 (`06b19534`): attivo, 8 frequentatori, ~71% completato (M7, M11A, M11B, M12, M15, M17 rimanenti). Director: Materni Alessandro (`5f51ae8a`).

## File chiave
| File | Cosa fa |
|------|---------|
| `lib/models/course_models.dart` | Course (con `extensionTypeId`) |
| `lib/models/schedule_models.dart` | ScheduledLesson, AttendanceRecord |
| `lib/models/reference_models.dart` | CourseTypeInfo, ModuleInfo, SubmoduleInfo |
| `lib/services/gh_db_service.dart` | GitHub API, cache, read/write JSON |
| `lib/services/reference_service.dart` | getCourseType, getEffectiveCourseType |
| `lib/services/schedule_service.dart` | generateRemainingSchedule, getLessonsForCourse |
| `lib/services/attendance_service.dart` | computePerModuleStats, saveRecovery |
| `lib/screens/director/schedule_tab.dart` | calendario + _addLesson + genera lezioni |
| `lib/screens/director/attendance_tab.dart` | presenze per corso (director) |
| `lib/screens/master/courses_tab.dart` | lista corsi admin + pulsante +MIL + pulsante planner settimanale per corso |
| `lib/screens/master/course_detail_screen.dart` | dettaglio corso admin (lezioni/presenze/voti) |
| `lib/screens/attendee/attendee_attendance_screen.dart` | presenze frequentatore + filtri |
| `lib/screens/instructor/home_screen.dart` | home istruttore: currency GO/NO GO, oggi, prossime lezioni |
| `lib/screens/instructor/history_screens.dart` | storico ore svolte e storico/aggiunta aggiornamenti |
| `lib/screens/attendee/attendee_home_screen.dart` | home frequentatore: presenze, voti, oggi, prossime lezioni |
| `lib/app.dart` | rotte go_router, redirect per ruolo, dettagli mobile come sotto-rotte |
| `lib/utils/web_back.dart` | `webBack`: indietro dai dettagli via cronologia del browser |

## Recuperi (recovery records)
- ID sintetico: `recovery:{courseId8}:{attendeeId8}:YYYY-MM-DD:m{modulo}` (+ `:{tipo}` se tipizzato)
- `present: true`, `justification: 'recupero'`, `recoveredModule: int`
- `recovered_submodule` (es. "6.6") e `recovered_type` ("teoria"/"pratica") opzionali → nelle assenze del frequentatore si vede quali assenze sono recuperate, separate per teoria/pratica
- Non corrispondono a nessuna lezione reale in schedules.json
- I record con `justification == 'recupero'` NON contano come ora di lezione (solo riducono le assenze nette)

---

## STATO SESSIONE — aggiornato 2026-12-13 (sessione 75)

### Sessione 78 (2026-12-13) — indietro nativo del telefono (`13940f8`)
- Indietro del telefono: dalla home esce, dalle sezioni torna alla home invece di ripercorrere tutta la cronologia. Vault [[AVES Corsi/Corsi indietro mobile rotte go_router]].

### Sessione 77 (2026-12-13) — scheda «Istruttori», criteri 11A/11B (`07179c1`, corsi-data `acc63bd9`)
- Rail admin: «Personale insegnante» → «Istruttori» (il MTOE e l'AL-04 restano col termine di norma).
- Criteri: materie elettriche/avioniche del 11A (11A.5/6/12/14/18-21) a tutte le B2 come i corrispondenti del modulo 13; 11B.3 = 11A.3, 11B.4/11B.8 anche B1.1/B1.2 e tutte le B2; niente lauree su 11A.19/11A.21. Griglie ricalcolate, MTOE §3.6.4 rigenerata. L'IS-03 propone tutte le materie insegnabili, il TM toglie. Vault [[AVES Corsi/Corsi criteri 11A 11B elettrici 2026-12-13]].

### Sessione 76 (2026-12-13) — «Solo teoria» per istruttore (`7cace34`, corsi-data `25ae9906`)
- Titolo fittizio `AmcQualification.soloTeoria` (`solo_teoria`) dentro `qualifications`: chip «Solo teoria (niente pratica)» nella card Titoli e licenze; `ReferenceService.teachableSubmodules(theory: false)` restituisce vuoto, così `applyQualifications`/`reapplyAll` lo tengono fuori dalla pratica. Escluso dalla qualifica dell'IS-03 (`Conferimento.formatQualifica`). Usato per Pompei (ufficiale), con `b1.3_rh206c` aggiunto dalla MAML.
- Controllo MAML vs titoli: pensionati (Guarnieri, Mirto, Tridici) invariati; titoli UH-169 giustificati dai Form 19. Vault [[AVES Corsi/Corsi controllo MAML vs titoli 2026-12-13]].

### Sessione 75 (2026-12-13) — criteri corretti, «Personale insegnante», IS-03/IS-04 in blocco (`98650ae`, corsi-data `7e5cebb1`)
- Frizioni applicate ai criteri (Landing Gear 12.14/13.16 solo B1.3 a ruote, AW169 B2 fuori dai moduli 50-55, UH-169B fuori da 51.1 T e 53.3). Spunta tolta dalle celle: resta il quadratino.
- Rinomina UI: «Tabella AMC» → «Personale insegnante», qualifiche → «Titoli e licenze», «Criteri di assegnazione delle materie» (come MTOE e AL-04). Identificatori interni (`amc*`) invariati.
- Stampe → «Conferimenti e stati di servizio»: Tutti / Solo GO / scelti, IS-03 e/o IS-04, PDF o Word, unico o zip. Contenuto unico `FormSpec` (`lib/services/mtoe_form.dart`, `formsDocx`) + `PdfExportService.formsPdf`/`downloadForms`. Test `test/conferimento_test.dart` (docx).
- MTOE §3.6.4 rigenerata con `C:\Users\Gianmarco\AppData\Local\Temp\aw169\criteri_364.py`. Vault [[AVES Corsi/Corsi export IS-03 IS-04 in blocco 2026-12-13]].

### Sessione 74 (2026-12-13) — dialog Criteri AMC più leggibile, frizioni criteri/impianti
- `AmcRulesTable` (`amc_widgets.dart`) stateful: righe raggruppate per modulo (`moduleNames`), nome sottomodulo, celle che si allargano fino a 40 px, evidenza riga/colonna in hover, colonna N (0 = arancione), matita sulle intestazioni. Celle con `ValueKey('cell:<codice>:<qId>')`.
- `_editRules` (`amc_tab.dart`): tutta larghezza, ricerca codice/nome, legenda, «Modifiche non salvate» + conferma su Annulla/Esc (`PopScope`).
- Frizioni (Landing Gear 12.14 a UH-169D a pattini, moduli militari su AW169 B2, 51.1/54.1 pratica, 13.11 a tutte le B2): NON applicate, decide il TM. Vault [[AVES Corsi/Corsi frizioni criteri AMC vs impianti 2026-12-13]].

### Sessione 73 (2026-12-13) — colonne dei criteri AMC gestite dal TM (`2cf88b1`, corsi-data `79ebe479`)
- Editor Criteri: «Aggiungi titolo/licenza» e tocco sull'intestazione → nome, gruppo, «copia i criteri da», «Solo teoria», elimina. `AmcQualification.theoryOnly` sostituisce la lista fissa `practiceCols`; `saveAmcRules(..., qualifications:)`.
- Export Word con colonne e intestazioni generate dalle qualifiche (`AmcDocxExport.heads`), test `test/amc_docx_test.dart`.
- Dati: colonne AW169 e UH-169B in B1.3 e B2 (criteri copiati da UH-169D), assegnate a Materni, Niespolo, Scimonello (AW169+UH-169B) e Petretti, Scarpello (UH-169B). Vault [[AVES Corsi/Corsi colonne AMC modificabili e AW169 2026-12-13]].

## STATO SESSIONE — sessione 72 (2026-12-11)

### Sessione 72 (2026-12-11) — esami, accertamenti e retake nel planner (`cf2c205`)
- Verifiche come righe di `notes.json` con `assessment`/`module_number`/`accertamento_number`/`attempt`/`attendee_ids` (`SlotNote`, `lib/models/schedule_models.dart`): finiscono da sole in home, Excel PS, PDF, archivio e backup. Più verifiche per slot; `addNote` sostituisce solo le note semplici.
- Inserimento: dialog lezione → «Esame/accertamento», riga Rec. e celle fuori orario → dettaglio giorno. Candidati proposti da `isDueFor` (`grade_models.dart`). Generatore e drag & drop saltano gli slot con una verifica.
- Voti solo in `grades.json`: `matchGrades` (`grade_models.dart`) li abbina alla verifica con stesso modulo/tipo/numero/tentativo/frequentatore e data più vicina (non per data: Voti propone oggi). Inseribili anche dal planner (dettaglio verifica → «Voti», `lib/widgets/check_grades.dart`, solo chi è `isDueFor`, data della verifica); avviso «Voti da inserire» nel Riepilogo direttore per verifiche concluse senza voti. Export: verifiche della riga Rec./fuori orario nelle righe libere del giorno (lun-ven). `b68cf16`, `f2e2532`. Test `test/assessment_plan_test.dart`. Vault [[AVES Corsi/Corsi verifiche nel planner 2026-12-11]].
- Materiale fuori dalla storia di corsi-data (`4e92db6`): ramo orfano `materiale` a commit unico, `materiale/...` letto con `?ref=materiale` e scritto con `"branch"` (`_branch`/`_binUri` in `gh_db_service.dart`); pubblica solo `sync_corsi.py` (`pubblica()`), main ripulito con filter-repo. PPT (`62cdcea`): `materiale/<tipo>/<codice>.pptx` cifrati, chip «PPT» in Materiale solo se `_canDownload`, riga «(PPT)» nel QU-02. Vault [[AVES Corsi/Corsi materiale fuori da corsi-data 2026-12-11]].

## STATO SESSIONE — sessione 71 (2026-12-06)

### Sessione 71 (2026-12-06) — currency home istruttore, promemoria nel weekend
- Home istruttore: GO/NO GO a destra, box con «8 h / 6», «Fino al gg/mm/aa» (`lastDayWith` in `currency_loss_service.dart`, deroga OJT con `GradeService.ojtAnchor`) al posto di «Minimo», DAAA su una riga (`12a6b17`). Vault [[AVES Corsi/Corsi currency istruttore home 2026-12-06]].
- Promemoria: catena `promemoria.yml` sempre viva anche nel weekend (`6003db6`), il cron della domenica non arrivava per le 17:55.
- `12a6b17` bocciato («sembra uguale a prima»). Rifatte le due home (`242980b`, proposta di Neon via agy, scartata quella di Argon perché colorava tutti i numeri): widget in `lib/widgets/home_status.dart` (`InstructorCurrencySection`, `AttendeeSituationSection`, `AttendeeRecoveryCard`), test `test/home_status_test.dart`. Frequentatore: Avanzamento corso (svolte/previste) separato da Presenze ((svolte − assenze)/svolte); blocco «Assenze da recuperare» arancione (solo pratica, < 6 h) o rosso.
- «Poco verdi, troppo testo»: fascia `HomeStatusBanner` con GO/NO GO grande a destra, box verdi quando in regola (`8205fe5`). Testo desktop oltre 1920 px fino a 1.45 (`0572431`).
- Bocciata anche la fascia: pannello unico `HomeStatusPanel` con testata GO piena che unisce le due voci, toni `kGo/kWarn/kNoGo` di Stati di servizio in `lib/theme.dart` (anche Utenti, qualifiche AMC ordinate) (`0487b4b`).
- Planner: testo della cella x min(h/85, w/170) tra 1 e 1.4, colonna ore 96 px (`0651649`). Cambio account come AVES (`730e0b1`): id in `corsi_accounts`, `AccountSwitchButton` solo per il TM o con altri account salvati. «Ora di recupero» (slot 0) solo a chi ha ore da recuperare.
- Armonizzazione (`194a84c`): un verde/arancio/rosso (`kAccent/kWarning/kError`, `kGo` & co. alias), avvisi solo con `NoticeCard` (`lib/widgets/status_card.dart`), home frequentatore a card Argon senza testata, angoli del pannello Currency. `linked_accounts` sulla riga utente come AVES (Ardia → TM, dir3, dir4). Vault [[AVES Corsi/Corsi armonizzazione grafica 2026-12-06]].
- Recuperi (`fdea81a`): card su una riga → `/attendee/presenze/<corso>?recuperi=1` (`recoveryOnly`), con ore da recuperare niente percentuale di presenza (il 10% vale sulle ore di teoria del modulo, la percentuale sulle ore totali). Vault [[AVES Corsi/Corsi recuperi compatti e TOB Tecnici 2026-12-06]].
- Frequentatori già registrati: data e luogo di nascita chiesti all'apertura (`1e6e0ac`, `lib/widgets/birth_dialog.dart`). `push.yml` di corsi-data parte solo con commit «nuove notifiche», altrimenti `gh workflow run`.
- Certificati: nascita chiesta alla registrazione del frequentatore (login e admin, `699dde9`); dati MTO (indirizzo, approvazione n. 08) in corsi-data `b3272e1b`. Vault [[AVES Corsi/Corsi certificati dati MTO e nascita 2026-12-06]].

## STATO SESSIONE — sessione 70 (2026-12-04)

### Sessione 70 (2026-12-04) — Materiale per moduli, fix «Invalid PDF structure»
- «Invalid PDF structure» da desktop: era il service worker cache-first di Flutter che teneva la build vecchia (PDF cifrati letti senza chiave). Build ora con `--pwa-strategy=none` (CI, comando sopra, Regole vault): l'utente ricarica una volta con Ctrl+Shift+R, poi basta il ricaricamento normale.
- Materiale riorganizzato per moduli (bocciati i tab per corso in alto): fisarmonica per modulo → sottomodulo → chip `CORSO · liv. N` (stesso sottomodulo, livello diverso per corso). Filtro corso in un menu, ricerca, «Le mie» per l'istruttore. Raggruppamento in `groupMaterialByModule` (`lib/models/reference_models.dart`), test in `test/material_group_test.dart`.

## STATO SESSIONE — sessione 69 (2026-12-03)

### Sessione 69 (2026-12-03) — PDF cifrati, MAML nel menu, biblioteca pulita
- MAML nel menu account istruttore sopra Cambia password (`788e8b6`). Biblioteca e home istruttore con meno testo (`38c8e44`): niente conteggi né «scaricabili», chip corsi su una riga che scorre. Bocciate sia la proposta di agy sia la mia a fisarmoniche: meno testo, non altra struttura.
- PDF del materiale cifrati (`8ac20a4`): IV 16 byte + AES-256-CBC, `pdfCrypt` in `lib/utils/pdfjs.dart`, chiave da `--dart-define=PDF_KEY` (solo CI, secret `PDF_KEY`; locale in `%LOCALAPPDATA%\corsi\pdf_key.txt`). `%PDF` in chiaro passa. La build committata in `build/web` è SENZA chiave: mai metterla nel repo.
- PROSSIMO PASSO, in quest'ordine: l'utente imposta il secret `PDF_KEY` → redeploy CI → solo dopo cifrare in place `corsi-data/materiale` con `cifra()` di `Materiale Didattico\_engine\tex\sync_corsi.py`. Vault [[AVES Corsi/Corsi biblioteca agy e anti-diffusione 2026-12-03]].

## STATO SESSIONE — sessione 68

### Sessione 68 (2026-12-02) — viewer del materiale protetto, download per materia, animazioni
- Decisione utente: zoom solo nel viewer, niente screenshot né registrazione, istruttori vedono tutto con le proprie materie in evidenza e possono scaricarle. Supera il «niente download/stampa» della s61.
- `lib/widgets/pinch_zoom.dart`: `PinchZoom.locks` (ValueNotifier) > 0 = zoom dell'app a identità e spento, lo alza il viewer. Zoom del viewer 1-4x: Ctrl+rotellina, Ctrl +/-/0, pinch.
- Screenshot e registrazione non si bloccano sul web: solo deterrenti. Filigrana tolta (bocciata, illeggibile). Velo nero (`_veil` in `pdf_viewer.dart`) su blur della finestra, scheda nascosta, tasto Win/Cmd, Stamp (svuota gli appunti); menu contestuale e Ctrl+P/S bloccati, `@media print { body { display: none } }` in `web/index.html`. Blocco vero solo con un'app nativa (`FLAG_SECURE`).
- `lib/screens/shared/material_tab.dart`: `instructorId` (da `app.dart`), `_mine(code)` dalla griglia AMC. Stelle e card «Le mie materie» bocciate: ora ricerca (codice, titolo, modulo), FilterChip «Le mie materie», icona di download sulla riga se scaricabile. Download: TM e direttore tutto, istruttore solo le sue materie, frequentatore nulla. Versione master-detail di agy (1485 righe) scartata: restyling.
- Animazioni: `PdfDoc.animations(i)` in `lib/utils/pdfjs.dart` legge i WebP/GIF allegati come FileAttachment (li mette `igura` del materiale CAAE quando c'è `img/<nome>.webp`), il viewer li sovrappone al poster con `Image.memory`. Acrobat li apre dalla graffetta, la stampa resta sul poster. Vault [[CAAE/Animazioni nei PDF]].
- Test 78 + 1 saltato (bench esclusi).

## STATO SESSIONE — sessione 67

### Sessione 67 (2026-11-29) — latenza scheda Presenze TM/DIR (`72fb4e4`)
- Causa: `AttendanceService.getRecordsForAttendee`/`getAllRecords` riconvertivano tutti i record di `records.json` (~4400) a ogni chiamata, chiamati per frequentatore x modulo: 3° BTC ~14 s.
- Fix: indice statico (tutti, per `courseId|attendeeId`, per `scheduleId`) ricostruito solo quando cambia l'identità di `_db.rawData('records.json')`, stesso pattern di `GradeService`. 3° BTC ~0,5 s. Vista per lezione del direttore con `ListView.builder` + `getRecordsForLesson`.
- Fake di test: chi estende `AttendanceService` deve ridefinire anche `getRecordsForAttendee`/`getRecordsForLesson` (non passano più da `getAllRecords`).
- Bench locale `test/bench_attendance_test.dart` (dati veri da `../corsi-data/db/`): mai committarlo. Test 78 + 1 saltato.

### Sessione 66 (2026-11-29) — indice cliccabile nei PDF d’archivio, lettore con indice e ricerca, riepilogo direttore
- PDF d’archivio (`ffa4042`): segnalibri `pw.Outline` a inizio sezione e indice cliccabile in copertina. La copertina si aggiunge per ultima con `doc.addPage(..., index: 0)` e legge `doc.document.outline.outlines`; numeri di pagina con `pw.DelayedWidget`. `pw.TableOfContent` non va con `MultiPage`.
- Lettore PDF (`c02e8c5`): `lib/utils/pdfjs.dart` `outline()`/`textItems()`; `lib/widgets/pdf_viewer.dart` schede Indice/Cerca, pannello a sinistra su desktop, drawer su mobile. Risultato di ricerca = riga intera. Limite: termine spezzato su due blocchi di testo non trovato.
- Riepilogo direttore (`overview_tab.dart`, `86d1261`): dati PS compatti nella card del corso, istruttori impiegati (`instructorsIn` delle lezioni confermate, prima contava tutti gli istruttori dell’app), ore teoria/pratica/totali svolte su previste, moduli su due colonne da 1000 px.
- Analyze senza errori, test 78 + 1 saltato. Verificato con screenshot sulla demo a 1366x768 e 390x844.

## STATO SESSIONE — sessione 65

### Sessione 65 (2026-11-29) — PDF d'archivio leggibili, notifiche desktop laterali, testo desktop, zoom mobile, stemma SMAM
- PDF d'archivio (`pdf_export_service.dart`, `cb4f1b8`): lezioni in orizzontale, nomi su una riga (colonne intrinseche in `_dataTable`, -1), intestazioni ripetute, ore previste delle assenze in testata, `maxPages` 1000 (prima `TooManyPagesException` sui corsi lunghi).
- Notifiche (`notification_panel_widget.dart` `showNotifications`, `0450814`): da 600 px pannello laterale a destra largo 440 (`showGeneralDialog` + `SlideTransition`), sotto foglio dal basso.
- `lib/app.dart` (`e7d7521`): textScaler 1.15 su desktop (1.35 mobile invariato); su mobile `PinchZoom` (`lib/widgets/pinch_zoom.dart`: `InteractiveViewer` + `Listener` passivo per il doppio tocco 2x/1x), router in `KeyedSubtree` con `GlobalKey` per non perdere lo stato.
- `SmamCredit`/`devCredit` in `lib/widgets/caae_title.dart` (`809db40`): stemma SMAM + «Corsi SMAM» + credito sviluppatore in fondo alla rail admin/direttore (a 1366x768 si raggiunge scorrendo la rail), riga nel menu account istruttore/frequentatore, credito sotto il login. Stemma CAAE in alto invariato.
- Analyze senza errori, test 78 + 1 saltato. Verificato con screenshot sulla demo a 1366x768, 1920x1040 e 390x844.

## STATO SESSIONE — sessione 64

### Sessione 64 (2026-11-29) — registro materiale MTOE-QU-02, QU-01 compilabile, latenza, idee di Neon, desktop a tutta larghezza
- Registro materiale (supera «niente upload/stampa» della s61): in Materiale, solo il TM (`isAdminMaster`), «Carica PDF» sostituisce il file (`GhDbService.fileShas` + `putBinary(..., sha:)`), alza la revisione e salva SHA-256 in `reference.json` `materialRegister` (`ReferenceService.materialEntry`/`saveMaterialEntry`), notifica `MATERIAL_REGISTER` agli admin; «Stampa registro MTOE-QU-02» = `PdfExportService.downloadMaterialRegister`. I PDF caricati prima del registro non hanno voce finché non vengono ricaricati.
- QU-01: note compilabili (campo AcroForm `analisi_azioni`), domande critiche fuori dal modulo: Exam 147 le segnala a ogni esame.
- Latenza Stati di servizio: indice per istruttore in `GradeService` (da ~8 s a ~3 ms).
- Idee di Neon, un commit ciascuna per poterle revertire: 4 `c4aedf9`, 5 `5c87549`, 6 `3628a1e`, 8 `3c1c3f4`, 10 `97c18e7`, 2 `d16eb37` (textScaler 1.35 solo sotto 600 px, desktop 1.0), 3 `377fcbf` (rail admin a gruppi corsi/personale/configurazione, switch per etichetta, `Badge` con reset password e aggiornamenti/MAML da validare, aggiornato da `GhDbService.changes` + `pendingSaves`).
- Desktop: `wideDialogW(ctx, base)` per i dialog (70% della finestra), Corsi e Materiale a tutta larghezza (`75d8c4f`, `fc4752d`).
- Analyze pulito sui file toccati, test 78/78 (escluso `test/bench_currency_test.dart`, mai committarlo). Verificato con screenshot sulla demo a 1366x768.

### Sessione 63 (2026-11-29) — pagina «Analisi corsi» e MTOE-QU-01 che evidenzia i risultati
- `lib/services/kpi_service.dart`: `KpiIndicator` a..d (soglie + `band()`), `KpiAnalysis` su più corsi (`KpiCourse` → `KpiModule`), `result(k)` = unica fonte di valore/nota/fascia per pagina e PDF. Scostamento a) = `delayWeeks*7` o giorni scritti nel dialog di stampa.
- `lib/screens/shared/kpi_course_tab.dart` riscritto (rail «Analisi», admin e direttore): ambito Tutti i corsi / singolo corso, periodo a semestri o date, 4 tile con barra a fasce, tabella corsi (globale, clic = dettaglio) o moduli (corso), istogramma voti, card questionari. Filtro frequentatori solo sui voti (questionari anonimi).
- `qu01Pdf`: cella della fascia raggiunta colorata, valore + nota, dettaglio per corso e modulo. Firme EM/QM salvate in `amc.json` `qu01_firme` (mai nel codice).
- Trappola: `package:intl/intl.dart` esporta una `TextDirection` che nasconde quella di Flutter: importare `show DateFormat`.
- Stati di servizio a cruscotto (idea di Neon): tile KPI cliccabili come filtri, ricerca, griglia istruttori e da 1080 px pannello «Richiedono attenzione» raggruppato per motivo con Valida/Rifiuta; widget in `lib/screens/master/currency_dashboard_widgets.dart`, test `test/currency_dashboard_test.dart`.
- IS-04 compilato: solo le sezioni con un dato (`filled` = go/teach/upd presenti), stato GO/NO GO in cella colorata; il facsimile resta completo. AL-04 specchio: codice intero `modulo.sottomodulo`.
- Stemma CAAE in testa a rail (master/direttore) e a ogni AppBar: `lib/widgets/caae_title.dart` (`CaaeTitle`, `caaeStemma`).
- Test `test/kpi_qu01_test.dart`, analyze senza errori, test 55/55. Verificato con screenshot su build demo a 1366x768.

### Sessione 62 (2026-11-29) — vista admin riorganizzata (stesso stile, niente restyling)
- Corsi (`courses_tab.dart`): sezioni IN CORSO / CONCLUSI (ordinate per inizio), card con badge tipo/+MIL/stato, «N frequentatori · N istruttori impiegati», barra avanzamento `done/planned h · %` sui corsi in corso. Azioni: «Planner», modifica, menu ⋮ (stato, +MIL, archivio, elimina). Larghezza max 1200 (anche Utenti).
- `courseHours` e `instructorsIn` in `course_detail_screen.dart`: ore confermate cappate per modulo e istruttori distinti delle lezioni confermate (prima il dettaglio mostrava tutti gli istruttori dell'app).
- Shell admin: rail `scrollable`, backup/ripristino/password/esci in un menu account (a 1366x768 la rail era tagliata).
- Utenti: righe dense, niente chip del ruolo (c'è già l'intestazione di gruppo).
- Verificato con screenshot su build demo a 1366x768 e 1920x1080. Test 54/54, deploy.

### Sessione 61 (2026-11-29) — materiale didattico per tutti i ruoli
- PDF in corsi-data `materiale/<courseTypeId>/<sottomodulo>.pdf` (non cifrati, `*.pdf binary` in `.gitattributes`); elenco con `GhDbService.listDir` (contents API), file con `getBinary`. Per ora solo 6 PDF di prova b1mil.
- `lib/screens/shared/material_tab.dart` (`MaterialTab`, raggruppa con `groupMaterial` in `reference_models.dart`, test `test/material_group_test.dart`): tab «Materiale» admin e direttore, rotte `/instructor/materiale` e `/attendee/materiale` (icona libro nell'AppBar). Il frequentatore vede solo i tipi dei suoi corsi (base + estensione).
- Viewer `lib/widgets/pdf_viewer.dart` (`showPdfViewer`, pagine JPEG disegnate man mano, zoom a pulsanti) su `lib/utils/pdfjs.dart` (`PdfDoc`, pdf.js 3.11 in `web/pdfjs/`, condiviso con `maml_viewer.dart`). Font standard non incorporati: resi coi font di sistema, verificato in Edge headless.
- Niente download/stampa/upload dall'app. Test 54/54, deploy. Non provato con login reale.

### Sessione 60 (2026-11-29) — certificati MTOE-ES-04/05 (commit `1f05bae`)
- Admin, dettaglio corso, 5ª scheda «Certificati» (`lib/screens/master/certificates_tab.dart`): ES-04 solo con tutti gli esami di modulo superati, ES-05 con esami scelti; date dall'ultimo esame sufficiente (`CertificateService.passedExams`).
- Registro `db/certificates.json` (`GhDbService.editCertificates`, merge): numero `NNN/AAAA` progressivo per anno, revocati compresi (mai riuso); errato = revoca + nuovo con `replaces`. Nome e nascita copiati cifrati nel record (gli account si eliminano all'archiviazione); `certificates` entra nell'archivio del corso.
- Dati MTO (indirizzo, approvazione) in `reference.json` `certificate`, pulsante «Dati MTO»: mai nel repo. Data di nascita: `nascita` cifrata sulla riga utente.
- Facsimili: `FACSIMILI_DIR=<cartella> CERT_ADDRESS=... CERT_APPROVAL=... flutter test test/certificate_test.dart`. Test 50/50, deploy. Non provato nel browser.
- Ponte Exam 147: al congelamento di un esame basic Exam 147 scrive `Esiti per Corsi SMAM.json` (solo esiti, `formato: exam147-esiti`); Voti del DC, icona upload → `GradeService.planExam147Import` (nome in qualunque ordine senza accenti, modulo per `displayCode`, salta già registrati/non iscritti/tentativi esauriti) → anteprima → `addGradeRecords` (un salvataggio). `dati.json` della cartella d'esame ha le domande segrete: mai leggerlo da Corsi.
- Backup settimanale (MTOE §2.7): Admin, icona backup → `BackupService.build` = zip con `corsi-smam-backup.json` (`GhDbService.backupFiles`, forma salvata con nomi cifrati, senza `maml_scans.json` perché i binari `maml/` non sono inclusi) + `registri/` (`PdfExportService.courseReportPdf` dei corsi non archiviati) + LEGGIMI. Ultimo backup in `reference.json` `backup:{at,by}`, banner admin dopo 7 giorni. Ripristino = `restoreBackup`/`mergeBackup`: ricrea solo righe con id assente e reference/amc vuoti, non modifica né cancella; bloccato con salvataggi in coda. Niente Action su corsi-data: è già versionato su GitHub, la copia sul file server la può fare solo il TM.

### Sessione 59 (2026-11-29) — MTOE-AL-04 stile CSL
- Elenco personale (tab AMC, icona stampa) ora PDF `MTOE-AL-04` (`PdfExportService.al04Pdf`), A4 orizzontale come la Certifying Staff List di AVES Tecnici: quadro d'insieme persone x moduli (pieno = tutti i sottomoduli, altrimenti n/N), una matrice per modulo, criteri AMC con intestazioni ruotate. Colonna Titolo solo se compilata. Rimosso l'export Word del personale (`amc_personnel_blank.docx`); i criteri restano in Word.
- QU-01: etichette firme sopra i campi (no `labelText`).
- Test `test/al04_test.dart` (dati inventati); con `CORSI_DATA_DIR` + `AL04_OUT` genera la stampa vera solo in locale.

## STATO SESSIONE — 2026-11-28 (sessione 58)

### Sessione 58 (2026-11-28) — moduli IS come moduli, codici Ed4, niente gradi (commit `32d63e7` + seguente)
- Codici moduli unici con MTOE ed Exam 147: IS-01 affiancamento integrale, IS-02 ad hoc, IS-03 conferimento, IS-04 stato di servizio (ES-01..05 esami).
- Stampe IS in `pdf_export_service.dart` con testata a tabella (stemma `assets/images/caae_stemma.png`), helper `_formPage/_bar/_fields/_formTable`. IS-03 ora PDF (`conferimentoPdf`/`downloadConferimenti`, dati in `lib/services/conferimento.dart`): rimossi export Word, template docx, `tools/build_conferimento_template.py`, `tools/img`.
- Niente `grado`/`forza` nell'app (decisione utente): il grado esiste solo come testo libero nei gruppi firma TM/AM. «Licenza MAML» unica (numero + categorie).
- Facsimili vuoti: `FACSIMILI_DIR=<cartella> flutter test test/facsimili_test.dart`. Analyze pulito, test 44/44, deploy.

## STATO SESSIONE — 2026-11-28 (sessione 57)

### Sessione 57 (2026-11-28) — fascicolo digitale istruttore (commit `140fab6`, `8ab1382`)
- Riga utente (fuori da `toJson`, scritti solo da `UserService`): `ojt_tutor_id`, `ojt_periods` {id, fase, argomento, n, data, by}, `ojt_history` (archiviato da `setOjt(fresh: true)`), `conf_acks` {decorrenza: data}.
- `lib/widgets/ojt_periods_panel.dart`: periodi convalidati (scheda currency admin + card tutor in home istruttore; integrale = solo pratica al tutor). Argomenti scritti a mano da chi convalida, nessun testo fisso.
- `PdfExportService.downloadServiceRecord` / `downloadOjtRecord` / `currentOjt`: stampe compilate dai dati, pulsanti nella scheda currency. Card presa visione conferimento in home.
- Modello `conferimento_blank.docx` senza colonna firme (test aggiornato). Analyze pulito, test 43/43, deploy. Non provato nel browser.

## STATO SESSIONE — 2026-11-28 (sessione 56)

### Sessione 56 (2026-11-28) — presa visione emendamenti MTOE (commit `5aa23d0`), conferimento senza grado (`91b4b9a`)
Richiesta: «gli indottrinamenti sugli emendamenti non possono essere registrati tramite l'app corsi smam? arriva notifica di emendamento e gli istruttori devono prendere visione per ritornare go».
- Admin, stati di servizio: «Emendamento MTOE» → `reference.json` `mtoeAmendments` + notifica `MTOE_AMENDMENT`. Istruttore: card «Prendi visione» in home → `mtoe_acks` sulla riga utente (fuori da `toJson`). `GradeService.isGo` NO GO senza presa visione dell'ultimo; `currency_loss_service` usa `ack: false`.
- Analyze pulito, test 43/43, deploy. Non provato nel browser. Vault: [[AVES Corsi/Corsi presa visione emendamenti MTOE 2026-11-28]].

## STATO SESSIONE — 2026-11-06 (sessione 54)

### Ultime modifiche (2026-11-06) — sessione 54 — archivio corso PDF+JSON, pagina utenti, via legenda AMC (commit `5727a21`)
Richiesta: legenda AMC senza senso; migliorare pagina utenti admin e PDF di archiviazione; file per ricaricare il corso, per poter liberare GitHub (conservazione P-147).
- Archiviazione (`courses_tab.dart`): scarica PDF + `.json` prima del cambio di stato; icona archivio per riscaricarli; "Importa archivio" (`CourseArchiveService`, `lib/services/course_archive_service.dart`).
- PDF rifatto (`pdf_export_service.dart`), test `test/course_report_pdf_test.dart`.
- Utenti (`users_tab.dart`): ricerca, filtri con conteggi, gruppi per ruolo, validazione nel dialog.
- Conservazione 20 anni (147.A.125). Purge non fatto: non riduce il repo e rompe lo storico istruttori.
- Analyze 0 warning, test 37/37. Import non provato nel browser.
- Sessione 55 (`3a1dc97`): pagina istruttori del PDF con currency valutata giorno per giorno su tutto il periodo del corso (`PdfExportService.currencyDuring` → `goOn`), non alla data del documento; stampa i periodi NO GO e le ore insegnate in quei periodi.
- Storico DAAA (`daaa_history`, `daaOn` in `currency_loss_service.dart`): il PDF segnala le lezioni M10 tenute con DAAA scaduto. Vault: [[AVES Corsi/Corsi storico scadenze DAAA 2026-11-06]].
- PROSSIMO PASSO: parere dell'utente, poi provare l'import nel browser. Vault: [[AVES Corsi/Corsi archivio corso PDF JSON e pagina utenti 2026-11-06]].

### Ultime modifiche (2026-11-06) — sessione 53 — grafica AVES Tecnici e audit (commit `e29e999`)
Richiesta: "fatti un giro di tutta corsi smam e vedi cosa non funziona [...] soprattuto di grafica, io la vorrei un po' più bella come aves tecnici".
- `lib/theme.dart`:
  - Palette navy di AVES e forme arrotondate con bordo, impostate a livello di tema senza gradient.
  - La pillola della NavigationRail ora è blu: prima era verde, perché derivava da `secondaryContainer`.
- Frequentatore: un solo banner per 2 o più questionari; la card Presenze ora dice "Avanzamento corso".
- Analyze: 0 warning. Test 36/36.
- Verifica: screenshot dei 4 ruoli presi sulla build demo locale.
- PROSSIMO PASSO: parere dell'utente sulla grafica e decisione sulle proposte aperte (textScaler solo mobile, `_openPlanner` come rotta, `refreshListenable` per il gate password, chiave AES). Vault: [[AVES Corsi/Corsi grafica palette AVES e audit 2026-11-06]].

### Ultime modifiche (2026-11-06) — sessione 52 — editor criteri AMC + export Word formato annesso
Richiesta: "permetti all'admin di modificare i criteri di assegnazione delle materie in base ai titoli e le licenze possedute [...] il 12.2 potevano insegnarlo sia i b2 che i b1.3 ma ora vedo solo i b2 [...] dai la possibilità anche di stamparla nel formato del file".
- Tab AMC, pulsante "Criteri": apre la matrice sottomodulo × qualifica (Teoria/Pratica). Il salvataggio chiama `ReferenceService.saveAmcRules` e poi `AmcService.reapplyAll()`, che ricalcola le griglie degli istruttori con `qualifications != null` in una sola scrittura di amc.json.
- Icona Word: `AmcDocxExport.download`, tabelle T3+T4 nel formato dell'annesso con i codici reali (senza font trick). Test in `test/amc_docx_test.dart`.
- 12.2: la T3 dell'annesso marca solo B2, ma l'elenco del personale T1 include anche B1.3, quindi l'annesso è incoerente al suo interno. Dati non toccati: l'aggiunta va fatta dall'editor.
- PROSSIMO PASSO (richiesto dall'utente): grafica della Tabella AMC, icona di stampa invisibile, stampa dell'elenco personale T1/T2. Vedi `C:\Users\Gianmarco\ObsidianVault\AVES Corsi\Corsi AMC grafica e stampa elenco personale - prossimo passo.md`.
- Limiti: colonne delle qualifiche fisse (28 teoria, 23 pratica, come nel template). L'editor copre solo i codici già presenti in `amcRules`. L'export non include gli elenchi del personale T1/T2. Vault: [[AVES Corsi/Corsi editor criteri AMC e export annesso 2026-11-06]].

## STATO SESSIONE — [s51] 2026-10-31

### Ultime modifiche (2026-10-31) — sessione 51 — card nello stile dell'app, indietro, numero dell'ora (commit `230b2db`)
Richiesta: "quel gradient sulle card [...] falle in stile dell'app [...] non funziona il tasto indietro (esce direttamente dall'app). oltre all'orario voglio anche il numero ordinale dell'ora!!! il testo deve essere sempre visibile [...] mostra compatto solo con poche info e al tap si apre e mostra i dettagli".
- `lib/widgets/status_card.dart`: Card kCard, valore e badge GO/NO GO, footer. Niente gradient né anello.
- Indietro: dettagli come rotte go_router annidate in `lib/app.dart`, aperte con `context.go`. Freccia e fine questionario con `webBack` (`lib/utils/web_back.dart`). `QuestionnaireScreen` riceve `onClose`, perché `dart:html` non compila sotto `flutter test`. **Nuovi dettagli mobile: sempre rotta, mai `Navigator.push`.**
- `lib/widgets/lesson_tile.dart` e `attendee_attendance_screen.dart`: righe `ExpansionTile` con `Nª ora`, dettagli al tap. Testi senza `maxLines`/ellipsis.
- Verifica: analyze senza errori, test 33/33, deploy ok. Indietro provato in Edge headless su build di prova, senza login. Schermate vere con dati reali non provate. `_openPlanner` in `lib/screens/master/courses_tab.dart` resta con `Navigator.push`. Vault: [[AVES Corsi/Corsi redesign mobile istruttore frequentatore 2026-10-30]].

### Ultime modifiche (2026-10-31) — sessione 50 — home unica mobile istruttore e frequentatore, modello AVES Tecnici
Richiesta: "in una schermata vedo i due stati di currency, se premo su uno accedo allo storico di tutte le ore svolte (suddivise per corso, collassate, magari raggrupparle anche per modulo) e sull'altro allo storico degli aggiornamenti e per aggiungere nuove registrazioni, poi sotto la registrazione presenze e validazione [...] calendario con le prossime lezioni [...] poi cerca di pulire/riorganizzare anche la visual frequentatore".
- Niente più barra di navigazione nelle due shell: una home sola, a sezioni.
- Istruttore (`lib/screens/instructor/home_screen.dart`, ex `today_screen.dart`): currency, oggi con registra presenze, prossime lezioni. Le card aprono `history_screens.dart` (ex `my_hours_screen.dart`): ore per corso e modulo collassate; aggiornamenti con "Aggiungi".
- Frequentatore (`lib/screens/attendee/attendee_home_screen.dart`, ex `attendee_schedule_screen.dart`): presenze e voti, oggi, prossime lezioni. Le card aprono Presenze e Voti del corso scelto in home.
- Comuni: `lib/widgets/status_card.dart` (card di stato) e `lib/widgets/lesson_tile.dart` (riga lezione): orario in `kText`/`kTextDim`, colore del modulo solo sul pallino.
- Verifica: analyze senza errori/warning nei file toccati, `flutter test` incluso `test/status_card_test.dart` (2 card a 320 px), build ok. Le home complete non sono state provate a 360 px né nel browser. Vault: [[AVES Corsi/Corsi redesign mobile istruttore frequentatore 2026-10-30]].

### Ultime modifiche (2026-10-30) — sessione 49 — vista mobile istruttore/frequentatore riorganizzata (commit `0aeca9f`), struttura superata da s50
Il redesign completo `c65b83f` è stato bocciato dall'utente ("molto meglio prima, ora non si capisce nulla") e revertito (`815de27`). Per questo utente "migliorare la grafica" vuol dire riorganizzare, mantenendo lo stile esistente.
- `lib/widgets/collapsible_day.dart` (`CollapsibleDay`): ogni giorno è una riga con data, ore, moduli e icone note/validate, che si apre al tap.
- Card frequentatore con l'orario dello slot; `moduleLabel` sul "Recuperata (M..)" in Presenze.
- Verifica: analyze senza errori/warning nei file toccati, test 31/31, test di layout a 360 px senza overflow, build ok. Non provato nel browser. Vault: [[AVES Corsi/Corsi redesign mobile istruttore frequentatore 2026-10-30]].

### Ultime modifiche (2026-10-30) — sessione 47 — reset password da admin e richiesta dal login (commit `302a631`)
Richiesta: "dai la possibilità agli admin di resettare la password ad un utente che non la ricoprda più. facciamo che anche il singolo utente può mandare richiesta di reset se non la ricorda più".
- Login, "Password dimenticata?": `UserService.requestPasswordReset` marca la riga con `password_reset_requested_at`; la notifica agli admin parte da `login_screen.dart`, perché `notification_service` in `user_service` porta `dart:html` nei test.
- Admin (`users_tab.dart`): password temporanea generata e mostrata una volta, da comunicare di persona, nessuna email. Cambio obbligatorio al primo accesso (`change_password_dialog.dart`).
- Limite noto: il gate è un dialog al login, si aggira cambiando URL a mano durante il dialog (il router non ha `refreshListenable`).
- Verifica: `flutter test` 31/31, build web e deploy ok. Flusso non provato nel browser: da provare in produzione con un utente di prova. Vault: [[AVES Corsi/Reset password admin e richiesta utente 2026-10-30]].
- `2c65d48`: "Password dimenticata?" anche nel dialog Cambia password a login effettuato (e nella versione forzata), stessa richiesta + notifica admin del login, conferma inline. Non provato nel browser.

### Ultime modifiche (2026-10-30) — sessione 46
- `e69314b` + corsi-data: promemoria inizio lezione affidabili. Il cron di GitHub saltava o ritardava, ora c'è una sveglia nel repo pubblico (`.github/workflows/promemoria.yml` + `push/clock.mjs`) che dorme fino all'orario e lancia `reminders.yml` su corsi-data via `repository_dispatch`. **Notifiche solo con GitHub, mai Cloudflare** (decisione utente). Vault: [[AVES Corsi/Corsi sveglia promemoria GitHub 2026-10-30]].
- `308bb6b`: calendario istruttore `T n/tot h` progressivo su tutto il corso (tipo effettivo con estensione), orario dello slot, ordinamento. Vault: [[AVES Corsi/Corsi calendario istruttore ore progressive 2026-10-30]].
- `3109d4c`: bordi Excel PS sulle righe pranzo, con `LUNCH_FULL_BORDER` in `tools/rederive_ps_blank.py`, template rigenerato e test in `excel_ps_template_test.dart`.
- `d7826c1`: questionario qualità percepita MTOE-F-2-7 + KPI MTOE-A-2-1(b). File dati `db/questionnaires.json` con scrittura merge (`GhDbService.editQuestionnaires`). Il frequentatore ha banner + form anonimo/nominativo. Direttore/admin hanno la card nel tab KPI (`questionnaire_kpi_card.dart`): apri/chiudi per modulo, IQ, analisi per voce, servizi, suggerimenti. Vault: [[AVES Corsi/Corsi questionario qualità percepita e KPI 2026-10-30]].
- `18894f2`: le modifiche sono queste.
  - Deploy: la CI è passata a Flutter 3.38.5 come il locale (con 3.32 il deploy di `d7826c1` era fallito).
  - Calendario istruttore: ora mostra `Nª ora` insieme all'orario.
  - Promemoria: arrivano a -30 e -10 min, uno solo per ogni blocco di ore consecutive.
  - KPI: il periodo filtra per data di compilazione.
  - Vault: [[AVES Corsi/Corsi sveglia promemoria GitHub 2026-10-30]].
- `b74c6ce`: verifica del 30/10 fallita (cron con ~6 h di ritardo, nessun push), quindi la sveglia ora è una catena di run che si rilancia da sola; il cron serve solo a riavviarla. Vault: [[AVES Corsi/Corsi sveglia promemoria GitHub 2026-10-30]].
- PROSSIMO PASSO: verificare la catena dopo le 18:00 di domenica 1/11 e lunedì 2/11 dopo le 09:00 (comandi e atteso nella stessa nota, sezione "PROSSIMO PASSO"). Poi ci sono i seguiti facoltativi del KPI (campi testuali MTOE-A-2-1, export).

## STATO SESSIONE — [COMPRESSO s46] 2026-10-28 (sessione 45)

### Ultime modifiche (2026-10-28) — sessione 45 — promemoria lezioni ad app chiusa (commit `b0f7151`, corsi-data `061b46eb`)
Richiesta: i reminder delle lezioni di domani arrivavano solo aprendo l'app; servono il giorno prima e all'inizio della lezione, ad app chiusa.
- Causa: il promemoria lo creava solo `today_screen.dart` all'apertura.
- Fix: `push/reminders.mjs` lanciato dal cron `corsi-data/.github/workflows/reminders.yml` (ora di Roma). Alle 17:55 dom-gio manda a ogni istruttore le lezioni di domani; circa 10 min prima di ogni slot, a chi inizia una lezione. `notify.mjs` non manda più push per `LESSON_REMINDER`.
- I cron ricalcano gli orari slot di `reference.json`. Test: `node push/reminders.test.mjs`.
- Vault: [[AVES Corsi/Corsi promemoria lezioni ad app chiusa 2026-10-28]].

### Ultime modifiche (2026-10-24) — sessione 44 — banner notifiche senza lampeggio, indietro solo sulla shell del proprio ruolo (commit `d0529a2`)
Richiesta: "in corsi smam vedo una schermata dove mi dice di attivare le notifiche poi cambia subito e ho anche notato che a volte quando vado indietro mi da delle schermate sctrane, come se fossero di altri profili".
- **Banner**: `WebNotificationService.pushActive` è `bool?` (null = controllo in corso). Lo imposta solo `registerPushSubscription` a fine tentativo; `PushBanner` si mostra solo con `false`.
- **Indietro**: `redirect` in `lib/app.dart` per ruolo (`UserRole.home` in `user_models.dart`). Con utente in memoria si accede solo alla sua shell, `/login` compreso redirige. Prima la cronologia del browser riapriva `/master` o `/director` di profili usati in precedenza.
- Vault: [[AVES Corsi/Corsi banner notifiche e indietro per ruolo 2026-10-24]].


### [COMPRESSO s45] sessione 43 (2026-10-24) — notifiche ad app chiusa funzionanti: chiave VAPID come stringa base64url (non `Uint8List`), `PushBanner` nelle shell finché il browser non è sottoscritto. Vault: [[AVES Corsi/Corsi push app chiusa attivato 2026-10-24]].

### [COMPRESSO s44] sessione 42 (2026-10-16) — bordi celle lezione Excel PS = bordi colonna ORARIO (`PsOoxmlFiller.matchBordersToColumn`). Vault: [[AVES Corsi/Excel programma settimanale bordi lezioni 2026-10-16]]. Build web da Git Bash: `MSYS_NO_PATHCONV=1` o PowerShell; `git add -u build/web`.

### [COMPRESSO s43] sessione 41 (2026-10-16, commit `6bd4366`) — admin apre il planner direttore (`DirectorScheduleTab` con `course:`, `IconButton` calendar_month in `courses_tab.dart`). Vault: [[AVES Corsi/Admin accede al planner direttore 2026-10-16]].

### [COMPRESSO s42] sessione 40 (2026-10-16, commit `e446b85`) — latenze rimosse: `GhDbService.refresh()` incrementale (listing + solo file cambiati), `saveUsers`/`saveCourses` in coda ottimistica, anti-doppio-tap su Valida (`currency_tab.dart`). Vault: [[AVES Corsi/Latenze rimosse reload incrementale 2026-10-16]].

### [COMPRESSO s41] sessione 39 (2026-10-15, commit `86087f8`) — perdita currency auto-registrata e validata dall'admin (`currency_loss_service.dart`, test `test/currency_loss_test.dart`), stati di servizio a quadrati di default con toggle elenco, elimina voce, finestra aggiornamenti = 2 anni confermata. Vault: [[AVES Corsi/Perdita currency validata e vista a quadrati 2026-10-15]].

## STATO SESSIONE — sessione 37 (2026-10-13)

### Ultime modifiche (2026-10-13) — sessione 37 — admin modifica data aggiornamenti professionali (commit `5992047`)
Richiesta: "dai la possibilità all'admin di modificare le date degli aggiornamenti professionali degli istruttori (quelli delle 35 ore in 3 ANNI)".
- Prima versione `5992047` (solo data), poi generalizzata in `721f042` su richiesta "modifica generale ... correggere tutti i dati, ore, aggiornamento, riferimento": `GradeService.editUpdate(id, type, hours, description, date)` (`course_id`/`status` invariati; sostituisce `updateUpdateDate`); in `currency_tab.dart` ogni voce di "Aggiornamenti professionali svolti" ha il pulsante `Icons.edit` → `_editUpdate` (dialog con Tipo/Ore/Descrizione-riferimento/Data, label `Text` sopra i campi, salva, ricarica, riapre il dettaglio). La lista mostra TUTTE le voci professionali con data `dd/MM/yyyy`, quelle fuori finestra sbiadite (altrimenti una voce vecchia non sarebbe correggibile). Le voci `teaching` non sono elencate nel dettaglio (solo totali per anno), quindi non hanno il pulsante.
- Data "a capo" nel dettaglio: dialog desktop `maxWidth` 1240 → 1480, colonne data 76/72/78 → 92 px con `softWrap: false` (`sProf`, `sHist` in `currency_tab.dart`, `lib\widgets\instructor_lessons_by_course.dart`).
- Finestra a **2 anni** (730 gg, regola 35 h/2 anni ovunque nel codice, nel foglio `currency 2 anni` e nelle deroghe OJT): "3 anni" era un errore di formulazione, confermato 2 dall'utente il 2026-10-15.
- Stesse giornate: planner con settimane sempre da lunedì (`c7acfb0`), drag & drop lezioni con anteprima animata e griglia centrata (`6bc358e`, `aae1999`, `3f0de8e`, rifinito `73089c0`): [[AVES Corsi/Planner drag and drop lezioni]]. Vault: [[AVES Corsi/Modifica date aggiornamenti professionali 2026-10-13]].

### Ultime modifiche (2026-10-09) — sessione 36 — recuperi nel planner, svalida, OJT con deroga, bordi Excel PS (commit `a3a3d62`)
Richiesta utente (verbatim, troncata): "il simbolino note a cella vuota fallo più grande [...] aggiusta i bordi della tabella degli studenti nell'excel alcune celle non hanno il bordo destro [...] permetti ai dir di svalidare una lezione validata e anche tutta la giornata [...] se di un modulo c'è da recuperare sia teoria che pratica il dir possa scegliere quale [...] i recuperi vengono registrati ma non vengono visualizzati nel planner [...] prevedi validazione e svalidazione anche per i recuperi [...] quando un istruttore fa un ojt iniziale o di ripristino è go anche dal punto di vista delle 35 h, se dopo i 2 anni non le ha fatte diventa no go, allo stesso modo è go per il primo anno anche se non ha fatto le 6 ore [...] togli la scritta impostazioni, lascia solo il simbolo e tira fuori da li l'invio delle notifiche".
1. **Planner** (`schedule_tab.dart`): icona nota vuota size 22; menu `Icons.settings` senza testo, notifiche in `IconButton` separato; "Svalida" in `_editLessonInstructor` e "Svalida N" in `_dayHeaderCell` (`ScheduleService.unconfirmLessons`, `confirmed:false`, appelli conservati).
2. **Recuperi**: riga "Rec." con tag `M{code}{T|P}·{n}`, `_showDayRecoveries`, `_unvalidateDay`; `_addRecovery` con scelta Teoria/Pratica. `AttendanceRecord.validated` (scritto solo se `false`, assente = validato: i recuperi già registrati restano validi); `getAllRecords` esclude i non validati; i recuperi futuri nascono "da validare".
3. **OJT** (`GradeService.ojtGraceFor`, statico, testato): deroga ancorata a `ojtAt`, 6 h entro 1 anno, 35 h entro 2 anni, poi NO GO. Chiusura automatica a 6 h mantiene la deroga 35 h; chiusura manuale prima delle 6 h la annulla; senza `ojtAt` comportamento legacy. Usata in `isGo`, `currency_tab`, `my_hours_screen`. Test `test/ojt_grace_test.dart`.
4. **Excel PS**: colonna O con `R=medium` su tutte le righe 49-58 (mappa `O_RIGHT_EDGE` in `tools/rederive_ps_blank.py`, template rigenerato). Verifica solo strutturale: render Excel COM fallito ("Chiamata respinta dal chiamato").
5. Verifica: `flutter analyze` 0 errori nuovi, `flutter test` 18/18, build web ok. Hard refresh (Ctrl+Shift+R). Vault: [[AVES Corsi/Planner recuperi svalida OJT deroga 2026-10-09]].
6. **Seguito (commit `bbbee3d`)**, richiesta: "le 3 azioni affiancale e se i testi non entrano non mostrarli. e guarda che zampino e signore hanno fatto ojt da poco! sana anche le situazioni loro [...] nell'excel non fare distinsione esercito e carabinieri, metti i frequentatori tutti in lista (togli il grado a laraspata rendiamo il modello excel generale e applicabile a tutti i corsi)":
   - **Header giornata** (`_dayHeaderCell`): Assenti / Valida N / Svalida N affiancati; testo solo se `maxWidth >= 3*60`, altrimenti icone con tooltip.
   - **OJT chiusi**: la deroga (6 h/1 anno, 35 h/2 anni dall'inizio OJT) vale anche a OJT chiuso (punto 3 superato: la chiusura, anche manuale, non la annulla più). `GradeService.ojtGraceFor(u, n, {lastOjt})`: senza `ojtAt` e con `goOverride` falso l'ancora è l'ultimo update `ojt` (`lastOjtDate`). Zampino/Signore: deroga 35 h fino a luglio/giugno 2028; nessuna scrittura sui dati, correggibile da "Modifica OJT" (visibile anche col solo update storico).
   - **Excel PS** (`excel_export_service.dart`): niente `isCarabinieriAttendee`; lista unica per cognome, 9 righe a sinistra (B/C) poi 9 a destra (I/J), numerazione continua, max 18 (`attendeeMaxTotal`), etichetta `NOME COGNOME` senza grado. Intestazioni template neutre "NOME e COGNOME" (`neutral_attendee_headers()` in `tools/rederive_ps_blank.py`, template rigenerato). `titolo`/`forza` di Laraspata su `corsi-data` NON toccati (non più stampati). Verifica Excel solo strutturale.
   - `flutter test` 19/19. Vault: stessa nota atomica, sezione "Seguito".


### Ultime modifiche (2026-10-08) — sessione 35 — planner altezza, dialog desktop 16:9, notifiche push reali (commit `b14cb39`)
Richiesta utente (verbatim, troncata): "l'altezza non è adattata [...] non si vede l'icona impostazioni planner, il tasto per excel tienilo fuori e centra la parte per la navigazione tra le settimane [...] queste finestre non sono adatte alla vista da pc 16:9 [...] le notifiche per gli istruttori funzionano un po' a cazzo [...] il dir quando vuole premendo un tasto fa arrivare la notifica a tutti gli istruttori interessati per le lezioni ancora non svolte (ma devo avere la vera notifica sul cellulare anche senza app aperta), quando viene validata una lezione al dir arrivi la notifica sul pc windows e i ragazzi devono ricevere la stessa notifica".
1. **Planner** (`schedule_tab.dart`): altezza adattiva, "Impostazioni planner" visibile, Excel fuori dal menu, settimane centrate; conferma anche per eliminare con la X un'ora validata.
2. **Dialog desktop**: voti (`course_detail_screen.dart`), tabella voti direttore con scrollbar (`grades_tab.dart`), "Modifica utente" a due colonne da 820 px (`users_tab.dart`), "Anagrafica / stato di servizio" a due colonne da 1000 px (`currency_tab.dart`). Mobile invariato.
3. **Notifiche**: causa dello spam = un record per ogni lezione (`notifyLessonScheduled`/`notifyLessonChanged`, 5774 record). Ora: tasto direttore "Invia notifica programma" (`PLANNER_PUBLISHED`, `ScheduleService.plannerRecipients`: istruttori di lezioni non svolte + frequentatori), push ai direttori alla validazione, `pruneLegacy()` al login, pulsante "Attiva le notifiche di sistema" nel pannello (il permesso vuole un gesto utente).
4. **Push reale ad app chiusa**: Web Push/VAPID. Worker `proxy/worker.js` rotta `POST /push/send` (`@block65/webcrypto-web-push`, `X-App-Key`), service worker `web/push/sw.js` (scope `push/`), sottoscrizioni in `corsi-data/push_subscriptions.json`, dart-define `PUSH_URL`/`APP_KEY`/`VAPID_PUBLIC_KEY` (separati da `PROXY_URL`) passati da `deploy.yml`. **TODO utente** (non verificato end-to-end, nessun login Cloudflare qui): `wrangler login`, `cd proxy && npm install`, `npx web-push generate-vapid-keys`, `wrangler secret put VAPID_PUBLIC_KEY/VAPID_PRIVATE_KEY/VAPID_SUBJECT/APP_KEY`, `wrangler deploy`, secret GitHub Actions `PUSH_URL`/`APP_KEY`/`VAPID_PUBLIC_KEY`, PWA installata (iOS 16.4+); su PC Chrome/Edge attivo in background.
5. Verifica: `flutter analyze` 0 errori, `flutter test` 14/14 (`test/planner_recipients_test.dart`), test del Worker con crittografia reale, build web ok. Hard refresh (Ctrl+Shift+R). Vault: [[AVES Corsi/Planner altezza dialog desktop notifiche 2026-10-08]].

### [SUPERATO s35] sessione 34 (2026-10-07, commit `81b4db2`) — planner adattivo alla larghezza, menu Impostazioni, note per ora, istruttori in tutti i corsi (`UserService.getInstructors()`), OJT (`AppUser.ojtKind/ojtAt/ojtEndAt/ojtNote`, `_autoDecayOjt`). Vault: [[AVES Corsi/Planner adattivo note OJT istruttori 2026-10-07]].

### Ultime modifiche (2026-10-07) — sessione 33 — dettaglio lezioni espandibile per corso (commit `d52224a`)
Widget `lib/widgets/instructor_lessons_by_course.dart` in Le mie ore e Stato di servizio (già descritto al punto 5 della sessione 32).

## STATO SESSIONE — sessione 32 (2026-10-06)

### Ultime modifiche (2026-10-06) — sessione 32 — planner: recuperi per bisogno reale + teoria/pratica, calendario settimane, indicatore assenti (commit `7d3811c`; più `644a3e6` ore senza etichette)
Richiesta utente (verbatim, troncata): "nel planner Per i recuperi fai uscire direttamente chi deve recuperare e le materie che devono recuperare [...] muoversi nel plannere settimana per settimana diventa difficoltoso [...] implementa qualcosa tipo un calendario [...] Quando c'è qualcuno assente nel programma fai uscire a di fianco alla validazione [...] quando inserisco il recupero devo capire se c'è da recuperato teoria o pratica e devo poterla segliere se ci sono entrambe." Precedente (`644a3e6`): tolte le scritte "lezioni confermate"/"registrazioni manuali" da Le mie ore e Stati di servizio, resta solo il numero di ore.
1. **Dialog recupero** (`schedule_tab.dart` `_addRecovery`): bisogno da `computePerModuleStats` (`toRecoverT`/`toRecoverP`, NON più `attendeesOverRecoveryLimit`). Stato `module`/`type`/`sel` + `normalize()`: scope = selezionati (o tutti i "needy"), moduli limitati all'unione dei bisogni, modulo/tipo auto-scelti se unici, `ChoiceChip` Teoria/Pratica quando servono entrambe (default pratica), chip frequentatori solo con bisogno per (modulo, tipo). Salva con `recoveredType`.
2. **Calendario**: la data settimana nell'header è un `InkWell` → `showDatePicker` → `_weekStart = _mondayOf(d)`; pulsante "settimana corrente".
3. **Assenti**: `_weekAbsent` (id lezione → cognomi) calcolato in `_refreshWeek` da `getAllRecords()` (present=false); badge `person_off` + conteggio accanto al check di validazione in `_lessonCell`, cognomi nel tooltip.
5. **Ore per corso espandibili** (richiesta successiva): widget condiviso `lib/widgets/instructor_lessons_by_course.dart` (un `ExpansionTile` per corso, lezioni con data/tipo/sottomodulo, quelle oltre 365 gg attenuate e separate) usato in "Le mie ore" (istruttore) e nel dialog "Anagrafica / stato di servizio" di `currency_tab.dart` (admin). Dati da `GradeService.getConfirmedLessonsByCourse` (nessun limite temporale; `getConfirmedLessonHoursByCourse` ora lo riusa → stessi criteri: confirmed, time_slot>0, istruttore). Verifica dati reali Ardia: 2 BTC 69h e 3 BTC 20h sono CORRETTI — le lezioni di matematica/fisica del 3 BTC sono di marzo-aprile 2025, oltre la finestra di 365 gg (taglio 2025-10-06); restano 18h modulo 6 (nov-dic 2025) + 2h di ottobre 2026.
4. **Nota**: il commit `7d3811c` ha incluso per errore i file tracciati `build/web/*` (gli altri commit no — le build le fa Actions). Vault: [[AVES Corsi/Planner recuperi calendario assenti 2026-10-06]].

### [Sessione 31] Ultime modifiche (2026-10-05) — sessione 31 — planner drag più lento + lezioni validate/passate bloccate + Excel PS pastello (commit `73089c0`)
Richiesta utente (verbatim): "in gestione corsi smam abbiamo implementato la modifica del planner tramite trascinamento. funziona tutto ma troppo veloce, facciamo che bisogna aspettare leggermente di più per far iniziare a muovere tutto il resto delle materie [...] il problema grosso [...] è quando si scorre a sinistra che va dientro di tante settimane velocemente e sposta lezioni già validate! io bloccherei le lezioni validate, quelle devono essere cancellate dal dir per ritornare nel bacino di quelle che possono essere trascinate. lo sfondo dei sottomoduli nell'excel che si genera è di colori troppo accesi [...] usa una palette di colori molto più tenui e chiari".
1. **Drag** (`lib/screens/director/schedule_tab.dart`): dwell `_previewTimer` 500 ms prima dello scalamento; cambio settimana dai bordi `_weekEdge` 1400 ms (era 700) e all'indietro non supera la settimana corrente.
2. **Lezioni bloccate** (`lib/services/schedule_service.dart`): `isFrozen(l,[today])` = `confirmed || date < oggi`; esclusa da drag, da `planDrop(... today:)` e dai drop target. Si libera solo cancellandola dal direttore. Test `test/plan_drop_test.dart` 5/5.
3. **Excel PS**: fill sottomoduli pastello (`TINT = 0.82`) in `tools/rederive_ps_blank.py`, template `assets/templates/ps_weekly_blank.xlsx` rigenerato (indici 82..101 invariati, `ps_module_style_map.dart` non toccato, colori UI `moduleColor` non toccati). Rigenerare: `python tools/rederive_ps_blank.py`.
4. Build web con `MSYS_NO_PATHCONV=1` (Git Bash converte `/corsi/`). Vault: [[AVES Corsi/Planner drag and drop lezioni]], [[AVES Corsi/Excel PS colori pastello 2026-10-05]].

### [SUPERATO s32] Ultime modifiche (2026-07-27) — sessione 30 — allineamento assenze/recuperi BTC3 a `lezioni3btc.xlsx` (corsi-data `122c632`)
Richiesta utente (verbatim): "allora perchè greco con 40 ore di assenze al modulo 12 non deve recuperare nulla?? le ore di teoria del m12 sono meno di 400. allinea le assenze dell'app con quelle dell'excel, l'excel è giusto".
1. **Prima parte (Greco/M12 "0 da recuperare") — falso allarme, cache stale**: il fix di sessione 29 (`a1f5ac2`) era già corretto e deployato; verifica manuale con l'algoritmo reale di `computePerModuleStats` dà `toRecoverT=14` (44 assenze teoria M12, soglia 10%=29, 1 recupero). L'utente vedeva "0" per cache browser non aggiornata (hard refresh Ctrl+Shift+R).
2. **Seconda parte — allineamento dati richiesto esplicitamente**: script `align_btc3_v2.py` (scratchpad, non committato — contiene path locali) riscrive `records.json` di BTC3 per far combaciare assenze/recuperi con `lezioni3btc.xlsx` a livello aggregato (attendee, modulo, tipo), con `CUTOFF='2026-07-08'` (ultima data coperta dall'Excel) — record oltre il cutoff mai toccati. Sceglie quali schedule specifici marcare assente usando le date Excel come preferenza, non vincolo rigido. Recuperi ricostruiti 1:1 per riga Excel con `schedule_id` sintetico.
3. **Formattazione**: lo script scrive con `indent=1` (12197 righe di diff spurio, `records.json` in corsi-data è convenzionalmente JSON compatto a riga singola). Corretto con un reformat inline (`separators=(',',':')`, no indent) prima del commit → diff ridotto a 1 riga.
4. **Autorizzazione esplicita richiesta e ottenuta**: la scrittura su `corsi-data` (dato di produzione, presenze reali di militari) è stata bloccata dal classifier auto-mode di Claude Code finché non è stata chiesta conferma esplicita via `AskUserQuestion` ("Sì, applica e pusha") — poi lo stesso comando è passato. Vedi [[feedback_release_workflow]] per la policy generale, questo è un caso di rischio più alto (riscrittura bulk di dati storici reali) trattato con cautela aggiuntiva.
5. **Verifica post-fix** (`reconcile_btc3.py`, scratchpad): recuperi perfettamente allineati (0 discrepanze). Assenze allineate salvo 6 chiavi residue (Laraspata/Greco, M11/M12/M15 teoria, +2h ciascuna) — **non un bug**: sono assenze del 9 luglio, un giorno dopo il cutoff Excel, correttamente preservate; lo script di reconcile non ha awareness del cutoff e le segnala come diff pur essendo dati legittimi post-Excel.
6. **Aperto, non deciso**: SIMONE MORELLI compare nell'Excel (6 assenze, 0 recuperi) ma non è tra gli `attendee_ids` di BTC3 nell'app — nessuna azione presa, serve una decisione dell'utente su ruolo/roster.
7. Solo `corsi-data/db/records.json` toccato (1162 record totali), nessun file `lib/` — nessun build/deploy `corsi` necessario.

### [SUPERATO s30] Ultime modifiche (2026-07-22) — sessione 29 — discrepanza admin/direttore su ore da recuperare (commit `a1f5ac2`)
Richiesta utente (verbatim, troncata): "in corsi smam ho trovato una discrepanza tra le assenze viste dall'admin e dal dir 3 in particolare di greco, admin vede che deve recuperare" (il messaggio non specifica cosa mostra invece il direttore).
1. **Root cause**: `course_detail_screen.dart` (vista admin) calcolava warning e "da recuperare" con una formula hand-rolled indipendente, **solo teoria** (`unrecoveredT / mod.theoryHours > 0.10`), invece di leggere i campi canonici `toRecoverT`/`toRecoverP`/`toRecover` già calcolati da `AttendanceService.computePerModuleStats` (sessione 11) — gli stessi che `attendance_tab.dart` (vista direttore) legge correttamente (`warn = toRecover > 0`). Stessa classe di bug della deduplicazione GO/NOGO di sessione 27: formula duplicata che diverge silenziosamente dalla fonte canonica condivisa.
2. **Fix**: rimossa la mappa `modPlanT`+`anyWarn` hand-rolled (aggregato per attendee) e le variabili `unrecoveredT`/`unrecoveredP`/`pct` (per modulo) in `course_detail_screen.dart`; sostituite con letture dirette di `toRecoverT`/`toRecoverP`/`toRecover` dalla stessa mappa `modStats` già in scope. Testo del subtitle allineato alla wording del direttore (`'P: ${toRecoverP}h (100%)'`, `'T: ${toRecoverT}h (oltre 10%)'`).
3. Build+push: solo `lib/screens/master/course_detail_screen.dart`. `flutter analyze` sul file: 0 errori (i 3 warning `unused_local_variable` su `total`/`recovered`/`confirmedT` e gli info `withOpacity` deprecated sono pre-esistenti, non introdotti da questa modifica — verificato via `git diff`). `flutter build web --release --base-href "/corsi/"` ok, push `a1f5ac2`.

### Ultime modifiche (2026-07-13) — sessione 28 — filtro assenze da recuperare, evidenza corsi multipli, vincolo doppia prenotazione, id task pratico, fix currency gonfiata (commit `ac4210b` + `4fad288`)
Richiesta utente (verbatim): "per i frequentatori il filtro da recuperare nelle assenze deve mostrare solo quelle da recuperare ora invece le mostra tutte. gli istruttori se ci sono pianificate lezioni per più corsi non riescono a distinguere i corsi, evidenziali. se un istruttore è stato selezionato dal dir per una lezione in quella ora non puo essere scelto per un altra lezione in un altro corso a meno che la somma dei frequentatori non sia minore uguale a 28 per la teoria e 15 per la pratica e sia la stessa lezione o lo stesso task pratico. nelle assenze dei frequentatori (sia per i frequentatori che per i dir) mostra id task quando è pratica." + audit ore currency ("6 ore anno mi sembrano troppe, forse registrate 2 volte") + xlsx `F-2-4 Programma settimanale Cat C.xlsx` (M9/M10 Niespolo/Signore).
1-4. **Filtro/evidenza/vincolo/id task — RISOLTI**, commit `ac4210b` (dettagli nei task #76-79, chiusi in sessione).
5. **Currency gonfiata — ROOT CAUSE TROVATA E RISOLTA** (commit `4fad288`). In `updates.json` esistono 79 voci `type:"teaching"` con descrizione "Ore insegnamento 1/2/3BTC", tutte da un bulk import unico del 2026-06-06 — duplicano le ore già contate da `getConfirmedLessonHoursByCourse` (1h per lezione confermata a calendario), gonfiando il totale annuo di currency e inquinando lo storico registrazioni istruttore. Fix a 2 punti: `GradeService.getUpdatesForInstructor` (root, nuovo `isBulkImportArtifact()` — beneficiano automaticamente `getManualTeachingHoursRollingYear` e lo storico in `my_hours_screen`) + `currency_tab._teachingByYear` (bypassa `GradeService`, filtro separato necessario). Nessuna voce M9/M10/professional toccata (verificato via grep: zero collisioni, batch bulk import isolato per tipo+descrizione esatta).
6. **M9/M10 da xlsx Cat.C — dati estratti, crediting NON eseguito**. `F-2-4 Programma settimanale Cat C.xlsx`: corso Cat.C MTOE-F-2-4, 12/01–13/02/2026, direttore Ten. Biagio Palmieri, 6 frequentatori (Bruccola/Castellese/Ravaioli/Padula/Vittori/Accennato). Ore insegnamento: **Niespolo 28h M10, Signore 22h M9**. Nessun nuovo Course da creare (stesso pattern sessione 26: corso Cat.C non tracciato come corso app). Crediting bloccato dal vincolo di sicurezza PII: serve l'`instructorId` di Niespolo/Signore da `users.json` (nomi cifrati AES) — nessuna decifratura offline, va fatto dall'utente via admin → tab Currency → cerca istruttore → "Aggiorna ore" (unico punto che decifra legittimamente, stesso meccanismo di `addUpdate` già usato per M9/M10 Minissi/Mirto in sessione 26, anch'esso ancora da eseguire).
7. Build+push: `lib/services/grade_service.dart`, `lib/screens/master/currency_tab.dart` (+ i 5 file di ac4210b per i punti 1-4). `flutter analyze` clean, `flutter build web --release --base-href "/corsi/"` ok.

### Ultime modifiche (2026-07-10) — sessione 27 — NOGO DAA solo su modulo 10 + overflow dashboard mobile (commit `bc0536b`) — Bug slot residuo ancora aperto
Richiesta utente (verbatim): "ho notato che quando salvo una lezione e poi la cancello, poi se voglio rimettere nello stesso slot un'altra lezione mi fa scegliere solo il modulo che c'era prima, quando cancello una lezione, quello slot deve essere uguale ad uno slot vergine. se l'istruttore nam scade per aggiornamento istr nam è NOGO solo per il modulo 10. i frequentatori da mobile lamentano che la dashboard iniziale con i riepiloghi di assenze e ore del corso non sci vede bene, esce dai box, risolvi" — tre bug distinti.
1. **NOGO da DAA scoping solo modulo 10 — RISOLTO**. Root cause: 3 implementazioni indipendenti e duplicate della formula GO/NOGO (`schedule_tab._computeGoMap`, `amc_tab._isGo`, `currency_tab` inline) applicavano SEMPRE `daaOk` (scadenza NAM) a tutti i moduli, invece di limitarlo al modulo 10 (Aviation Legislation) come da regolamento. Fix: nuovo `GradeService.isGo(AppUser, {DateTime? now, int? moduleNumber})` — unica sorgente di verità, `daaOk` valutato SOLO se `moduleNumber == 10`. Rimossi i 3 duplicati; propagato come nuovo parametro `moduleNumber` (al posto di una `Map` goMap precalcolata) a `_instructorItems` in `schedule_tab.dart` (usato sia da `_addLesson` che da `_editLessonInstructor`), a `amc_tab.dart` (nuovo `goUidsM10` separato da `goUids`, righe tabella AMC che iniziano per "10." usano `goUidsM10`), a `currency_tab.dart` (2 call site).
2. **Overflow dashboard mobile frequentatore — RISOLTO**. Root cause: `attendee_attendance_screen.dart`, riepilogo in `Row(mainAxisAlignment: spaceAround)` con 4 `_stat()` a larghezza intrinseca — su schermi stretti (mobile) il testo usciva dal box. Fix: ogni `_stat()` avvolto in `Expanded`; dentro `_stat()` aggiunto `mainAxisSize: MainAxisSize.min` + `textAlign: center` + `maxLines: 1` + `overflow: ellipsis` su entrambi i Text (valore ed etichetta).
3. **Slot calendario residuo dopo cancellazione — INVESTIGATO, NESSUN DIFETTO DI CODICE TROVATO**. Repro utente: salva lezione in uno slot → cancella → riapri lo stesso slot → dropdown "Modulo" mostra solo il modulo precedente invece della lista intera (uno slot vergine mostra tutti i moduli). Analisi esaustiva di `schedule_tab.dart`: `availableModules` (lista del dropdown "Modulo" in `_addLesson`) è calcolata SOLO da `doneT`/`doneP`/`doneTotalByModule` su TUTTE le lezioni del corso (`_allCourseLessons`) — non dipende in alcun modo da data/slot, quindi ogni slot vuoto dovrebbe vedere la stessa lista. L'unico punto che passa preset (modulo/sottomodulo/tipo/istruttore) a `_addLesson` è "Salva e continua" (righe 477-481), che punta allo slot LIBERO SUCCESSIVO (`_nextFreeSlot`), non allo stesso slot appena cancellato, e ha comunque un guard di validità (righe 235-242) che scarta il preset se il modulo non è più disponibile. Il tap su uno slot vuoto normale (riga 1534) non passa nessun preset. `_editLessonInstructor` (dialog su lezione esistente, riga 972) non richiama `_addLesson` né ha una logica di cancellazione propria (solo Annulla/Valida ora/Salva). `ScheduleService.deleteLesson` è cancellazione reale (filtra by id, poi salva), nessun soft-delete/flag residuo. Conclusione: nessun meccanismo nel codice riesce a spiegare il comportamento riportato — lo slot riaperto dovrebbe essere indistinguibile da uno vergine. **Ipotesi principale rimasta: cache stale del browser/build Flutter web lato utente** (stesso pattern già visto per altre cache, vedi "Note importanti" sotto). Prossimo passo: chiedere hard-refresh (Ctrl+Shift+R o richiudi/riapri il tab) sull'app deployata e ripetere lo stesso identico test (salva→cancella→riapri stesso slot) su BTC3; se persiste dopo il refresh, servono dettagli precisi di riproduzione (data/slot esatti, sequenza click, idealmente screenshot).
4. Build+push: `lib/screens/attendee/attendee_attendance_screen.dart`, `lib/screens/director/schedule_tab.dart`, `lib/screens/master/amc_tab.dart`, `lib/screens/master/currency_tab.dart`, `lib/services/grade_service.dart`. `flutter build web --release --base-href "/corsi/"` + push, commit `bc0536b`.

### [SUPERATO/COMPRESSO s28] sessione 26 (2026-07-06) — OJT decade automaticamente (commit `08d9629`): `_autoDecayOjt()` in `currency_tab.dart` rimuove `goOverride` quando l'istruttore matura entrambi i requisiti orari naturalmente. M9/M10 staccati (Minissi 14h/Mirto 12h, corso 11-22/11/2024): decisione presa, crediting via `addUpdate` ancora da eseguire manualmente dall'utente (admin→Currency→Aggiorna ore) — vedi TODO pendenti.

### Ultime modifiche (2026-07-04) — sessione 25 — `programTaskId` per-tipo-corso (commit `457ba15` + corsi-data `0c22ef0`)
Richiesta utente (verbatim): "ho notato che l'id dei task è giusto solo per il tb1, poi hai usato numeri progressivi, se leggi i programmi i task id iniziano sempre da 1 perchè i programmi addestrativi sono diversi".
1. **Root cause**: `PracticalTask.id` in `reference.json` è UNA sequenza globale progressiva su tutti i 6 tipi corso (b1: 1-112, b2_da_b1_3: 113-153, b1mil: 154-178, b2mil: 179-206, b2: 207-290, maml: 291-323) invece di ripartire da 1 per ciascun tipo come nei programmi addestrativi ufficiali (PDF). Solo b1 risultava "giusto" perché è il primo tipo della sequenza (min id = 1).
2. **Approccio scartato**: rinumerare `id` per farlo ripartire da 1 per tipo → troppo invasivo, richiede refactor di `taskName()`/`taskPlanMap` (lookup flat-id) e migrazione dati produzione (`b1mil`/`maml` hanno lezioni pianificate/storiche con `task_id` reali — verificato via `schedules.json`: id usati 1-112, 154-178, 291-318).
3. **Fix scelto (additivo, zero rischio)**: nuovo campo `PracticalTask.programTaskId` = numero task come da programma ufficiale (riparte da 1 per tipo), calcolato come `id - min(id del tipo) + 1` (verificato: ogni tipo ha id contigui, senza buchi né duplicati, quindi la formula è esatta). `id` resta invariato e univoco su tutto il file, usato SOLO internamente (schedule, `taskPlanMap`, `nextTaskId()`).
4. **Codice**: `reference_models.dart` (nuovo campo, default a `id` se assente), `reference_service.dart` (`taskName()` refactored su nuovo `findTask()` che ritorna il `PracticalTask` intero), tutti i punti che mostravano l'id all'utente aggiornati a `programTaskId`: `schedule_tab.dart` (tooltip), `lessons_log_tab.dart` (riga log lezione), `today_screen.dart` (card task istruttore), `course_types_tab.dart` (colonna "ID" nel dialog admin ora edita `programTaskId`, l'`id` interno resta auto-generato e nascosto).
5. **Dati**: `programTaskId` popolato in `reference.json` (repo `corsi-data`) per tutti i 6 tipi via script Node (`id - min + 1`), push diretto via GitHub API (nessuna build necessaria, dato puro).
6. Build+push: `lib/models/reference_models.dart`, `lib/services/reference_service.dart`, `lib/screens/director/{schedule_tab,lessons_log_tab}.dart`, `lib/screens/instructor/today_screen.dart`, `lib/screens/master/course_types_tab.dart`. `flutter build web --release --base-href "/corsi/"` ok. Deploy Actions fallito 2 volte per errore infra transitorio GitHub Pages ("Deployment failed, try again later", non legato al codice), riuscito al 3° tentativo (`gh run rerun --failed`).

### Ultime modifiche (2026-07-04) — sessione 24 — fix `_selected` stale dopo salvataggio in schedule_tab (commit `647b640`)
Richiesta utente (verbatim): "ora di latenza molto meno, ma comunque dopo il salvataggio devo andare in un'altra sezione dell'app e poi ritornare per vedere le modifiche" — seguito diretto del fix sessione 23 (la latenza di persistenza era sparita, ma restava un problema di refresh UI).
1. **Root cause**: `_load()` in `schedule_tab.dart` ricarica `_courses` da `_courseService` ma riassegna `_selected` SOLO se `_selected == null`. Dopo un salvataggio (giorni esclusi, corso, utenti) `_selected` restava l'oggetto Course pre-modifica in memoria — i dati erano già persistiti (grazie al fix s23) ma la UI leggeva ancora il vecchio riferimento. Cambiare tab ricrea lo `State` (`initState` → `_selected = null`) e forza il repick da `_courses` fresco, da cui l'illusione "serve navigare via e tornare".
2. **Fix**: `_load()` ora risincronizza `_selected` cercando per id dentro `_courses` appena ricaricato (`.firstOrNull ?? _selected`), non solo quando è null. Punto unico condiviso da tutte e 3 le chiamate post-salvataggio nel file (righe 145, 176, 686) più `initState`.
3. Build+push: solo `lib/screens/director/schedule_tab.dart`, `flutter build web --release --base-href "/corsi/"` ok, deploy Actions verificato success (run `28714571315`).

### [SUPERATO s40: `_awaitWrite` rimosso, `refresh()` non sovrascrive i file in coda] Ultime modifiche (2026-07-03) — sessione 23 — fix bug persistenza courses.json/users.json (commit `1a714ee`)
Richiesta utente (verbatim): "niente, se cancello o inserisco un giorno tra quelli esclusi e premo salva non vedo modifiche nemmeno se ricarico la pagina, dopo tanto tempo vedo le modifiche" (giorni esclusi dalla pianificazione, `schedule_tab.dart` → `_showExcludedDates()`).
1. **Root cause**: `saveUsers`/`saveCourses` in `gh_db_service.dart` erano finite sulla coda di scrittura ottimistica (`_enqueueWrite`, fire-and-forget) invece che sincrone, rompendo l'invariante storica "users/courses/reference/amc restano sincroni" (sessione 11). Il `Future` del chiamante si risolveva prima che la vera PUT su GitHub arrivasse: un reload subito dopo "Salva" richiamava `init()` (svuota `_cache`, ricarica da GitHub) prima che la scrittura fosse arrivata → dati vecchi visibili per un po'.
2. **Fix**: nuovo helper `_awaitWrite(fileName)` (stesso pattern di `flushPending()` ma per un solo file) chiamato dopo `_enqueueWrite()` in `saveUsers`/`saveCourses`. Nessun caller rotto (tutti già in `await`). Copre transitivamente tutte le scritture corsi/utenti (create/update/delete/activate/complete corso, giorni esclusi, create/update/delete utente, auto-registrazione da login).
3. Build+push: solo `lib/services/gh_db_service.dart`, `flutter build web --release --base-href "/corsi/"` ok, deploy Actions verificato success (run `28685598062`).
4. Documentazione: nota Obsidian [[GhDbService]] arricchita (era stub) con le due strategie di scrittura e questo fix.

### [SUPERATO s23] Ultime modifiche (2026-06-22) — sessione 22 — collassato levelB1/levelB2→level, task pratici b2mil completati (corsi `574c244`, corsi-data `0681c49`+`99eb3bc`)
Richiesta utente (verbatim): "nella parte di modifica tipo di corso non capisco perchè hai messo livello b1 e livello b2, il livello è uno, in base al livello può andar bene per il b1 o per il b2 (si vede bene nella aer p 66). vedo che non riesci a prendere i task, id, ore ecc come hai fatto per il b1, dovresti poter leggere tutti i pdf, se non riesci a leggerli ti farò avere un pdf leggibile." Due richieste distinte.
1. **Schema `levelB1`/`levelB2` → `level` unico** (`SubmoduleInfo` in `reference_models.dart` + UI admin `course_types_tab.dart` + `reference.json`): verificato su tutti i 323 sottomoduli condivisi b1/b2 che i due campi non erano MAI popolati insieme — ogni entry (duplicata indipendentemente in `b1.modules`/`b2.modules`) aveva solo il proprio. L'utente aveva ragione: il livello di conoscenza EASA è una proprietà del sottomodulo nel contesto della singola categoria, non una coppia di valori. Nessun dato perso, solo nome campo.
2. **28 task pratici mancanti di b2mil** (id 179-206): il PDF (`b2mil.pdf`, 23 pagine) **è leggibile nativamente col tool Read** — un tentativo precedente con PyMuPDF/`get_text()` risultava vuoto ed era stato interpretato (erroneamente) come "tutto vettoriale, font anti-copia". Nessun PDF sostitutivo richiesto all'utente. Livelli/ore di b2mil erano già stati corretti in una passata precedente nella stessa giornata (commit corsi-data `c3ee5a2`); restava solo `practicalTasks: []` su tutti i 7 sottomoduli. Estratti dalla sez. "FASE B - Practical Element" (pag. 19-23): 50.1×5, 51.1×6, 53.1×2+53.2×1+53.3×1, 54.1×8, 55.1×5. Verifica aritmetica: 40h pratiche totali e 28 task, combacia col totale dichiarato a pag.13 del PDF ("N° Task Pratici Max 28", "Ore Addestramento Pratico Max 40"). Due refusi PDF corretti in trascrizione ("Disasseblaggio"→"Disassemblaggio", "Istallazione"→"Installazione" mod.55, incoerente con lo stesso termine speso correttamente nel mod.51).
3. **Nessun build/deploy necessario per la parte 2** (solo `corsi-data`); la parte 1 (modello Dart + UI) richiede invece `flutter build web --release` + push, già fatto nel commit `574c244`.
4. **Documentazione Obsidian**: nuove sezioni in [[Programma B2]] (schema level, task pratici b2mil); aggiornati [[Riferimenti Documentali]] (riga b2mil: testo nativo leggibile, non più "vettoriale/rendering"; task pratici completi) e [[Tipi Corso]] (link nota su riga B2mil). Nuova nota sessione [[Sessioni/2026-06-22]] sezione Task #63.
5. **Gap residuo non toccato**: `b2` (87/87 sottomoduli senza practicalTasks), `b1` (135/182), `b2_da_b1_3` (27/41), più `BTC VFI AVES.pdf` (PDF non ancora integrato come courseType). Dimensione non ancora valutata con l'utente — prossimo punto di decisione.

### [SUPERATO s22] Ultime modifiche (2026-06-22) — sessione 21 — verifica+correzione b1mil da PDF, task pratici mancanti, migrazione task_id legacy (corsi-data `a5bc8ba`)
Chiude Task #61 (documentazione Obsidian programmi): riverificato `b1mil.pdf` pagina-per-pagina (era l'ultimo programma "non ancora riverificato" rimasto, vedi [[Riferimenti Documentali]] in Obsidian).
1. **Fix `levelB1` sottomodulo 50.1**: 2→1 (PDF mostra livello 1 uniforme sui 3 blocchi di contenuto). Gli altri 5 sottomoduli (51.1, 53.1, 53.2, 53.3, 54.1) erano già corretti.
2. **25 nuovi `PracticalTask`** (id 154-178, globali su tutto reference.json) dalla sez. "FASE B - PRACTICAL ELEMENT" del PDF, mai trascritti finché b1mil non li aveva: 50.1×5, 51.1×6, 53.1×2, 53.2×1, 53.3×1, 54.1×10. Due task (54.1, N23/N24) col PDF a 1:30 — arrotondati 1h/2h (modello Dart `plannedHours` è `int`, nessun precedente frazionario in tutto il file) per mantenere invariata la somma sottomodulo (15h, già corretta).
3. **Scoperta: 165 record `schedules.json` con `task_id` stringa legacy `"1 m"`-`"25 m"`** (corso BTC2 `d3d468d5`, extension_type_id b1mil) — residuo di un import precedente alla modellazione `practicalTasks` di b1mil, da quando quell'array era sempre vuoto (lookup tornava sempre null, comportamento già gestito ma mai chiuso). Verificato che nessun path UI corrente può produrre questo formato (`schedule_tab.dart`, dropdown popolato solo da `practicalTasks`). Migrati a interi `153+N` (one-time, non uno shim).
4. **Conflitto con scritture live durante il push**: l'app live ha scritto 6 commit reali (utenti/presenze/pianificazione) tra l'inizio del lavoro e il push, incluso un cambio di formato `schedules.json` (compatto, senza spazi — il file è un array JSON a riga singola, qualsiasi riscrittura concorrente confligge testualmente anche su dati non sovrapposti). Risolto con `git fetch` + rebase, rifacendo la migrazione sopra `origin/main` fresco (non lo stantio locale) e scrivendo nel nuovo formato compatto. Verificato: 5402 record invariati, stessi 165 legacy ancora presenti pre-fix, zero altri dati toccati.
5. **Nessun build/deploy `corsi` necessario**: solo `corsi-data` toccato, nessun file `lib/`.
6. **Documentazione Obsidian**: nuova nota [[Programma B1]] (sezioni `# Programma B1` base + `# Programma B1mil` dettaglio, stesso schema di [[Programma B2]]); aggiornati [[Riferimenti Documentali]] (riga b1mil: non-riverificato→verificato) e [[Tipi Corso]] (link nota). Task #61 chiuso.

### [SUPERATO s21] Ultime modifiche (2026-06-22) — sessione 20 — integrazione 5° tipo corso b2_da_b1_3 (delta B2-da-B1.3), niente modifiche Dart (corsi-data `793d5ad`)
Continuazione diretta delle sessioni precedenti (estrazione b2.pdf/b2mil.pdf/01_BTC_MAML_B2_da_B1_3_AVES.pdf, task #58-59-62): il delta B2-da-B1.3 era stato scritto in reference.json come struttura parallela `deltaCourses`/`deltaCombinations`, NON consumata da nessun modello Dart (verificato leggendo `reference_models.dart` per intero: `PracticalTask{id,name,plannedHours}` vive in `SubmoduleInfo`, non in `ModuleInfo` — lo shape scritto in precedenza, `{n,ata,submodule,description,modality,duration}` a livello modulo, non sarebbe mai stato letto dall'app).
1. **Integrato come 5° `courseTypes`** (non come "estensione" tipo b1mil/b2mil): un frequentatore del delta fa SOLO questo corso, non lo somma a un altro — pattern peer-entry, non extension. Confermato via grep+agente che `category` è puramente display (nessuna logica derivata) e che l'hardcoding "+MIL" in `courses_tab.dart` è scoped a `courseTypeId=='b1'/'b2'` (non intercetta né è intaccato da un 5° id).
2. **41 practicalTasks ristrutturati** da shape modulo→submodulo: id 113-153 (max preesistente 112), ancorati alla foglia teorica più vicina per codice sorgente (es. task ATA "4.1"→submodulo "4.1.1", "13.4"→"13.4.b" non "13.4.a"). 3 nuovi sottomoduli stub senza foglia preesistente: 5.12 "Electrostatic Sensitive Devices", 14.1 "Constructional arrangement", 14.3 "Starting/Ignition Systems" (theoryHours:0, nessun fabbricato oltre l'identificazione).
3. **Rimossi `deltaCourses`/`deltaCombinations`**: metadati puramente documentali (documentRef/status/edition/note/totalX) senza campo Dart corrispondente — persi al primo save da `course_types_tab.dart` comunque. Contenuto già duplicato in Obsidian `Programma B2.md`.
4. **Verificato zero modifiche Dart necessarie** (agente Explore su reference_service/gh_db_service/courses_tab/schedule_service/course_models): `getCourseTypes()` e l'intera UI admin sono generici sulla lista, nessun hardcoding a 4 elementi. Il 5° tipo è già selezionabile per creare un corso reale, senza pulsante +MIL (corretto: non ha un'estensione mil propria, il mil è già nel percorso B1.3 di partenza).
5. **Script di trasformazione**: Node one-off (non committato), eseguito da `corsi-data` ripartendo dal blob HEAD (`git show HEAD:db/reference.json`, LF puro) per evitare di sporcare il diff con la conversione CRLF del working tree (`core.autocrlf=true` globale — il working tree mostra CRLF al checkout ma il blob committed è sempre LF; scrivere con `\n` + trailing newline e lasciare che autocrlf gestisca la conversione è la via più pulita). Verifica aritmetica per modulo+totale (378h teoria/63h pratica/41 task, zero collisioni id) PRIMA del commit.
6. **Nessun build/deploy `corsi` necessario**: nessun file `lib/` toccato in questa sessione, solo `corsi-data`. L'app legge `reference.json` a runtime via `GhDbService`.
7. **Task #61 ancora pendente**: documentazione Obsidian dedicata per b1/b1mil non ancora fatta (b1mil.pdf "non ancora riverificato").

### [SUPERATO s20] Ultime modifiche (2026-06-21) — sessione 19 — struttura voti da colonne Excel: assessmentCount, maxAttempts 4:3, backfill accertamento_number (commit corsi `7e514a8`, corsi-data `aee7bc7`)
Richiesta utente (verbatim): "ancora non è giusta la situazione voti: per il m1 bisogna fare 2 accertamenti e un esame, se si fallisce il 1° accertamento si hanno a disposizione 2 recuperi, poi bisogna fare il 2° accertamento, se si fallisce ci sono a disposizione 2 recuperi e poi esame. basta vedere la struttura delle colonne nel file excel voti" — richiesta esplicita di derivare la struttura dalle colonne Excel, non dalla descrizione verbale (nemmeno la propria). Il campo `accertamentoNumber` introdotto in s18 non bastava: mancava (a) un limite per modulo su quanti accertamenti distinti proporre, (b) il numero corretto di tentativi, (c) la migrazione dei voti già esistenti.
1. **`ModuleInfo.assessmentCount`**: nuovo campo per-modulo, numero di accertamenti distinti richiesti prima dell'esame, da conteggio gruppi di colonne nel file Excel "voti graduatoria 3btc.xlsx". Valori b1: `{1:2,2:2,3:2,4:1,5:2,6:3,7:4,8:1,9:1,10:1,11:3,12:4,15:3,16:2,17:1,18:1}` (corsi-data `16a586e`). Usato in `addableAccertamentoNumbers` per non proporre mai un accertamento oltre il numero previsto.
2. **`AssessmentType.maxAttempts` corretto**: era `accertamento ? 3 : 2` (conteggio errato), ora **`accertamento ? 4 : 3`** — verifica diretta colonne Excel: ogni accertamento ha Test+3 Recuperi (4 tentativi), l'esame Esame+2 Recuperi (3 tentativi). Propagato al getter dinamico (`grade_models.dart`) e alla stringa hardcoded in `grades_tab.dart` (era `const Text('...(2)')`, ora dinamica). `flutter build web --release` ok.
3. **Backfill `accertamento_number` su `grades.json`** (BTC3, 238 record, tutti con `accertamento_number` assente finora): scoperto che `notes` porta l'etichetta Excel verbatim ("1° Test"/"Esame"/"N° Recupero" — più affidabile di euristiche sul punteggio) e che `date`/`created_at` sono spesso identici nello stesso gruppo (import bulk, non ordinabili), ma l'**ordine originale dell'array** preserva l'ordine colonne Excel (verificato su tutti gli 87 gruppi attendee+modulo BTC3, zero violazioni). State-machine su questo ordine → 57 record con `accertamento_number=2` (moduli 1,2,3,5,6,12,16; nessuno ancora a un 3° nei dati reali). **Bug di import pre-esistente scoperto**: 13 record `notes="N° Recupero"` dopo un Esame non superato erano `type:"accertamento"` invece di `"esame"` (avrebbero contato sul limite tentativi sbagliato) — corretti nella stessa passata. Diff verificato via `git diff` prima del commit: esattamente 70 modifiche, nessun effetto collaterale.
4. Script di verifica in `C:\Users\Gianmarco\corsi_check\` (non committati, nessuno usa la KEY AES).
5. **Indagine "modulo 1 incompleto nonostante 70h corrette in Excel" risolta** (`corsi-data` commit `53c8acc`): il totale modulo 1 (70h) combaciava già col piano sia in Excel che nel calendario app, ma la distribuzione PER SOTTOMODULO no (app: 1.1=12h, 1.2=24h, 1.3=34h vs Excel/piano 14/21/35) — da qui i sottomoduli 1.1/1.3 mostrati come incompleti in UI pur a modulo "completo". Causa: 2 giorni di transizione tra sottomoduli (2025-03-13, 2025-03-21) confermati nel calendario con un solo `submodule_code` per l'intera giornata invece di dividerli per ora come da Excel (ordine righe Excel = ordine reale, stessa convenzione già validata per il backfill voti). Corretti 3 record in `schedules.json` (submodule_code+topic, by id). Nessuna assenza/recupero registrato su quegli slot, nessun altro dato impattato. Confermato con l'utente via `AskUserQuestion` prima di scrivere (modifica a dato di produzione condiviso).

### [SUPERATO s19] Ultime modifiche (2026-06-21) — sessione 18 — feedback critico utente post-s17: accertamenti distinti, assenza+recupero stessa riga, riverifica Excel (commit `9fbb23a`)
Richiesta utente (verbatim): sezione ricerca senza data completa/recuperi/progressione sottomodulo; modifiche Controllo istruttori ignorate; "casini" coi recuperi degli accertamenti — ogni modulo ha un numero diverso di accertamenti, ognuno recuperabile fino a 3 volte (esame unico per modulo, recuperabile 2 volte); voleva assenza+recupero (o avviso da recuperare) sulla stessa riga nella situazione del singolo studente; "nei recuperi c'è sempre lo stesso progressivo".
1. **Colonna data troppo stretta** (`lessons_log_tab.dart`): fix larghezza, data completa visibile.
2. **Progressione per sottomodulo in Storico lezioni** (`lessons_log_tab.dart`): badge ore/totale per sottomodulo, prima assente.
3. **Recuperi visibili in Storico lezioni** (`lessons_log_tab.dart`): i record di recupero non comparivano nel log direttore, ora esposti.
4. **Assenza + recupero sulla stessa riga, vista per-studente direttore** (`attendance_tab.dart`) + selettore sottomodulo in `_addRecovery`.
5. **Rework modello voti — accertamenti distinti per modulo** (`grade_models.dart`, `grade_service.dart`, `grades_tab.dart`, `attendee_grades_screen.dart`, `course_detail_screen.dart`): **root cause** del "sempre lo stesso progressivo": `Grade.type` era solo `'accertamento'`/`'esame'`, senza campo per distinguere QUALE accertamento di un modulo — `AttendeeGradeSummary` raggruppava tutti gli accertamenti di un modulo in un solo bucket per tipo, confondendo accertamenti diversi tra loro con i tentativi di recupero dello stesso. Fix: nuovo campo `accertamentoNumber` su `Grade`, raggruppamento su chiave composita `(AssessmentType, int)` (record Dart, funziona come chiave Map). Esame resta unico per modulo (`accertamentoNumber` forzato a 1), recuperabile 2 volte; accertamenti recuperabili 3 volte. Verificato con `flutter analyze` full-project: 0 errori, 0 regressioni (152 issue tutte pre-esistenti, non correlate).
6. **Riverifica Controlloistruttori.xlsx dopo modifiche utente** ("aggiustato la matematica e aggiunto le ore del 6.6"): file modificato 20/06/2026 (confermato via `LastWriteTime`). Trovate 2 righe nuove: sottomodulo 6.6, istruttore Palmieri Biagio, datate **08/10/2026** — quasi certamente un errore di digitazione (tutte le righe 6.6 circostanti sono 2025; BTC3 è già al ~71%); da segnalare all'utente, non bloccante, nessuna azione presa. Riconciliazione (Excel "regolari" per sottomodulo normalizzato vs `reference.json` fresh via `gh api`): **6.6 ora esattamente 18/18** (era 16/18) — stesso gap già colmato lato app in s10 con inserimento sintetico 2025-11-07; quasi certamente le stesse 2 ore reali registrate due volte, nessuna ulteriore modifica richiesta lato app. **Riconciliazione estesa a TUTTI i moduli BTC3**: zero discrepanze reali confermate ovunque (1,2,3,4,5,6,8,9,10,16 match esatto; 7,11,12,15,17,18,50,51,53,54 sotto piano, normale per corso in corso; nessun modulo eccede il piano). Conclusione s16 ribadita project-wide. Nessuna modifica al codice per questo punto (verifica pura).
7. **Build+push**: solo `lib/...` staged (8 file), mai `build/web` (tracciato per storia ma da NON committare, vedi `.gitignore` `/build/`), `flutter build web --release` + `flutter analyze` prima del commit. Commit `9fbb23a`.

### [SUPERATO s18] Ultime modifiche (2026-06-21) — sessione 17 — coda TODO pendenti da s16, tutti chiusi
Richiesta utente: chiudere i 6 TODO lasciati aperti a fine sessione 16 (vedi sezione TODO pendenti, ora svuotata).
1. **Overflow badge task in calendario** (`schedule_tab.dart`, commit corsi `9961a5d`): badge cella mostra solo l'ID task invece del nome intero quando non entra.
2. **Tab direttore "Storico lezioni"** (commit corsi `2fe1e4a`): nuova tab con filtri data/modulo/sottomodulo/task/istruttore/assenti/recuperi sulla lista lezioni fatte. Il filtro "in recupero" usa `computePerModuleStats(...)['toRecover'] > 0` per frequentatore selezionato.
3. **Root cause "dati storici BTC3 indistinguibili da dati nativi"** (`schedule_tab.dart`, commit corsi `a3ff5aa`): la ricostruzione storica (s10/s16) aveva già corretto `topic` nei dati importati per usare il nome reale del sottomodulo invece del codice grezzo (es. "6.6"); editare il sottomodulo di una lezione dalla UI direttore reimpostava però `topic` al codice grezzo, vanificando la correzione ad ogni modifica futura. Ora il path di editing nativo imposta `topic` allo stesso modo dei dati ricostruiti.
4. **Voti: stato recupero su ultimo tentativo, non storico** (`grade_models.dart`, commit corsi `80dff4b`): nuovo concetto `latestAttempts` — `hasFailing`/`weightedAverage` guardano solo l'ultimo tentativo per tipo accertamento. Un voto negativo poi recuperato non resta "da recuperare" per sempre. Aggiunta etichetta "Tentativo N di M" + nota di stato, visibile a frequentatore/direttore/admin.
5. **Assenze: data vera di recupero** (`schedule_models.dart` + `attendance_service.dart`, commit corsi `2b37eee`): nuovo getter `AttendanceRecord.recoveryDate` — la vera data di recupero è incorporata nello schedule_id sintetico dei record recupero (`recovery:...:YYYY-MM-DD:mN[:tipo]`), non `confirmedAt` (timestamp di inserimento dati, usato per errore in dialog/raggruppamento direttore). Nuovo `AttendanceService.pairAbsenceRecoveries()`: abbinamento FIFO assenza↔recupero per pool modulo+tipo (il modello non ha legame 1:1 tra assenza specifica e recupero specifico). Frequentatore vede "Recuperata il dd/MM/yyyy"; direttore vede la stessa data nei chip della tab Per Lezione.
6. **Verificato (nessuna modifica)**: ore da recuperare teoria/pratica (`toRecover/toRecoverT/toRecoverP`, s11/s16) già esposte chiaramente in UI sia a frequentatore (card riepilogo + alert dedicato + dettaglio per modulo) sia a direttore (per-studente + per-modulo, etichette "(100%)"/"(oltre 10%)").

Tutti i TODO storici del progetto risultano chiusi a fine s17.

### [SUPERATO s17] Ultime modifiche (2026-06-20) — sessione 16 — correzione completa programma b1 da syllabus PDF + fix label UI + verifica BTC3 (zero discrepanze)
Richiesta utente: estrarre da `02 - SYLLABUS_EI_B1_Combinato_(T+P)_Rev.1.pdf` nomi/durate/numeri task corretti per `reference.json` (tipo corso `b1`), enforce dell'invariante "somma ore task pratica di un sottomodulo = practicalHours del sottomodulo", poi confronto finale programma corretto vs Controllo istruttori.
1. **`reference.json` b1 corretto da ground-truth PDF** (corsi-data commit `b10b2fe`, merge su 100+ commit upstream concorrenti — l'app live scrive di continuo sullo stesso repo dati): 3 fix `theoryHours` modulo 1 (1.1=14, 1.2=21, 1.3=35) + 47 sottomoduli con `practicalTasks` ricostruiti (id/nome/ore corretti) sui moduli 3, 7, 11A, 11B, 12, 15, 16, 17. Script riproducibili (locali, NON in repo): `C:\Users\Gianmarco\fase_b_parse.py` (estrae 112 task da dump tabella PDF FASE B, risolve l'ambiguità 11A/11B per bilancio ore pagina 12), `rebuild_b1_tasks.py` (applica il fix), `diff_reference.py` (verifica). Verificato 0 violazioni invariante, 0 nomi task mancanti, 112 task totali. 9 "issues" residue nel diff sono falsi positivi noti (submoduleCode 11A.x/11B.x nel ground truth normalizzato come 11.x — solo formato, non un errore).
2. **Fix bug ricorrente label tagliata sul bordo** (`course_types_tab.dart`, commit corsi `4c05c3a`): `InputDecoration.labelText` dentro `SizedBox`/`Row` stretti tronca la label. Sostituito con helper `_labeledField()` (Text sopra il campo via Column) su tutti i campi di moduli/sottomoduli/task. Aggiunto anche indicatore live nel subtitle del sottomodulo: se somma ore task ≠ pratica pianificata, mostra "(≠ pratica)" in rosso. Memoria salvata: [[feedback_flutter_label_cutoff]] — pattern da ricontrollare ad ogni nuovo campo stretto.
3. **Discrepanze programma corretto vs Controllo istruttori (BTC3) — ANALISI INIZIALE ERRATA, CORRETTA in seguito nella stessa sessione**. Prima stesura: metodo che escludeva solo le righe senza Istruttore, sommando tutto il resto (regolari + recuperi) → riportava 3 false discrepanze (mod.3 pratica +3h, mod.8 teoria +9h, mod.9 teoria +4h). **Bug**: non distingueva le righe `Recuperi` (ora di recupero mirato per un assente, ora ADDIZIONALE) dalle righe regolari. L'utente ha contestato il risultato pastando il registro grezzo del modulo 9 e chiedendo "non capisci il foglio excel??"; ha poi chiarito la semantica reale delle colonne: "la colonna dopo l'istr è per le assenze e dopo i recuperi" (confermato anche dal fatto che Lorenzo Codina, un frequentatore, compariva in colonna Recuperi). **Metodo corretto**: riga conta come ora SOLO se Istruttore non nullo; tra queste, "regolari" (Recuperi vuoto → conta nel piano base) vs "recupero" (Recuperi popolato → ora extra, tracciata separata, NON sommata al piano base). **Risultato corretto: zero discrepanze reali.** Moduli 1,2,3,4,5,6,8,9,10,16 = match esatto col piano (comprese le ore pratica di 3 e 16); moduli 7,12,15 sotto piano perché ancora in corso in BTC3 (normale); moduli 11,17,18 a 0h registrate (non ancora iniziati). I 3 "scostamenti" della prima stesura erano interamente ore di recupero (es. modulo 9: 4 righe del 19/11, 27/11, 01/12, 02/12/2025 con `Recuperi=LORENZO CODINA`, recupero delle sue assenze in sottomodulo 9.2 e 9.8) misclassificate come ore regolari in eccesso. Nota: l'assenza di Codina in sottomodulo 9.3 (15/10/2025) non ha una riga di recupero corrispondente nel registro attuale — verificare se è ancora da recuperare.
   - **Nota collaterale**: il foglio `Attività formativa 3btc` riga "ore da fare" riporta SOLO `theoryHours` (mai T+P) per ogni modulo — combacia esattamente col programma corretto, non è un errore, è solo una metrica diversa (teoria-only). Non confondere con la pratica, tracciata altrove.

### [SUPERATO s16] Ultime modifiche (2026-06-20) — sessione 15 — admin CRUD tipi corso + nomi task visibili ovunque
Richiesta utente: l'admin deve poter creare nuovi tipi corso (moduli + ore T/P + task pratica con id/nome/durata) e modificare quelli esistenti (durate attuali errate su alcuni). I riepiloghi (incluso controllo istruttori) devono sempre derivare dalla programmazione lezioni del direttore.
1. **`reference.json` diventa scrivibile** (prima era solo lettura): `GhDbService.saveReference()` + `ReferenceService.saveCourseTypes()`/`nextTaskId()` (id task univoco su tutto il file)/`isCourseTypeInUse(id)` (un tipo corso in uso da un `Course` non è eliminabile).
2. **`PracticalTask.name`** (reference_models.dart): nuovo campo, da/a JSON. Prima i task pratica avevano solo `id` e `plannedHours`.
3. **Nuova schermata admin `course_types_tab.dart`** (5° tab in `master_shell.dart`, icona `tune`/"Tipi Corso"): CRUD completo su tipi corso → moduli → sottomoduli → task pratica. Creazione nuovo tipo corso da zero, editing di b1/b2/b1mil/b2mil esistenti, eliminazione bloccata se il tipo è in uso da un corso.
4. **Nome task visibile ovunque** (prima il campo era scrivibile ma mai mostrato — gap chiuso): nuovo `ReferenceService.taskName(effectiveType, taskId)` (scan singolo, per call-site low-volume) + pattern a mappa precalcolata per-tipo-corso (per call-site high-volume, stesso pattern già usato per i nomi sottomodulo in `my_schedule_screen`). Aggiornati: calendario direttore (`schedule_tab.dart`, badge cella + dropdown `_addLesson`), agenda istruttore (`my_schedule_screen.dart`), oggi istruttore (`today_screen.dart`), agenda frequentatore (`attendee_schedule_screen.dart`). `taskId` resta `dynamic` (int per task base 1-112, String per task MIL legacy "1 m"-"25 m" non presenti in reference.json → `taskName` ritorna null, si mostra il raw id come fallback).
5. **Riepiloghi/controllo istruttori già live da reference.json + programmazione lezioni** (verificato, nessuna modifica necessaria): non c'è cache che richieda invalidazione manuale — modificare una lezione vecchia in `schedule_tab` aggiorna automaticamente sia il riepilogo direttore sia quello admin, perché entrambi leggono `getLessonsForCourse`/`getCourseType` a ogni `build()`.
6. **Build+push**: solo `lib/...` staged (mai `build/web` o `git add -A`), `flutter build web --release --base-href "/corsi/"` prima del commit. Nessun test in browser eseguito in sessione (nessun tool di controllo browser disponibile) — da verificare manualmente: dialog creazione/editing tipo corso, eliminazione bloccata su tipo in uso, etichette task nei 5 punti elencati al punto 4.

### Ultime modifiche (2026-06-18) — sessione 14 — qualifiche e griglie AMC 100% dai titoli nei doc (SUPERA s12 e s13 punto 2)
**Modello autoritativo (utente)**: l'UNICO modo di assegnare i moduli insegnabili è la griglia AMC, derivata dai **TITOLI**. I conferimenti (`Conferimenti_Istruttori.xlsx`) **NON sono più validi**. Niente reverse-engineering delle griglie.
1. **`qualifications` ricostruite SOLO dai titoli** nei "stato di servizio" (commit corsi-data b4b8529): (a) licenza categoria+aeromobile, (b) 4 lauree note dal testo (ing. elettronica/telecomunicazioni→`laurea_elettronica`, meccanica→`laurea_meccanica`, aerospaziale→`laurea_aerospaziale`; Palmieri hardcoded aerospaziale perché il doc non riporta la parola laurea), (c) corso Sicurezza Volo→`sv`, (d) Istruttore Normativa Aeronautica (checkbox tab QUALIFICHE, rilevamento X/Wingdings a sinistra della label)→`nam`.
2. **Griglie AMC rigenerate 100% dai titoli** via amcRules (replica `AmcService.applyQualifications`: aggiunge se insegnabile, **RIMUOVE se no**). +128 / **−918** (purga le assegnazioni non coperte da titoli, incluse quelle da conferimenti s13 e additive s12).
3. **Modulo 3 (3.1–3.18) solo a chi ha `laurea_elettronica`**: Ardia, Principe, Carrino (ing. elettronica), Onofri (ing. telecomunicazioni, typo doc "Telecomincazioni" gestito con regex larga). **Ciula e Mirizzi** (solo B2, nessuna laurea) **NON insegnano più Modulo 3** (richiesta esplicita utente).
4. **Categoria B1.x: la macchina determina la sotto-categoria** — UC-228/VC-180A→b1.1, elicotteri→b1.3. Corregge il refuso di **Balloi** (elicotteri CH-47/AH-129A/RH-206A/UH-205A scritti sotto "B1.1" → letti come b1.3).
5. **15 istruttori restano senza qualifiche** perché i loro doc NON elencano licenze su macchina (categoria senza aeromobili, o tabella vuota): Spinella, Schitti, Corzani, Faroppa, Intermite, Scacco, Monti, Tridici, Orsini, Piccioli, Mechal, Pignotta, Falconi, Bargagli, Pizzichetti. Per assegnar loro moduli serve completare i doc o aggiungere i titoli a mano in `users_tab`.
6. **Script locale** (NON committato, contiene KEY): `corsi-data/build_quals_from_titoli.py`. Aggiunto `corsi-data/.gitignore` (`*.py`, `*.bak`, `_*`) per blindare la KEY AES (commit 27ee086).

### [SUPERATO s14] Ultime modifiche (2026-06-17) — sessione 13 — toggle Solo GO/Tutti in tabella AMC + griglie da conferimenti ufficiali
1. **Toggle "Solo GO / Tutti" nella Tabella AMC** (`amc_tab.dart`, commit corsi 13c9d98). Interruttore in toolbar: filtra gli istruttori mostrati per ogni sottomodulo ai soli GO (stessa regola di `currency_tab`: `goOverride` OR `teach>=6h`/365gg AND `prof>=35h`/2anni AND DAA non scaduta) oppure tutti. Conteggio totale per riga segue il filtro. Usa `GradeService.getTeachingHoursRollingYear` + `getProfessionalUpdateHoursLast2Years`.
2. **Griglie AMC popolate dai conferimenti ufficiali** (commit corsi-data d355dbd, +170: 153 teoria + 17 pratica, **0 rimozioni**). Fonte: `C:\Users\Gianmarco\Documents\5. Istruttori Completo\Conferimenti_Istruttori.xlsx` (master conferimenti d'insegnamento, formato per righe: col A nome, col E+ codici "Teoria/Pratica Modulo N", "T7.1", "P3.5", `//`=vuoto). Script locale (NON committato, contiene KEY): `corsi-data/populate_grid_conferimenti.py`.
   - **Solo griglia, `qualifications` NON toccate**: un conferimento d'insegnamento non implica la licenza categoria+aeromobile → niente reverse-engineering di licenze/lauree (coerente con "le uniche lauree sono Ardia/Principe/Palmieri/Grandi").
   - **Mapping codici al schema app**: `12.7.1/.2/.2B`→`12.7`, `6.5.4`→`6.5`, `11.N`→`11A.N`, `P11.9`→`11A.9`, `P12.7.2`→`12.7`. **Skip** `P3.5/P3.6/P7.21` (assenti dallo schema pratica), **VETRUGNO** (non istruttore in users.json).
   - **CAVEAT fragilità**: i codici rule-covered aggiunti a istruttori con `qualifications` vuote (~163 in analisi pre-sync) verrebbero rimossi se un admin riapre e **salva** quell'istruttore in `users_tab` (perché `applyQualifications` con quals vuote toglie i codici rule-covered). `applyQualifications` NON gira al load, solo su salvataggio esplicito → in pratica persistono. Per renderli permanenti servirebbe un concetto di "conferimento manuale" o una guardia "se quals vuote, non rimuovere" (TODO non implementato).

### [SUPERATO s14] Ultime modifiche (2026-06-17) — sessione 12 — titoli istruttori (qualifiche AMC) da 'stato di servizio' 2026
Aggiunto il campo `qualifications` agli istruttori in `corsi-data/db/users.json` (commit corsi-data 27e2bc7) e rigenerate `amc.json` theoryGrid/practiceGrid in modo **additivo**.
- **Fonte**: unione di tre sorgenti — (1) parse della tabella LICENZA dei file "stato di servizio" 2026 in `C:\Users\Gianmarco\Documents\5. Istruttori Completo` (categoria B1.x/B2/C + aeromobile → qualifica AMC `bX.Y_<ac>`), (2) reverse-engineering delle griglie AMC già curate (set-cover minimale), (3) le 4 lauree note: **Ardia/Principe → laurea_elettronica, Palmieri → laurea_aerospaziale, Grandi → laurea_meccanica**.
- **Risultato**: 22 istruttori valorizzati (23 con quals incl. Ardia preesistente), 661 add in griglia, **0 rimozioni** (l'unione contiene sempre il grid-reverse → la rigenerazione non toglie nulla). Nessun campo cifrato/credenziale alterato; JSON mantenuti compatti (1 riga).
- **Script riproducibili** (locali, NON committati nella repo dati perché contengono la KEY AES): `corsi-data/parse_licenze.py` (estrazione docx) e `corsi-data/reconcile_quals.py` (unione + scrittura + rigenerazione griglie). Artefatto temp: `corsi-data/db/_parsed_licenze.json`.
- **Mapping aeromobile→AMC** (in `parse_licenze.py`): AH-129A/C/D→ah129d, CH-47C/F→ch47f, RH-206A/C→rh206c, UH-90A/NH-90→nh90, UH-169B/D→uh169d, UC-228→uc228, VC-180A→vc180a, HH-412A→hh412a, UH-212→uh212, UH-205A→uh205a; MRH-109A non in AMC (skip); RQ-7C+B2→b2_apr. Categoria C → nessuna qualifica AMC.
- **Nota**: i titoli SV/NAM stanno in una tabella QUALIFICHE separata (non nella tabella licenza); sono stati recuperati dal grid-reverse (Minissi/Signore→sv, Niespolo→nam).

### Ultime modifiche (2026-06-16) — sessione 11 — ore da recuperare (pratica 100% + teoria oltre 10%)
Sia il frequentatore sia il direttore vedono ora **quante ORE il frequentatore deve ancora recuperare**, con la regola: **pratica = 100% delle assenze**, **teoria = solo le ore eccedenti la soglia 10% del modulo** (`floor(ore_modulo/10)`, come Excel "assenze 3btc").
1. **`attendance_service.dart` — `computePerModuleStats`**: nuovi campi per modulo `threshold` (=`total ~/ 10`), `toRecoverP` (=`unrecoveredP`, pratica 100%), `toRecoverT` (=`max(0, absentT − threshold − recoveredT)`, teoria oltre soglia al netto dei recuperi teoria), `toRecover` (=somma).
2. **`attendee_attendance_screen.dart`**: `recoveryWindow`/`anyWarn` ora da `toRecover` (prima usava il 10% delle sole ore di teoria — riconciliato alle ore totali modulo). Alert "Ore da recuperare: Xh · Yh pratica · Zh teoria" con dettaglio per modulo; nel dettaglio modulo la teoria "da recuperare" mostra `toRecoverT`; label rossa "DA RECUPERARE: Xh · pratica · teoria".
3. **`attendance_tab.dart` (director)**: card frequentatore con riga "Da recuperare: Xh · pratica (100%) · teoria (oltre 10%)" e bordo/warn da `toRecover`; riga modulo idem. Rimosso il vecchio calcolo warn basato su `unrecoveredT/theoryHours`.

### Ultime modifiche (2026-06-16) — sessione 10 — ricostruzione BTC3 da Excel + visibilità recuperi per tipo
1. **Ricostruzione lezioni/record BTC3 da `Controlloistruttori.xlsx`** (script `C:\Users\Gianmarco\reconstruct_btc3.py`, corsi-data commit 5fecbfc). Rigenera SOLO BTC3 dai moduli Excel {1,2,3,4,5,6,7,8,9,10,12,15,16}, preserva tutto il resto (incluse le lezioni M11 non-Excel confermate).
   - **Regola 1** (più assenti in una stessa ora): riga nuova, stessa data/lezione, SENZA istruttore.
   - **Regola 2** (recupero): riempi tutto TRANNE "assenti", una riga per frequentatore/ora di sottomodulo recuperato.
   - **Conteggio**: le righe con "recuperi" valorizzati e le righe senza istruttore NON contano come ora di lezione.
   - **Mapping sottomoduli**: codici a 3 componenti (es. 6.5.1) → modulo padre 6.5 (`normsub` strip 'P/p' + collapse X.Y.Z→X.Y).
   - Risultato verificato: 1371 lezioni reali Excel + 2 inserite = 1373; 4 lezioni M11 preservate; 311 record assenza; 63 record recupero; 0 non collegati. MORELLI Simone escluso. LA RASPATA M3 10rec/M4 19rec confermati fedeli all'Excel (recupero in blocco di un late joiner, nessuna assenza inventata).
2. **Gap 2h modulo 6 colmato**: inserite 2 ore di **6.6 teoria** venerdì **2025-11-07**, slot **4 e 5**, istruttore **Palmieri Biagio** — nelle prime due ore libere dopo il blocco 6.6, senza toccare le lezioni reali. Modulo 6 ora 160h (6.6 = 18h).
3. **Visibilità recuperi per tipo (corsi app, commit 47ca62c)**: nelle assenze del frequentatore ora si vede quali assenze sono state recuperate, separate per teoria/pratica.
   - `schedule_models.dart`: `AttendanceRecord` + `recoveredSubmodule`/`recoveredType` (from/toJson).
   - `attendance_service.dart`: `computePerModuleStats` calcola recoveredT/recoveredP per modulo da `recovered_type` (legacy senza tipo → euristica pratica-prima); `saveRecovery` accetta `recoveredType`/`recoveredSubmodule`, id sintetico con suffisso tipo.
   - `attendee_attendance_screen.dart`: breakdown "Teoria/Pratica: X ass. · Y recuperate · Z da recuperare" per riga modulo; card recupero col sottomodulo+tipo.
   - `attendance_tab.dart` (director): dialog recupero con ChoiceChip Teoria/Pratica, passa `recoveredType`.

### Ultime modifiche (2026-06-14) — sessione 9 — sicurezza, robustezza, grafica (commit 4293970)
1. **Cifratura PII con IV casuale (crypto_service.dart)**: nuovo formato `ENC1:<ivB64>:<ctB64>`, IV random per record (niente più leak di uguaglianza). Decifra ancora il legacy `ENC:` (IV zero) → retrocompatibile. La chiave resta nel bundle: per riservatezza piena serve il proxy.
2. **Hashing password PBKDF2 (gh_db_service.dart)**: `hashPassword` ora PBKDF2-HMAC-SHA256, 10000 iter, salt 16B per-utente → formato `pbkdf2$<iter>$<saltB64>$<hashB64>`. `verifyPassword` const-time, accetta anche i vecchi SHA-256. `auth_service.login` migra l'hash legacy al primo login OK (best-effort `.ignore()`). `change_password_dialog` usa `verifyPassword`.
3. **Proxy token (gh_config.dart + proxy/)**: `PROXY_URL`/`APP_KEY` via dart-define. Se valorizzati, le chiamate passano dal Cloudflare Worker (`proxy/worker.js` + `wrangler.toml`) che custodisce il token GitHub lato server; il client non invia più il PAT. Default vuoto = comportamento attuale (GitHub diretto col PAT). **TODO utente**: deployare il Worker, settare i secret, aggiungere i dart-define nel workflow, rimuovere READ_PAT, revocare il vecchio PAT.
4. **Robustezza salvataggi**: `_writeFile` (scritture sincrone users/courses/amc) ora imposta `saveError` sul fallimento → SnackBar globale (rete di sicurezza per tutti i call-site). In più try/catch con messaggio specifico su: creazione/modifica corso (courses_tab), scadenza DAA e GO manuale (currency_tab). Listener globale in `app.dart` + helper `lib/utils/snackbar.dart` (`showAppError`/`showAppInfo`, `scaffoldMessengerKey`).
5. **Grafica login (login_screen.dart)**: sfondo a gradiente verticale, alone luminoso radiale dietro al logo, logo dentro un anello con bordo+glow, form dentro una card (bordo kBorder, ombra). Theme: aggiunti `dialogTheme` (DialogThemeData) e `snackBarTheme` (SnackBarThemeData, floating).

### Ultime modifiche (2026-06-15) — sessione 8
1. **Reimport M3 BTC3 completo (corsi-data, commit 5d2340b)**: 124 lezioni M3 (90h teoria + 20h pratica + 10h recupero Laraspata teoria + 4h recupero Codina 3.5P pratica).
   - Laraspata: 10 lezioni recupero teoria senza istruttore (11/06→20/06/2025, submoduli 3.1, 3.12, 3.15, 3.16, 3.17, 3.18).
   - Codina: 4 lezioni recupero pratica 3.5P (15/07 task2 Ponticelli, 16/07 task2 Ponticelli, 17/07 task3 Ponticelli, 21/07 task3 no instructor).
   - Fix completamento per sottomodulo già deployato (commit e8fdbd9 + GitHub Actions auto-build).

### Ultime modifiche (2026-06-15) — sessione 7
1. **Fix corretto completamento per sottomodulo (schedule_service + overview_tab, commit e8fdbd9)**:
   - `schedule_service.dart`: rimosso skip a livello modulo (modPlanH/modDoneH); aggiunto `if (remT==0 && remP==0) continue;` dentro il loop per sottomodulo. Ora il generatore pianifica ORE per ogni sotto che non ha ancora completato il suo piano individuale.
   - `overview_tab.dart`: `doneT/doneP` calcolati come `Σ min(subRaw, subPlan)` per ogni sottomodulo (non più min(modRaw, modPlan)). Rimosso `isModuleDone` errato da `_showModuleDetail`. Stessa correzione per i totali corso.
   - Regola: un modulo è completo iff OGNI sottomodulo ha fatto >= pianificato individualmente.
2. **Laraspata (BTC3, verifica Controlloistruttori.xlsx)**:
   - Ha recuperato pratica: sì (7.3P: 1h feb 2026, 7.8P: 2h apr 2026, 8.4: 8h set 2025)
   - 10% per modulo: SUPERA in M3 (~21h su 90h = 23%) e M12 (47h su 360h = 13%). Globale: ~125h su 1778h = 7% (OK).

### Ultime modifiche (2026-06-14) — sessione 6
1. **Generator: skip moduli completati (schedule_service.dart)**: se doneH >= planH per il modulo, viene saltato interamente (fix M3/M6 che avevano ore extra su alcuni sottomoduli e deficit su altri).
2. **Generator: fasi per differenza (schedule_service.dart)**: `blocksByPhase` replace `moduleBlocks`. Fase 0 = no prereq, fase 1 = perDifferenzaOf==12 (M11A subs dopo M12), fase 2 = perDifferenzaOf==11 (M11B dopo M11A). Interleaving separato per fase.
3. **SubmoduleInfo.perDifferenzaOf** (reference_models.dart): campo `int?` letto da `"perDifferenzaOf"` in JSON.
4. **reference.json** (corsi-data): 14 sottomoduli M11A → `"perDifferenzaOf": 12`; 3 sottomoduli M11B → `"perDifferenzaOf": 11`.
5. **X cancella lezione** (schedule_tab.dart): `Icon.close` size 10→14 + Padding(all:3).
6. **AppUser titolo/licenza** (user_models.dart, user_service.dart): campi opzionali salvati in JSON; `createUser`/`updateUser` li gestiscono.
7. **users_tab.dart**: campo Titolo abilitazione + Licenza Part-66 + pulsante "Auto-popola" (estrae categorie B da qualifiche AMC selezionate).

### Ultime modifiche (2026-06-13) — sessione 5
1. **Fix record recuperi BTC3 (records.json, corsi-data commit 005160e)**: eliminati 63 record sintetici con recovered_module errato (erano in M3/M4 dove nessuno aveva assenze); i 63 record recupero da Excel ora hanno `recovered_module` = module_number della lezione di recupero.
2. **Soglia recuperi globale (attendance_service.dart, commit 0d342f5)**: `attendeesOverRecoveryLimit` ora usa soglia globale — assenze nette totali > 10% ore totali pianificate del corso (come formula Excel "nette oltre soglia"). Prima era per-modulo (molto più restrittivo). Con ~1680h pianificate (b1), soglia = 168h; GRECO max 81h nette = 4.8% → tutti OK.
3. **Task ID pratica (sessione precedente)**: aggiunto `task_id` su `ScheduledLesson`, dropdown task nel dialog _addLesson, badge "T{id}" nel calendario, visibile in tutti i ruoli. Auto-assegnazione nella generazione.

### Ultime modifiche (2026-06-13) — sessione 4
1. **Note slot vuoti (schedule_tab)**: tasto destro/long-press su cella vuota → dialog testo libero per aggiungere nota (es. "Solo 4 ore — visita medica"). Nota visualizzata in giallo con icona sticky_note. Elimina con tasto "Elimina" nel dialog. Dati in `notes.json` (nuovo file corsi-data, caricato da GhDbService). `SlotNote` model, `getNotesForWeek/addNote/deleteNote` in ScheduleService.
2. **Generatore intelligente**: venerdì filtrato a slot 1-3 (bug fix — prima usava tutti e 6 gli slot). Best-effort rotazione blocco stesso sottomodulo al venerdì (lookahead 40). Pratica in blocchi da 4h (era 2-3h). Teoria max 3h.
3. **Commit**: `1be99bb`

### Ultime modifiche (2026-06-13) — sessione 3
1. **Dialog recupero (schedule_tab)**: pratica suggerita per prima. `unrecPByModule`/`unrecPByAttendee` calcolati separatamente. Dropdown moduli: badge rosso "XP" se ci sono ore di pratica da recuperare, giallo "XT" per teoria. Chip frequentatori: badge "P" rosso + ordinati pratica-first per il modulo selezionato. Testo suggerimento aggiornato. Commit: `305d1b3`

### Ultime modifiche (2026-06-13) — sessione 2
1. **Barra bicolore T/P (theme.dart)**: `splitBar(pT, pP, {height})` — teoria kPrimary + pratica kAccent + residuo kSurface. Usata in admin e director.
2. **Admin course_detail_screen**: chip M11A/11B `width:48 softWrap:false overflow:ellipsis`, barra bicolore `splitBar(pT,pP,height:5)`, tap modulo → dialog Totale/Teoria/Pratica ore+%.
3. **Director overview_tab**: barra bicolore modulo, rimossa "h" dal testo durata `done/total`, tap modulo → dialog dettaglio. `rawT`/`rawP` spostate a scope funzione per fix compile error.
4. **BTC3 verifica dati**: tutti i moduli corretti — M6 gap 2h genuino (non ancora insegnato), differenze App/Excel solo su date post-registro (2026-06-08/09) legittime.
5. **Commit**: `0360bf0`

### Ultime modifiche (2026-06-13) — sessione 1
1. **UI overview direttore**: `_statCard` supporta `onTap` + icona info; tap su "Ore svolte" apre dialog con Totale/Teoria/Pratica ore. Barre modulo con testo `XX/XXh` in `SizedBox(w:64)` → larghezza uniforme. Label "M11A"/"M11B" in `SizedBox(w:52, softWrap:false)` → stessa riga.
2. **UI voti frequentatore**: rimossa label SUFFICIENTE/INSUFFICIENTE; posizione graduatoria su riga propria a larghezza piena (non più troncata con "...").
3. **BTC3 dati**: 140 lezioni duplicate rimosse (1523→1371 entro finestra registro), assenze ricreate da Excel con UUID completi. records.json: 1594 record totali.

### Ultime modifiche (2026-06-12)
1. **Split M11 → 11A/11B (b1, corsi-data)**: reference.json — modulo 11 = "11A" Turbine (T114/P30, sottomoduli 11A.*), nuovo modulo 18 = "11B" Piston (T6/P5, sottomoduli 11B.*). 82 lezioni in schedules.json migrate a module_number 18. Campo `label` su ModuleInfo + `displayCode` + `ReferenceService.moduleLabel(int)` (cache statica invalidata in `GhDbService.init()`). Etichette applicate in TUTTI gli schermi (director/instructor/attendee/master) e nel PDF export.
2. **b2 M13**: practicalHours 179→174 (allineato alla somma sottomoduli, il generatore pianifica per sottomodulo). Anomalie note lasciate: 13.19 "Oxygen systems" duplicato T0/P0, 13.17 P19 non multiplo di 5. Verificati tutti e 4 i tipi corso: zero discrepanze modulo/sottomoduli.
3. **Voti rework (grades_tab director)**: inserimento da tastiera (TextField autofocus, virgola o punto, validazione 0-30 live, Enter salva) al posto dello Slider; tap su cella con voti → dialog lista voti con chip Accertamento (kPrimary) / Esame (kWarning), modifica e cancella (con conferma) per il direttore, pulsante "Aggiungi voto". `Grade.copyWith`, `GradeService.updateGrade/deleteGrade`. Dopo scritture basta `setState` (cache ottimistica).
4. **Admin parity (course_detail_screen)**: etichette moduli (displayCode/moduleLabel), cap ore "done/total h" nel riepilogo, tab Voti con celle cliccabili → dialog dettaglio voti in sola lettura (stessi chip del dir), soglie colori corrette a 22.5/30 (prima erano 75/60 su scala 100, sbagliate).
5. **_addLesson fix (schedule_tab)**: lista moduli limitata a quelli con sottomoduli ancora da pianificare, dropdown sottomodulo con ore residue per voce, selSub nullable (niente preselezione sbagliata), dropdown `isExpanded` (niente overflow).
6. **Data nel dialog voti (grades_tab)**: `GradeService.addGrade` accetta `date`, dialog con date picker (default oggi), usata anche in modifica via `copyWith(date:)`.
7. **% completamento corso (admin)**: card "Completamento corso" in cima al riepilogo di course_detail_screen — % ore confermate (cappate) su totale piano, barra + "X / Y ore confermate".
8. **Onboarding qualifiche istruttore (AMC, da ANNESSO MTOE-P-3-1.docx)**:
   - `amcRules` in reference.json (corsi-data commit 86524a6): 28 qualifiche `{id,label,group}` + mappe theory (210 codici) / practice (69 codici) → lista qualifiche ammesse. Estratto dal docx con correzione font-trick: codici resi in Times New Roman col valore "3.2" sono in realtà "3.1" (sostituzione substring 3.2→3.1, vale anche per 13.2x, 53.2); codici Calibri letterali. Griglie amc.json verificate = docx, zero correzioni necessarie.
   - App: `AmcQualification` (reference_models), `AppUser.qualifications` (List<String>?, null = mai compilate), `ReferenceService.amcQualifications()/teachableSubmodules()/amcRuleCodes()`, `GhDbService.saveAmc`, nuovo `AmcService.applyQualifications(userId, quals)` — aggiunge/rimuove l'istruttore SOLO sui codici coperti dalle regole, le aggiunte manuali su altri codici restano intatte.
   - users_tab: se ruolo = Istruttore il dialog mostra "Qualifiche istruttore (AMC)" — chip raggruppati (Laurea, B1.1, B1.2, B1.3, B1.4, B2, Altro) + conteggio live sottomoduli teoria/pratica; al salvataggio aggiorna `qualifications` e applica le griglie. Guard per istruttori storici: se `qualifications == null` e chips non toccati, le griglie NON vengono toccate.
9. **Archiviazione → eliminazione frequentatori (courses_tab)**: dopo l'archiviazione (PDF già scaricato) vengono eliminati gli account dei frequentatori del corso, esclusi quelli iscritti ad altri corsi non archiviati. `UserService.deleteUsers` (bulk, 1 sola PUT). Avviso nel dialog di conferma + snackbar con conteggio.
10. **% completamento dir = admin (overview_tab)**: header e "Ore svolte" del direttore ora usano la stessa formula dell'admin — ore confermate cappate al monte ore di ogni modulo, denominatore = Σ totalHours dei moduli (prima: somma non cappata su totalTheory+totalPractical → % diverse).
11. **_addLesson: cap a livello modulo (schedule_tab)**: i moduli il cui totale ore pianificate (confermate o no) ha raggiunto il monte ore NON compaiono più nel dialog manuale — stesso criterio di skip del generatore (che resta invariato). Prima i sottomoduli 0/0 tenevano il modulo selezionabile all'infinito.
12. **Recupero con suggerimenti (schedule_tab `_addRecovery`)**: il dialog calcola via `computePerModuleStats` le ore di assenza non recuperate per frequentatore/modulo; preseleziona il modulo con più ore da recuperare e i relativi frequentatori, badge "Xh" kWarning nel dropdown moduli, chip frequentatori con "· Xh" e bordo kWarning, ri-suggerisce al cambio modulo. Tutto resta modificabile a mano.
13. **Currency da lezioni confermate (grade_service)**: `getTeachingHoursRollingYear` = `getConfirmedLessonHoursRollingYear` (1h per lezione a calendario con confirmed=true, time_slot>0, ultimi 365gg) + `getManualTeachingHoursRollingYear` (updates.json). Nuovo `getConfirmedLessonHoursByCourse`. Si aggiornano automaticamente: GO/NO GO in currency_tab, badge istruttori in schedule_tab, my_hours_screen. In my_hours_screen: riga dettaglio "Xh da lezioni confermate · Yh da registrazioni manuali" + sezione "Lezioni confermate per corso"; in currency_tab `_teachingByYear` (istogramma per anno) include anche le lezioni confermate.
14. **Chip "Accertamento" senza a-capo**: width 86→92 + FittedBox(scaleDown, maxLines 1) nei dialog voti di grades_tab (director) e course_detail_screen (admin); il chip attendee era già auto-dimensionato.
15. **Recuperi: suggeriti solo oltre il 10% (attendance_service + `_addRecovery`)**: nuovo `attendeesOverRecoveryLimit(courseId, attendeeIds, totalHours)` — in lista chi ha (assenze − recuperi) > 10% delle ore confermate del corso; il dialog recupero suggerisce SOLO questi frequentatori. `courseHasAttendeesInRecovery` rifattorizzato su di esso. `saveAttendance` ora preserva la giustificazione se lo stato presente/assente non cambia.
16. **Appello nel dialog di validazione ora (`_editLessonInstructor`)**: FilterChip "Assenti in quest'ora" per frequentatore, prepopolati dai record esistenti; "Valida ora" salva sempre l'appello, "Salva" solo se modificato. Il direttore inserisce le assenze per ogni ora da validare.
17. **Generatore: fix contatori (schedule_service)**: doneT/doneP contano solo le lezioni che sopravvivono alla rigenerazione (confermate + manuali, via `keptIds`) — prima contava anche le auto non confermate che poi cancellava (ore perse silenziosamente). Rimossi clamp di modulo e module-skip: ogni sottomodulo arriva al SUO monte ore T/P → ultima ora sempre X/X (es. 9/9). ID univoci `gen_{runId}_{n}`. Simulazione Python su BTC3: 753h generate, zero sottomoduli sotto piano, +170h nette vs calendario attuale. **Il direttore deve rigenerare il calendario per sanare i contatori.** `_addLesson` allineato allo stesso criterio di chiusura modulo.
18. **Registrazione dal login (login_screen)**: link "Non hai un account? Registrati" → dialog Nome/Cognome/Username/Password + ruolo (Frequentatore/Istruttore), username check case-insensitive, `UserService.createUser`, auto-login dopo la creazione.
19. **Verifica AMC integrale vs annesso (chiusa)**: estrazione completa T2/T3 dal docx con font-trick e diff vs amcRules: teoria 210/210 e pratica 69/69 IDENTICI — zero correzioni a reference.json/amc.json. Ardia/Principe (ing. elettronici) su 11A.5 teoria LEGITTIMI: l'annesso marca Elettronica+B2 su 11A.5. NOTA: i NOMI 11A.* in reference.json sono probabilmente disallineati — il pattern qualifiche dell'annesso segue la numerazione EASA (11A.5 = Instruments/Avionic systems, 11A.11 = Hydraulic power; entrambi i documenti saltano 11A.17), mentre in app 11A.5 = "Hydraulic power". Codici e ore invariati; per riallineare i nomi serve il programma corso ufficiale.

### Sessione precedente (2026-06-11)
1. **`ScheduleService.normalizeSubCode` (statico)**: normalizzazione unica dei codici sottomodulo — toglie suffisso pratica 'P'/'p' minuscola (bug: schedules.json ha codici tipo '12.2p') e collassa codici a 3 componenti ('12.7.1'→'12.7'). Usato in: generatore, lookup AMC, `_lessonCell`, `my_schedule_screen`, `attendee_attendance_screen` (le vecchie normCode locali gestivano solo 'P' maiuscola → contatori sdoppiati tipo 67/50).
2. **Cap ore al piano ufficiale**: tutti i contatori X/Y (schedule_tab `_lessonCell` con marker "(rec.)", my_schedule_screen, attendee_attendance_screen, overview_tab header % e righe modulo) non superano mai il monte ore del programma — le ore extra sono recuperi.
3. **Performance salvataggi — `GhDbService` write queue**: `saveSchedules/Records/Grades/Updates` ora aggiornano la cache in modo ottimistico e accodano la PUT in background con coalescing per file (N salvataggi rapidi → 1-2 PUT). `pendingSaves`/`saveError` (ValueNotifier statici) + spinner/icona errore accanto al refresh in schedule_tab. `reloadAll()` fa `flushPending()` prima di `init()`. 409 → `_refreshSha` via directory listing (non clobbera la cache ottimistica). users/courses/reference/amc restano sincroni.
4. **Suggerimento istruttori qualificati**: `qualifiedInstructorIds(subCode, type)` su griglie AMC theoryGrid/practiceGrid; dropdown istruttore in `_addLesson` e `_editLessonInstructor` filtrato per materia+tipo, ordinato GO prima (badge verde GO / rosso NO GO, criterio identico a currency_tab: override || (6h ins. + 35h agg. + DAA valida)). Fallback a tutti se griglia vuota.
5. **Validazione del direttore**: pulsante "Valida ora" in `_editLessonInstructor` (conferma la singola ora al posto dell'istruttore, confirmed_by = direttore) + `confirmLessons` bulk in ScheduleService + pulsante "Valida N" nell'intestazione di ogni giorno del calendario (conferma tutte le ore non confermate con istruttore assegnato del giorno).
6. **"Salva e continua"** in `_addLesson`: salva la lezione e riapre il dialog sullo slot libero successivo (`_nextFreeSlot`: salta weekend, festività escluse, slot occupati, ven >3) con stesso modulo/sottomodulo/tipo/istruttore preimpostati.
7. **Percentuali presenze/assenze ovunque**: "Pres. X% · Ass. Y%" (pres = (confirmed−absent)/confirmed, ass = absent/confirmed) in attendance_tab (card frequentatore + righe modulo), course_detail_screen (presenze admin), attendee_attendance_screen (stat "Assenza" nel riepilogo + righe modulo).

### TODO pendenti
- Il direttore BTC3 deve rigenerare il calendario (pulsante genera) per sanare i contatori: ultima ora X/X, ~170h nette mancanti ri-pianificate. (TODO operativo lato direttore, non di sviluppo)
- Nomi sottomoduli 11A in reference.json da verificare col programma corso ufficiale (probabile shift: numerazione EASA vs nomi attuali, vedi punto 19 sessione 12-storica).
- **Da segnalare all'utente**: le 2 righe 6.6/Palmieri Biagio aggiunte in `Controlloistruttori.xlsx` (foglio `3btc`) sono datate 08/10/2026 — quasi certamente un errore di digitazione (tutte le altre righe 6.6 sono 2025). Non bloccante: i conti tornano comunque (6.6 = 18/18 sia in Excel che nell'app), solo la data è anomala nel registro Excel.
- **Crediting ore manuale, bloccato da PII (2 casi in coda)** — richiede l'utente stesso: admin → tab Currency → cerca istruttore → "Aggiorna ore" (unico punto che decifra nome/cognome legittimamente):
  - Minissi 14h teaching (M9, Human Factors) + Mirto 12h teaching (M10, Aviation Legislation), corso "2° M9, 3° M10 B1/B2" 11-22/11/2024 (sessione 26).
  - Niespolo 28h teaching (M10) + Signore 22h teaching (M9), corso Cat.C MTOE-F-2-4 12/01–13/02/2026 (sessione 28, task #80).

### Note importanti
- Se RASPATA o altri sembrano ancora rossi: è cache stale → fare refresh nell'app (pull-to-refresh)
- La cache si aggiorna SOLO con `reloadDb()`. Dati importati via Python non sono visibili finché non si ricarica.
- BTC2 ha tutti i dati corretti nel DB (0 assenze nette per Montini/RASPATA), solo problema di cache.
