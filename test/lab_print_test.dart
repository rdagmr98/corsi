import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:corsi/models/course_models.dart';
import 'package:corsi/models/lab_models.dart';
import 'package:corsi/models/reference_models.dart';
import 'package:corsi/screens/shared/lab_widgets.dart';
import 'package:corsi/services/lab_service.dart';
import 'package:corsi/services/pdf_export_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stampe PDF della sezione Laboratorio con dati inventati.
/// Con LAB_PDF_DIR impostata salva i tre PDF facsimili in quella cartella.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 12, 5);

  const items = <LabItem>[
    LabItem(
      id: 'it-chiave',
      nome: 'Chiave dinamometrica 5-25 Nm',
      categoria: LabCategory.strumento,
      unita: 'pz',
      giacenza: 2,
      ubicazione: 'Armadio strumenti A2',
    ),
    LabItem(
      id: 'it-pinza',
      nome: 'Pinza frenafili reversibile',
      categoria: LabCategory.attrezzo,
      unita: 'pz',
      giacenza: 5,
      ubicazione: 'Banco attrezzatura 1',
    ),
    LabItem(
      id: 'it-filo',
      nome: 'Filo inox per frenatura 0,8 mm',
      categoria: LabCategory.consumabile,
      unita: 'm',
      giacenza: 12,
      ubicazione: 'Cassetto consumabili C4',
    ),
    LabItem(
      id: 'it-rivetti',
      nome: 'Rivetti aeronautici MS20470AD4-5',
      categoria: LabCategory.consumabile,
      unita: 'pz',
      giacenza: 200,
      ubicazione: 'Scaffale minuteria B1',
    ),
    LabItem(
      id: 'it-mockup',
      nome: 'Pannello didattico trasmissione e bulloneria',
      categoria: LabCategory.componente,
      unita: 'pz',
      giacenza: 2,
      ubicazione: 'Area mockup Hangar 2',
    ),
  ];

  final itemsMap = {for (final it in items) it.id: it};

  const courseType = CourseTypeInfo(
    id: 'b1',
    code: 'TB1',
    name: 'Corso Basico B1.3',
    category: 'B1',
    maxAttendees: 28,
    schedule: ScheduleTemplate(
      mondayThursday: [],
      friday: [],
      hoursPerWeek: 27,
    ),
    modules: [
      ModuleInfo(
        number: 7,
        name: 'Pratiche di manutenzione',
        theoryHours: 10,
        practicalHours: 10,
        submodules: [
          SubmoduleInfo(
            code: '7.8',
            name: 'Rivettatura e giunzioni strutturali',
            theoryHours: 4,
            practicalHours: 6,
            practicalTasks: [
              PracticalTask(
                id: 101,
                programTaskId: 1,
                name: 'Rivettatura lamiera in lega leggera',
                plannedHours: 3,
              ),
              PracticalTask(
                id: 102,
                programTaskId: 2,
                name: 'Rimozione rivetti e controllo fori',
                plannedHours: 2.5,
              ),
            ],
          ),
        ],
      ),
      ModuleInfo(
        number: 11,
        label: '11A',
        name: 'Impianti e strutture elicottero',
        theoryHours: 8,
        practicalHours: 6,
        submodules: [
          SubmoduleInfo(
            code: '11A.5.1',
            name: 'Frenatura e serraggio organi meccanici',
            theoryHours: 3,
            practicalHours: 4,
            practicalTasks: [
              PracticalTask(
                id: 103,
                programTaskId: 3,
                name: 'Serraggio a coppia e frenatura con filo di sicurezza',
                plannedHours: 4,
              ),
            ],
          ),
        ],
      ),
    ],
  );

  final piani = <String, LabPlan>{
    '101': const LabPlan(
      obiettivo:
          'Eseguire tracciatura, foratura, svasatura e posa di rivetti pieni secondo le tolleranze previste.',
      sicurezza:
          'È obbligatorio indossare occhiali protettivi, guanti antitaglio e cuffie antirumore durante le attività di foratura e ribattitura. Verificare integrità dei tubi aria compressa prima dell’uso.',
      perPostazione: 2,
      passi: [
        'Verificare la presenza dei dispositivi di protezione individuale e controllare la pressione della linea pneumatica (6 bar).',
        'Tracciare l’interasse e la distanza dal bordo sul provino in lega di alluminio secondo lo schema della pubblicazione tecnica del sistema, verificando che non vi siano bave o cricche.',
        'Eseguire la preforatura e la foratura finale a diametro nominale mantenendo la perpendicolarità del trapano rispetto alla superficie di lavoro.',
        'Posizionare i rivetti, eseguire la ribattitura con battirivetti e blocchetto di riscontro e misurare altezza e diametro della testa ribattuta con apposito calibro.',
        'Ripristinare la postazione di lavoro e registrare l’esito dell’esercitazione.',
      ],
      materiali: [
        LabMaterial(
            item: 'it-pinza', qta: 1, per: LabMaterial.perPostazione),
        LabMaterial(
            item: 'it-chiave', qta: 1, per: LabMaterial.perPostazione),
        LabMaterial(
            item: 'it-rivetti', qta: 12, per: LabMaterial.perFrequentatore),
        LabMaterial(
            item: 'it-mockup', qta: 1, per: LabMaterial.perPostazione),
      ],
      rev: 2,
      agg: '2026-12-01',
      bozza: false,
    ),
    '103': const LabPlan(
      obiettivo:
          'Eseguire serraggio controllato a coppia e frenatura doppia a filo inox.',
      sicurezza:
          'Attenzione ai terminali appuntiti del filo metallico per frenatura: indossare occhiali di protezione e smaltire gli spezzoni nell’apposito contenitore.',
      perPostazione: 2,
      passi: [
        'Impostare la coppia prescritta sulla chiave dinamometrica e verificare l’azzeramento a fine prova.',
        'Eseguire la frenatura doppia sui dadi forati assicurando la corretta direzione di trazione del filo.',
      ],
      materiali: [
        LabMaterial(
            item: 'it-pinza', qta: 1, per: LabMaterial.perPostazione),
        LabMaterial(
            item: 'it-chiave', qta: 1, per: LabMaterial.perPostazione),
        LabMaterial(
            item: 'it-filo', qta: 2.5, per: LabMaterial.perFrequentatore),
        LabMaterial(
            item: 'it-mockup', qta: 1, per: LabMaterial.perPostazione),
      ],
      rev: 1,
      agg: '2026-12-04',
      bozza: true,
    ),
    // Task 102 intenzionalmente privo di piano ("piano non redatto").
  };

  test('costruzione codice Data Module S1000D (DMC)', () {
    final tasks = LabService.tasksForCourseType(courseType);
    expect(tasks.length, 3);
    expect(
      LabService.dataModuleCode(tasks[0], rev: 2),
      'DMC-SMAM-TB1-7-8-T01-02',
    );
    expect(
      LabService.dataModuleCode(tasks[2], rev: 1),
      'DMC-SMAM-TB1-11A-5-1-T03-01',
    );
  });

  test('genera i tre PDF di laboratorio (DM singolo, manuale e fabbisogno completo)',
      () async {
    final tasks = LabService.tasksForCourseType(courseType);
    final singleRef = tasks.first;

    // 1) Data module singolo (approvato) + verifica anche su bozza vuota
    final singleBytes = await PdfExportService.labPlanPdf(
      taskRef: singleRef,
      plan: piani['101']!,
      itemsMap: itemsMap,
    );
    expect(String.fromCharCodes(singleBytes.take(5)), '%PDF-');
    expect(singleBytes.length, greaterThan(1500));

    final draftBytes = await PdfExportService.labPlanPdf(
      taskRef: tasks[2],
      plan: const LabPlan(bozza: true),
      itemsMap: itemsMap,
    );
    expect(String.fromCharCodes(draftBytes.take(5)), '%PDF-');
    expect(draftBytes.length, greaterThan(1000));

    // Data module multipagina (tanti materiali e tanti passi: >30 materiali, 25 passi,
    // con una categoria che da sola supera una pagina per verificare il taglio tabella)
    final manyItems = <LabItem>[
      for (var i = 1; i <= 34; i++)
        LabItem(
          id: 'it-many-$i',
          nome: 'Attrezzatura o materiale di prova n. $i con descrizione tecnica estesa per verifica salto pagina',
          categoria: i <= 30
              ? LabCategory.attrezzo
              : (i <= 32 ? LabCategory.consumabile : LabCategory.componente),
          unita: i <= 30 ? 'pz' : 'm',
          giacenza: i.isEven ? 2 : 0,
          ubicazione: 'Scaffale $i',
        ),
    ];
    final manyItemsMap = {
      ...itemsMap,
      for (final it in manyItems) it.id: it,
    };
    final longPlan = LabPlan(
      obiettivo: piani['101']!.obiettivo,
      sicurezza: piani['101']!.sicurezza,
      perPostazione: 2,
      passi: [
        for (var i = 1; i <= 25; i++)
          'Passo $i: eseguire controllo visivo, dimensionale e funzionale del componente secondo la pubblicazione tecnica del sistema verificando assenza di cricche, giochi anomali o corrosione.',
      ],
      materiali: [
        for (final it in manyItems)
          LabMaterial(
            item: it.id,
            qta: 2,
            per: it.categoria.isConsumable
                ? LabMaterial.perFrequentatore
                : LabMaterial.perPostazione,
          ),
      ],
      rev: 3,
      agg: '2026-12-05',
      bozza: false,
    );
    final longPlanBytes = await PdfExportService.labPlanPdf(
      taskRef: singleRef,
      plan: longPlan,
      itemsMap: manyItemsMap,
    );
    expect(String.fromCharCodes(longPlanBytes.take(5)), '%PDF-');
    expect(longPlanBytes.length, greaterThan(singleBytes.length));

    // 2) Manuale con 2 piani (1 approvato + 1 bozza) e 1 task senza piano
    final manualWithDraftsBytes = await PdfExportService.labManualPdf(
      courseType: courseType,
      piani: piani,
      itemsMap: itemsMap,
      includeDrafts: true,
      date: now,
    );
    expect(String.fromCharCodes(manualWithDraftsBytes.take(5)), '%PDF-');
    expect(manualWithDraftsBytes.length, greaterThan(2500));

    final manualApprovedOnlyBytes = await PdfExportService.labManualPdf(
      courseType: courseType,
      piani: piani,
      itemsMap: itemsMap,
      includeDrafts: false,
      date: now,
    );
    expect(String.fromCharCodes(manualApprovedOnlyBytes.take(5)), '%PDF-');
    expect(
      manualWithDraftsBytes.length,
      greaterThan(manualApprovedOnlyBytes.length),
    );

    // 3) Fabbisogno completo di un corso tramite LabService.computeCourseNeed
    final course = Course(
      id: 'c-lab-1',
      courseTypeId: 'b1',
      title: '10° Corso BTC - Prova Lab',
      startDate: DateTime(2026, 11, 2),
      endDate: DateTime(2027, 6, 30),
      status: 'active',
      attendeeIds: [for (var i = 1; i <= 8; i++) 'att-$i'],
      createdBy: 'tm1',
      createdAt: now,
      updatedAt: now,
    );
    final need = LabService.computeCourseNeed(
      course: course,
      courseType: courseType,
      items: items,
      piani: piani,
    );
    expect(need.plannedTasksCount, 2);
    expect(need.totalTasksCount, 3);
    expect(need.draftPlansCount, 1);
    expect(need.missingPlanTasks.length, 1);

    final needsReportBytes = await PdfExportService.labNeedsReportPdf(
      need,
      notes:
          'Richiesta allegata al riesame di direzione del IV trimestre.\n'
          'Le quantità mancanti di filo inox e pannelli didattici sono necessarie prima dell’avvio della fase pratica.',
      date: now,
    );
    expect(String.fromCharCodes(needsReportBytes.take(5)), '%PDF-');
    expect(needsReportBytes.length, greaterThan(2000));

    // Fabbisogno e approvvigionamento lato direttore (includeDrafts: false, senza colonna Ubicazione)
    final directorNeed = LabService.computeCourseNeed(
      course: course,
      courseType: courseType,
      items: items,
      piani: piani,
      includeDrafts: false,
    );
    expect(directorNeed.plannedTasksCount, 1);
    expect(directorNeed.draftPlansCount, 0);
    final directorReportBytes = await PdfExportService.labNeedsReportPdf(
      directorNeed,
      date: now,
    );
    expect(String.fromCharCodes(directorReportBytes.take(5)), '%PDF-');
    expect(directorReportBytes.length, greaterThan(2000));
    final procurementBytes = await PdfExportService.labProcurementPdf(
      directorNeed,
      date: now,
    );
    expect(String.fromCharCodes(procurementBytes.take(5)), '%PDF-');
    expect(procurementBytes.length, greaterThan(1000));

    final longNeed = LabService.computeCourseNeed(
      course: course,
      courseType: courseType,
      items: [...items, ...manyItems],
      piani: {
        ...piani,
        '101': longPlan,
      },
    );
    final longNeedsReportBytes = await PdfExportService.labNeedsReportPdf(
      longNeed,
      notes: [
        for (var i = 1; i <= 12; i++)
          'Nota $i: verifica dotazioni di laboratorio per le attività pratiche del corso con dettaglio puntuale per ogni articolo mancante.',
      ].join('\n'),
      date: now,
    );
    expect(String.fromCharCodes(longNeedsReportBytes.take(5)), '%PDF-');

    final outDir = Platform.environment['LAB_PDF_DIR'];
    if (outDir != null && outDir.trim().isNotEmpty) {
      Directory(outDir).createSync(recursive: true);
      File('$outDir/data_module_singolo.pdf').writeAsBytesSync(singleBytes);
      File('$outDir/data_module_lungo.pdf').writeAsBytesSync(longPlanBytes);
      File('$outDir/manuale_piani_lab.pdf')
          .writeAsBytesSync(manualWithDraftsBytes);
      File('$outDir/fabbisogno_completo.pdf')
          .writeAsBytesSync(needsReportBytes);
      File('$outDir/fabbisogno_lungo.pdf')
          .writeAsBytesSync(longNeedsReportBytes);
    }
  });

  test('genera PDF inventario fisico con colonne vuote, categorie e firme',
      () async {
    String extractPdfText(List<int> pdfBytes) {
      final raw = latin1.decode(pdfBytes);
      final buf = StringBuffer(raw);
      final streamRe = RegExp(r'stream\r?\n([\s\S]*?)\r?\nendstream');
      for (final m in streamRe.allMatches(raw)) {
        final chunk = latin1.encode(m.group(1)!);
        try {
          buf.write(latin1.decode(const ZLibDecoder().decodeBytes(chunk)));
        } catch (_) {}
      }
      return buf.toString();
    }

    final invBytes = await PdfExportService.labInventoryPdf(
      items,
      date: now,
    );
    expect(String.fromCharCodes(invBytes.take(5)), '%PDF-');
    expect(invBytes.length, greaterThan(1500));

    final invText = extractPdfText(invBytes);
    expect(invText, contains('Inventario'));
    expect(invText, contains('fisico'));
    expect(invText, contains('Giacenza'));
    expect(invText, contains('sistema'));
    expect(invText, contains('Contata'));
    expect(invText, contains('Differenza'));
    expect(invText, contains('Training'));
    expect(invText, contains('Manager'));
    expect(invText, contains('dinamometrica'));

    // Inventario vuoto non deve fallire
    final emptyBytes = await PdfExportService.labInventoryPdf(
      const [],
      date: now,
    );
    expect(String.fromCharCodes(emptyBytes.take(5)), '%PDF-');
    expect(emptyBytes.length, greaterThan(1000));

    // Inventario lungo su più pagine e più categorie
    final manyItems = <LabItem>[
      ...items,
      for (var i = 1; i <= 48; i++)
        LabItem(
          id: 'inv-many-$i',
          nome: 'Materiale inventario n. $i con descrizione tecnica estesa',
          categoria: i <= 32
              ? LabCategory.attrezzo
              : (i <= 40 ? LabCategory.strumento : LabCategory.consumabile),
          unita: 'pz',
          giacenza: i * 1.5,
        ),
    ];
    final longInvBytes = await PdfExportService.labInventoryPdf(
      manyItems,
      date: now,
    );
    expect(String.fromCharCodes(longInvBytes.take(5)), '%PDF-');
    expect(longInvBytes.length, greaterThan(invBytes.length));

    final outDir = Platform.environment['LAB_PDF_DIR'];
    if (outDir != null && outDir.trim().isNotEmpty) {
      Directory(outDir).createSync(recursive: true);
      File('$outDir/inventario_laboratorio.pdf')
          .writeAsBytesSync(longInvBytes);
    }
  });

  testWidgets('dialog stampa manuale e note fabbisogno funzionano senza overflow',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    bool? manualChoice;
    String? notesResult;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Column(
              children: [
                ElevatedButton(
                  onPressed: () async {
                    manualChoice = await showLabManualPrintDialog(
                      ctx,
                      courseType: courseType,
                      piani: piani,
                    );
                  },
                  child: const Text('Apri manuale'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    notesResult = await showLabNeedsNotesDialog(
                      ctx,
                      courseTitle: 'Corso Test',
                    );
                  },
                  child: const Text('Apri note'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Apri manuale'));
    await tester.pumpAndSettle();
    expect(find.text('Solo approvati'), findsOneWidget);
    expect(find.text('Anche bozze'), findsOneWidget);
    await tester.tap(find.text('Anche bozze'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stampa PDF'));
    await tester.pumpAndSettle();
    expect(manualChoice, isTrue);

    await tester.tap(find.text('Apri note'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Nota di prova per acquisto');
    await tester.tap(find.text('Stampa PDF'));
    await tester.pumpAndSettle();
    expect(notesResult, 'Nota di prova per acquisto');
  });

  test('registro MTOE-QU-02 con centinaia di PDF e piani su più pagine', () async {
    final rows = [
      for (var i = 0; i < 400; i++) ['TB1', '$i.1 Sottomodulo', '0', '03/12/2026', 'a' * 64],
    ];
    final plans = [
      for (var i = 0; i < 323; i++)
        ['DMC-SMAM-TB1-7-8-T${i % 99}-00', 'Task $i - Nome', '0', '05/12/2026', 'Bozza'],
    ];
    final bytes = await PdfExportService.materialRegisterPdf(rows, who: 'TM', planRows: plans);
    expect(bytes.length, greaterThan(1000));
  });
}
