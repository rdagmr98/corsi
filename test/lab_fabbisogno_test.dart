import 'package:corsi/models/course_models.dart';
import 'package:corsi/models/lab_models.dart';
import 'package:corsi/models/reference_models.dart';
import 'package:corsi/models/schedule_models.dart';
import 'package:corsi/models/user_models.dart';
import 'package:corsi/screens/instructor/instructor_lab_screen.dart';
import 'package:corsi/screens/shared/lab_tab.dart';
import 'package:corsi/screens/shared/lab_widgets.dart';
import 'package:corsi/services/gh_db_service.dart';
import 'package:corsi/services/lab_service.dart';
import 'package:corsi/services/pdf_export_service.dart';
import 'package:corsi/theme.dart';
import 'package:corsi/widgets/lesson_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 12, 5);

  Course makeCourse(int attendeesCount) => Course(
        id: 'c1',
        courseTypeId: 'b1',
        title: 'Corso Prova Lab',
        status: 'active',
        attendeeIds: [for (var i = 1; i <= attendeesCount; i++) 'u$i'],
        createdBy: 'tm',
        createdAt: now,
        updatedAt: now,
      );

  CourseTypeInfo makeCourseType() => const CourseTypeInfo(
        id: 'b1',
        code: 'TB1',
        name: 'Corso B1',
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
            name: 'Maintenance Practices',
            theoryHours: 10,
            practicalHours: 10,
            submodules: [
              SubmoduleInfo(
                code: '7.8',
                name: 'Riveting',
                theoryHours: 4,
                practicalHours: 6,
                practicalTasks: [
                  PracticalTask(
                    id: 101,
                    programTaskId: 1,
                    name: 'Rivettatura lamiera',
                    plannedHours: 3,
                  ),
                  PracticalTask(
                    id: 102,
                    programTaskId: 2,
                    name: 'Rimozione rivetti',
                    plannedHours: 3,
                  ),
                ],
              ),
              SubmoduleInfo(
                code: '7.18',
                name: 'Assembly',
                theoryHours: 2,
                practicalHours: 4,
                practicalTasks: [
                  PracticalTask(
                    id: 103,
                    programTaskId: 3,
                    name: 'Frenatura dadi',
                    plannedHours: 2,
                  ),
                  PracticalTask(
                    id: 104,
                    programTaskId: 4,
                    name: 'Controllo senza piano',
                    plannedHours: 2,
                  ),
                ],
              ),
            ],
          ),
        ],
      );

  test('arrotondamento postazioni con perPostazione minimo 1', () {
    expect(LabService.computeStations(0, 2), 0);
    expect(LabService.computeStations(1, 2), 1);
    expect(LabService.computeStations(2, 2), 1);
    expect(LabService.computeStations(7, 2), 4);
    expect(LabService.computeStations(7, 3), 3);
    // perPostazione <= 0 viene trattato come minimo 1
    expect(LabService.computeStations(7, 0), 7);
    expect(LabService.computeStations(5, -2), 5);
  });

  test('classe oltre 15: gruppi alternati sulle stesse postazioni', () {
    const items = [
      LabItem(id: 'riv', nome: 'Rivetti', categoria: LabCategory.consumabile, unita: 'pz', giacenza: 0),
      LabItem(id: 'pinza', nome: 'Pinza', categoria: LabCategory.attrezzo, unita: 'pz', giacenza: 0),
      LabItem(id: 'esd', nome: 'Braccialetto ESD', categoria: LabCategory.attrezzo, unita: 'pz', giacenza: 0),
    ];
    final piani = <String, LabPlan>{
      '101': const LabPlan(perPostazione: 3, bozza: false, materiali: [
        LabMaterial(item: 'riv', qta: 10, per: LabMaterial.perFrequentatore),
        LabMaterial(item: 'riv', qta: 4, per: LabMaterial.perPostazione),
        LabMaterial(item: 'pinza', qta: 1, per: LabMaterial.perPostazione),
        LabMaterial(item: 'esd', qta: 1, per: LabMaterial.perFrequentatore),
      ]),
    };
    final need = LabService.computeCourseNeed(
      course: makeCourse(28),
      courseType: makeCourseType(),
      items: items,
      piani: piani,
    );
    final byId = {for (final r in need.items) r.item.id: r.fabbisogno};
    // gruppo da 15 -> 5 postazioni; 2 gruppi si alternano
    expect(byId['pinza'], 5);
    expect(byId['esd'], 15);
    // consumabili: 10 x 28 frequentatori + 4 x 5 postazioni x 2 gruppi
    expect(byId['riv'], 280 + 40);
  });

  test('somma consumabili, massimo riusabili, mancanze e copertura piani', () {
    // 7 frequentatori
    final course = makeCourse(7);
    final courseType = makeCourseType();

    const rivetti = LabItem(
      id: 'it-riv',
      nome: 'Rivetti MS20470',
      categoria: LabCategory.consumabile,
      unita: 'pz',
      giacenza: 30,
      ubicazione: 'Armadio A1',
    );
    const filo = LabItem(
      id: 'it-filo',
      nome: 'Filo per frenatura 0.8mm',
      categoria: LabCategory.consumabile,
      unita: 'm',
      giacenza: 50,
    );
    const pinza = LabItem(
      id: 'it-pinza',
      nome: 'Pinza frenafili',
      categoria: LabCategory.attrezzo,
      unita: 'pz',
      giacenza: 3,
    );
    const calibro = LabItem(
      id: 'it-cal',
      nome: 'Calibro ventesimale',
      categoria: LabCategory.strumento,
      unita: 'pz',
      giacenza: 5,
    );
    const mockup = LabItem(
      id: 'it-mock',
      nome: 'Pannello didattico rivettatura',
      categoria: LabCategory.componente,
      unita: 'pz',
      giacenza: 2,
    );

    final piani = <String, LabPlan>{
      // Task 101: perPostazione=2 -> ceil(7/2)=4 postazioni
      '101': const LabPlan(
        obiettivo: 'Eseguire rivettatura',
        sicurezza: 'Indossare occhiali protettivi',
        perPostazione: 2,
        passi: ['Forare', 'Rivettare'],
        materiali: [
          LabMaterial(item: 'it-riv', qta: 10, per: LabMaterial.perFrequentatore), // 10*7 = 70
          LabMaterial(item: 'it-pinza', qta: 1, per: LabMaterial.perPostazione), // 1*4 = 4
          LabMaterial(item: 'it-cal', qta: 1, per: LabMaterial.perPostazione), // 1*4 = 4
          LabMaterial(item: 'it-mock', qta: 1, per: LabMaterial.perPostazione), // 1*4 = 4
        ],
        bozza: false,
      ),
      // Task 102: perPostazione=3 -> ceil(7/3)=3 postazioni
      '102': const LabPlan(
        perPostazione: 3,
        materiali: [
          LabMaterial(item: 'it-riv', qta: 4, per: LabMaterial.perPostazione), // 4*3 = 12
          LabMaterial(item: 'it-cal', qta: 2, per: LabMaterial.perPostazione), // 2*3 = 6 (picco!)
          LabMaterial(item: 'it-mock', qta: 1, per: LabMaterial.perPostazione), // 1*3 = 3
        ],
        bozza: true,
      ),
      // Task 103: perPostazione=0 -> clamp a 1 -> ceil(7/1)=7 postazioni
      '103': const LabPlan(
        perPostazione: 0,
        materiali: [
          LabMaterial(item: 'it-filo', qta: 1.5, per: LabMaterial.perFrequentatore), // 1.5*7 = 10.5
          LabMaterial(item: 'it-pinza', qta: 1, per: LabMaterial.perPostazione), // 1*7 = 7 (picco!)
        ],
        bozza: false,
      ),
      // Task 104: senza piano
    };

    final need = LabService.computeCourseNeed(
      course: course,
      courseType: courseType,
      items: const [rivetti, filo, pinza, calibro, mockup],
      piani: piani,
    );

    expect(need.attendeeCount, 7);
    expect(need.totalTasksCount, 4);
    expect(need.plannedTasksCount, 3);
    expect(need.draftPlansCount, 1);
    expect(need.missingPlanTasks.map((r) => r.task.id).toList(), [104]);

    final byId = {for (final r in need.items) r.item.id: r};

    // Consumabili = SOMMA su tutti i task
    // Rivetti: 70 (task 101) + 12 (task 102) = 82; giacenza 30 -> mancanza 52
    expect(byId['it-riv']!.fabbisogno, 82);
    expect(byId['it-riv']!.mancanza, 52);
    expect(byId['it-riv']!.usages.length, 2);

    // Filo: 10.5; giacenza 50 -> mancanza 0
    expect(byId['it-filo']!.fabbisogno, 10.5);
    expect(byId['it-filo']!.mancanza, 0);

    // Riusabili = MASSIMO su tutti i task
    // Attrezzo (pinza): max(4, 7) = 7; giacenza 3 -> mancanza 4
    expect(byId['it-pinza']!.fabbisogno, 7);
    expect(byId['it-pinza']!.mancanza, 4);
    expect(byId['it-pinza']!.usages.length, 2);

    // Strumento (calibro): max(4, 6) = 6; giacenza 5 -> mancanza 1
    expect(byId['it-cal']!.fabbisogno, 6);
    expect(byId['it-cal']!.mancanza, 1);

    // Componente (mockup): max(4, 3) = 4; giacenza 2 -> mancanza 2
    expect(byId['it-mock']!.fabbisogno, 4);
    expect(byId['it-mock']!.mancanza, 2);

    // I mancanti devono stare in cima
    expect(need.missingItemsCount, 4);
    expect(need.items.take(4).every((r) => r.isMissing), isTrue);
    expect(need.items.last.item.id, 'it-filo');
  });

  test('PDF richiesta approvvigionamento valido', () async {
    final need = LabService.computeCourseNeed(
      course: makeCourse(6),
      courseType: makeCourseType(),
      items: const [
        LabItem(
          id: 'r1',
          nome: 'Coppiglie inox',
          categoria: LabCategory.consumabile,
          unita: 'pz',
          giacenza: 5,
          ubicazione: 'Cassetto 2',
        ),
      ],
      piani: const {
        '101': LabPlan(
          perPostazione: 2,
          materiali: [
            LabMaterial(item: 'r1', qta: 3, per: LabMaterial.perFrequentatore),
          ],
          bozza: false,
        ),
      },
    );
    final bytes = await PdfExportService.labProcurementPdf(
      need,
      date: DateTime(2026, 12, 5),
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(1000));
  });

  test('serializzazione modelli, normalizeLaboratorio e mergeBackup laboratorio.json', () {
    final item = LabItem.fromJson(const {
      'id': 'id-1',
      'nome': 'Chiave dinamometrica 5-25 Nm',
      'categoria': 'strumento',
      'unita': 'pz',
      'giacenza': 2,
      'ubicazione': 'Lab. meccanico, armadio 3',
      'note': 'Tarata 2026',
      'campoExtra': 'conservato',
    });

    final item2 = LabItem.fromJson(item.toJson());
    expect(item2.id, item.id);
    expect(item2.categoria, LabCategory.strumento);
    expect(item2.giacenza, 2);
    expect(item2.toJson()['campoExtra'], 'conservato');

    const mov1 = <String, dynamic>{
      'id': 'm-1',
      'data': '2026-12-05',
      'item': 'id-1',
      'qta': 5,
      'causale': 'carico',
      'corso': 'c1',
      'note': 'DDT 12',
      'by': 'tm1',
    };

    final norm = GhDbService.normalizeLaboratorio({
      'items': [item.toJson()],
      'piani': const {},
      'movimenti': [mov1],
      'extraRoot': {'k': 1},
    });
    expect((norm['movimenti'] as List).length, 1);
    expect(norm['extraRoot'], {'k': 1});

    const plan = LabPlan(
      obiettivo: 'Serraggio controllato',
      sicurezza: 'Controllare scatto chiave',
      perPostazione: 2,
      passi: ['Impostare coppia', 'Serrare'],
      materiali: [LabMaterial(item: 'id-1', qta: 1, per: LabMaterial.perPostazione)],
      rev: 3,
      agg: '2026-12-05',
      bozza: false,
    );
    final plan2 = LabPlan.fromJson(plan.toJson());
    expect(plan2.rev, 3);
    expect(plan2.agg, '2026-12-05');
    expect(plan2.bozza, isFalse);
    expect(plan2.materiali.single.item, 'id-1');

    final merged = GhDbService.mergeBackup({
      'laboratorio.json': {
        'items': [item.toJson()],
        'piani': {'101': plan.toJson()},
        'movimenti': [mov1],
        'extraRoot': 'keep',
      },
    }, {
      'laboratorio.json': {
        'items': [
          item.copyWith(nome: 'Diverso').toJson(),
          const LabItem(id: 'id-2', nome: 'Nuovo', categoria: LabCategory.attrezzo).toJson(),
        ],
        'piani': {
          '101': plan.copyWith(rev: 99).toJson(),
          '102': plan.toJson(),
        },
        'movimenti': [
          {...mov1, 'note': 'Altra nota'},
          const {
            'id': 'm-2',
            'data': '2026-12-06',
            'item': 'id-1',
            'qta': -1,
            'causale': 'scarico',
            'by': 'tm1',
          },
        ],
        'otherRoot': 99,
      },
    });
    final outLab = merged['laboratorio.json']!.data as Map<String, dynamic>;
    expect((outLab['items'] as List).length, 2);
    expect(((outLab['items'] as List).first as Map)['nome'], 'Chiave dinamometrica 5-25 Nm');
    expect((outLab['piani'] as Map).keys.toSet(), {'101', '102'});
    expect(((outLab['piani'] as Map)['101'] as Map)['rev'], 3);
    expect((outLab['movimenti'] as List).length, 2);
    expect(((outLab['movimenti'] as List).first as Map)['note'], 'DDT 12');
    expect(((outLab['movimenti'] as List).last as Map)['id'], 'm-2');
    expect(outLab['extraRoot'], 'keep');
    expect(outLab['otherRoot'], 99);
  });

  testWidgets('LessonDescriber mostra link Piano di laboratorio solo con openLabPlan',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final practice = ScheduledLesson(
      id: 'l1',
      courseId: 'c1',
      moduleNumber: 7,
      submoduleCode: '7.8',
      topic: 'Rivettatura',
      type: 'pratica',
      date: now,
      timeSlot: 1,
      taskId: 101,
      createdAt: now,
      updatedAt: now,
    );
    final theory = ScheduledLesson(
      id: 'l2',
      courseId: 'c1',
      moduleNumber: 7,
      submoduleCode: '7.8',
      topic: 'Teoria rivetti',
      type: 'teoria',
      date: now,
      timeSlot: 2,
      createdAt: now,
      updatedAt: now,
    );

    int? openedTaskId;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(
          children: [
            LessonDescriber(
              [practice, theory],
              openLabPlan: (id) => openedTaskId = id,
            ).block([practice], featured: true),
            LessonDescriber(
              [practice, theory],
              openLabPlan: (id) => openedTaskId = id,
            ).block([theory], featured: true),
            LessonDescriber([practice]).block([practice], featured: true),
          ],
        ),
      ),
    ));

    expect(find.text('Piano di laboratorio'), findsOneWidget);
    await tester.tap(find.text('Piano di laboratorio'));
    await tester.pump();
    expect(openedTaskId, 101);
  });

  testWidgets('LabTab desktop e InstructorLabScreen mobile 360px senza errori',
      (tester) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: LabTab())),
    );
    await tester.pump();
    expect(find.text('Piani dei task'), findsOneWidget);
    expect(find.text('Dotazioni'), findsOneWidget);
    expect(find.text('Fabbisogno corso'), findsOneWidget);
    expect(find.text('Sintesi'), findsOneWidget);

    await tester.tap(find.text('Dotazioni'));
    await tester.pumpAndSettle();
    expect(find.text('Nessuna dotazione inserita.'), findsOneWidget);

    await tester.tap(find.text('Fabbisogno corso'));
    await tester.pumpAndSettle();
    expect(find.text('Nessun corso aperto disponibile'), findsOneWidget);

    await tester.tap(find.text('Sintesi'));
    await tester.pumpAndSettle();
    expect(find.text('Consistenza per categoria'), findsOneWidget);
    expect(find.text('Nessun corso attivo o programmato'), findsOneWidget);
    expect(
      find.text('Nessuna carenza nei corsi attivi e programmati'),
      findsOneWidget,
    );
    expect(find.text('Nessun articolo utilizzato nei piani'), findsOneWidget);

    tester.view.physicalSize = const Size(360, 780);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: InstructorLabScreen(instructorId: 'i1')),
      ),
    );
    await tester.pump();
    expect(find.text('Nessun task trovato.'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: InstructorLabTaskScreen(taskId: 999999)),
      ),
    );
    await tester.pump();
    expect(find.text('Task pratico non trovato.'), findsOneWidget);
  });

  test('LabService.savePlan: rev esplicita (anche più bassa) e regola data agg',
      () async {
    final doc = <String, dynamic>{
      'items': <dynamic>[],
      'piani': <String, dynamic>{
        '101': const LabPlan(
          obiettivo: 'Test',
          rev: 3,
          agg: '2025-05-01',
          bozza: true,
        ).toJson(),
      },
    };
    final svc = LabService(editDoc: (edit) async {
      edit(doc);
    });

    final nowDate = DateTime.now();
    final today =
        '${nowDate.year.toString().padLeft(4, '0')}-${nowDate.month.toString().padLeft(2, '0')}-${nowDate.day.toString().padLeft(2, '0')}';

    // Piano nuovo parte da rev 0 e data di oggi.
    final created = await svc.savePlan(
      999,
      const LabPlan(obiettivo: 'Nuovo'),
      newRev: true,
    );
    expect(created.rev, 0);
    expect(created.agg, today);

    // Modifica senza nuova revisione: restano rev 3 e vecchia data.
    final unchanged = await svc.savePlan(
      101,
      const LabPlan(obiettivo: 'Correzione testo'),
      newRev: false,
    );
    expect(unchanged.rev, 3);
    expect(unchanged.agg, '2025-05-01');

    // Rev esplicita uguale alla precedente vince su newRev: true -> data invariata.
    final sameExplicit = await svc.savePlan(
      101,
      const LabPlan(obiettivo: 'Altra correzione'),
      newRev: true,
      rev: 3,
    );
    expect(sameExplicit.rev, 3);
    expect(sameExplicit.agg, '2025-05-01');

    // Rev esplicita più bassa (correzione da 3 a 1): vince su newRev e aggiorna la data.
    final lowered = await svc.savePlan(
      101,
      const LabPlan(obiettivo: 'Riallineamento rev'),
      newRev: false,
      rev: 1,
    );
    expect(lowered.rev, 1);
    expect(lowered.agg, today);
  });

  test('LabService.groupTasksByModule raggruppa per displayCode e unisce omonimi',
      () {
    const tb1 = CourseTypeInfo(
      id: 'b1',
      code: 'TB1',
      name: 'B1',
      category: 'B1',
      maxAttendees: 28,
      schedule: ScheduleTemplate(mondayThursday: [], friday: [], hoursPerWeek: 27),
      modules: [
        ModuleInfo(
          number: 11,
          label: '11A',
          name: 'Impianti',
          theoryHours: 1,
          practicalHours: 1,
          submodules: [
            SubmoduleInfo(
              code: '11A.1',
              name: 'Rotore',
              theoryHours: 0,
              practicalHours: 1,
              practicalTasks: [
                PracticalTask(id: 301, programTaskId: 1, name: 'Controllo pale', plannedHours: 1),
              ],
            ),
          ],
        ),
        ModuleInfo(
          number: 7,
          name: 'Maintenance Practices',
          theoryHours: 1,
          practicalHours: 1,
          submodules: [
            SubmoduleInfo(
              code: '7.18',
              name: 'Assembly',
              theoryHours: 0,
              practicalHours: 1,
              practicalTasks: [
                PracticalTask(id: 102, programTaskId: 2, name: 'Frenatura dadi', plannedHours: 2),
              ],
            ),
            SubmoduleInfo(
              code: '7.8',
              name: 'Riveting',
              theoryHours: 0,
              practicalHours: 1,
              practicalTasks: [
                PracticalTask(id: 101, programTaskId: 1, name: 'Rivettatura lamiera', plannedHours: 3),
              ],
            ),
          ],
        ),
      ],
    );
    const tb2 = CourseTypeInfo(
      id: 'b2',
      code: 'TB2',
      name: 'B2',
      category: 'B2',
      maxAttendees: 28,
      schedule: ScheduleTemplate(mondayThursday: [], friday: [], hoursPerWeek: 27),
      modules: [
        ModuleInfo(
          number: 7,
          name: 'Maintenance Practices',
          theoryHours: 1,
          practicalHours: 1,
          submodules: [
            SubmoduleInfo(
              code: '7.8',
              name: 'Riveting',
              theoryHours: 0,
              practicalHours: 1,
              practicalTasks: [
                PracticalTask(id: 201, programTaskId: 1, name: 'Rivettatura lamiera', plannedHours: 3),
                PracticalTask(id: 202, programTaskId: 2, name: 'Cablaggio avionico', plannedHours: 2),
              ],
            ),
          ],
        ),
      ],
    );

    final grouped = LabService.groupTasksByModule(
      [tb1, tb2],
      const {'101': LabPlan(bozza: false), '201': LabPlan(bozza: true)},
    );

    // Ordine moduli: M7 prima di M11A
    expect([for (final g in grouped) g.$1.displayCode], ['7', '11A']);

    // In M7: 7.8 prima di 7.18; 'Rivettatura lamiera' unito in 1 riga con TB1 e TB2
    final m7 = grouped.first.$2;
    expect(m7.length, 3);
    expect(m7[0].task.name, 'Rivettatura lamiera');
    expect(m7[0].variants.map((v) => v.ref.courseType!.code).toList(), ['TB1', 'TB2']);
    expect(m7[1].task.name, 'Cablaggio avionico');
    expect(m7[1].variants.map((v) => v.ref.courseType!.code).toList(), ['TB2']);
    expect(m7[2].task.name, 'Frenatura dadi');
    expect(m7[2].variants.map((v) => v.ref.courseType!.code).toList(), ['TB1']);
  });

  testWidgets(
      'showLabPlanEditorDialog: campo Revisione sincronizzato con Nuova revisione e piano nuovo da 0',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final ref = LabTaskRef(
      courseType: makeCourseType(),
      module: makeCourseType().modules.first,
      submodule: makeCourseType().modules.first.submodules.first,
      task: makeCourseType().modules.first.submodules.first.practicalTasks.first,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Column(
              children: [
                ElevatedButton(
                  onPressed: () => showLabPlanEditorDialog(
                    ctx,
                    taskRef: ref,
                    initialPlan: const LabPlan(rev: 3, bozza: true),
                  ),
                  child: const Text('Modifica esistente'),
                ),
                ElevatedButton(
                  onPressed: () => showLabPlanEditorDialog(ctx, taskRef: ref),
                  child: const Text('Nuovo piano'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // 1) Piano esistente rev. 3 -> campo parte da 4 (3 + 1)
    await tester.tap(find.text('Modifica esistente'));
    await tester.pumpAndSettle();

    TextField revField() => tester.widgetList<TextField>(find.byType(TextField))
        .firstWhere((f) => f.decoration?.hintText == '0');

    expect(revField().controller!.text, '4');

    // Togli la spunta Nuova revisione -> campo torna a 3
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    expect(revField().controller!.text, '3');

    // Rimetti la spunta -> campo torna a 4
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    expect(revField().controller!.text, '4');

    // Scrivi a mano un valore più basso (1)
    await tester.enterText(
      find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == '0'),
      '1',
    );
    await tester.pump();
    expect(revField().controller!.text, '1');

    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();

    // 2) Piano nuovo -> campo parte da 0, niente checkbox Nuova revisione
    await tester.tap(find.text('Nuovo piano'));
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(revField().controller!.text, '0');
  });

  testWidgets('LabModuleAccordionList: chiusi di default, aperti in ricerca, chip e 360px',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const ct1 = CourseTypeInfo(
      id: 'b1',
      code: 'TB1',
      name: 'B1',
      category: 'B1',
      maxAttendees: 28,
      schedule: ScheduleTemplate(mondayThursday: [], friday: [], hoursPerWeek: 27),
      modules: [
        ModuleInfo(
          number: 7,
          name: 'Maintenance Practices',
          theoryHours: 1,
          practicalHours: 1,
          submodules: [
            SubmoduleInfo(
              code: '7.8',
              name: 'Riveting',
              theoryHours: 0,
              practicalHours: 1,
              practicalTasks: [
                PracticalTask(
                  id: 101,
                  programTaskId: 1,
                  name: 'Rivettatura lamiera in lega leggera con nome lungo per verifica a capo a 360px',
                  plannedHours: 3,
                ),
              ],
            ),
          ],
        ),
      ],
    );
    const ct2 = CourseTypeInfo(
      id: 'b2',
      code: 'TB2',
      name: 'B2',
      category: 'B2',
      maxAttendees: 28,
      schedule: ScheduleTemplate(mondayThursday: [], friday: [], hoursPerWeek: 27),
      modules: [
        ModuleInfo(
          number: 7,
          name: 'Maintenance Practices',
          theoryHours: 1,
          practicalHours: 1,
          submodules: [
            SubmoduleInfo(
              code: '7.8',
              name: 'Riveting',
              theoryHours: 0,
              practicalHours: 1,
              practicalTasks: [
                PracticalTask(
                  id: 201,
                  programTaskId: 1,
                  name: 'Rivettatura lamiera in lega leggera con nome lungo per verifica a capo a 360px',
                  plannedHours: 3,
                ),
              ],
            ),
          ],
        ),
      ],
    );

    final groups = LabService.groupTasksByModule(
      [ct1, ct2],
      const {'101': LabPlan(bozza: false)},
    );
    int? openedId;

    var searching = false;
    late StateSetter setHost;

    await tester.pumpWidget(
      MaterialApp(
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.35)),
          child: child!,
        ),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) {
              setHost = setState;
              return LabModuleAccordionList(
                groups: groups,
                filterKey: '$searching/null/false/false',
                searching: searching,
                ellipsis: false,
                onOpenTask: (r) => openedId = r.task.id,
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('M7 Maintenance Practices'), findsOneWidget);
    expect(find.text('1 task'), findsOneWidget);
    // Chiuso di default: chip TB1/TB2 non visibili prima del tap
    expect(find.text('TB1'), findsNothing);

    await tester.tap(find.text('M7 Maintenance Practices'));
    await tester.pumpAndSettle();
    expect(find.text('TB1'), findsOneWidget);
    expect(find.text('TB2'), findsOneWidget);
    await tester.tap(find.text('TB2'));
    await tester.pump();
    expect(openedId, 201);

    // Con ricerca attiva il modulo si apre da solo
    setHost(() => searching = true);
    await tester.pumpAndSettle();
    expect(find.text('TB1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('LabService.saveItems salva più voci con merge per id in una chiamata',
      () async {
    final doc = <String, dynamic>{
      'items': <dynamic>[
        const LabItem(
          id: 'it-1',
          nome: 'Pinza frenafili',
          categoria: LabCategory.attrezzo,
          unita: 'pz',
          giacenza: 3,
          ubicazione: 'Cassetto 1',
          note: 'Nota originale',
        ).toJson(),
        const LabItem(
          id: 'it-2',
          nome: 'Rivetti MS',
          categoria: LabCategory.consumabile,
          unita: 'pz',
          giacenza: 100,
        ).toJson(),
        const LabItem(
          id: 'it-3',
          nome: 'Calibro',
          categoria: LabCategory.strumento,
          unita: 'pz',
          giacenza: 4,
        ).toJson(),
        const LabItem(
          id: 'it-del',
          nome: 'Voce obsoleta',
          categoria: LabCategory.attrezzo,
          unita: 'pz',
          giacenza: 1,
        ).toJson(),
      ],
      'piani': <String, dynamic>{
        '101': const LabPlan(
          materiali: [LabMaterial(item: 'it-1', qta: 1)],
          bozza: false,
        ).toJson(),
      },
    };
    var editCalls = 0;
    final svc = LabService(
      readDoc: () => doc,
      editDoc: (edit) async {
        editCalls++;
        edit(doc);
      },
    );

    final saved = await svc.saveItems(
      [
        const LabItem(
          id: 'it-1',
          nome: 'Pinza frenafili aggiornata',
          categoria: LabCategory.attrezzo,
          unita: 'pz',
          giacenza: 8,
          ubicazione: 'Cassetto 1',
          note: 'Nota originale',
        ),
        const LabItem(
          id: 'it-2',
          nome: 'Rivetti MS',
          categoria: LabCategory.consumabile,
          unita: 'conf',
          giacenza: 250,
        ),
        const LabItem(
          id: '',
          nome: 'Chiave dinamometrica',
          categoria: LabCategory.strumento,
          unita: 'pz',
          giacenza: 2.5,
        ),
      ],
      deleteIds: const ['it-del'],
    );

    expect(editCalls, 1);
    expect(saved.length, 3);
    expect(saved[2].id, isNotEmpty);

    final all = svc.getItems();
    expect(all.map((i) => i.id).toSet(), {'it-1', 'it-2', 'it-3', saved[2].id});
    final byId = {for (final i in all) i.id: i};
    expect(byId['it-1']!.nome, 'Pinza frenafili aggiornata');
    expect(byId['it-1']!.giacenza, 8);
    expect(byId['it-1']!.ubicazione, 'Cassetto 1');
    expect(byId['it-2']!.unita, 'conf');
    expect(byId['it-2']!.giacenza, 250);
    // Voce non toccata preservata dal merge per id
    expect(byId['it-3']!.giacenza, 4);
    expect(byId['it-del'], isNull);

    // Eliminazione bloccata se usata in un piano
    expect(
      () => svc.saveItems(const [], deleteIds: const ['it-1']),
      throwsStateError,
    );
  });

  test('bozze escluse per non-TM in computeCourseNeed e usage counts', () {
    final course = makeCourse(6);
    final ct = makeCourseType();
    const items = [
      LabItem(id: 'a1', nome: 'Pinza', categoria: LabCategory.attrezzo, giacenza: 1),
      LabItem(id: 'c1', nome: 'Rivetti', categoria: LabCategory.consumabile, giacenza: 10),
    ];
    const piani = {
      '101': LabPlan(
        perPostazione: 2,
        materiali: [LabMaterial(item: 'a1', qta: 1)],
        bozza: false,
      ),
      '102': LabPlan(
        perPostazione: 2,
        materiali: [LabMaterial(item: 'c1', qta: 5)],
        bozza: true,
      ),
    };
    final need = LabService.computeCourseNeed(
      course: course,
      courseType: ct,
      items: items,
      piani: piani,
      includeDrafts: false,
    );
    expect(need.plannedTasksCount, 1);
    expect(need.draftPlansCount, 0);
    expect(need.missingPlanTasks.map((t) => t.task.id), contains(102));
    expect(need.items.map((i) => i.item.id).toList(), ['a1']);

    final svc = LabService(
      readDoc: () => {
        'items': [for (final i in items) i.toJson()],
        'piani': {for (final e in piani.entries) e.key: e.value.toJson()},
      },
      readCourseTypes: () => [ct],
    );
    expect(svc.itemUsageCounts(includeDrafts: true), {'a1': 1, 'c1': 1});
    expect(svc.itemUsageCounts(includeDrafts: false), {'a1': 1});
    expect(svc.tasksUsingItem('c1', includeDrafts: false), isEmpty);
  });

  testWidgets('bozze invisibili a istruttore/frequentatore e scheda task',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final ct = makeCourseType();
    final doc = <String, dynamic>{
      'items': [
        const LabItem(
          id: 'it-1',
          nome: 'Pinza frenafili',
          categoria: LabCategory.attrezzo,
          ubicazione: 'Armadio nascosto',
        ).toJson(),
      ],
      'piani': {
        '101': const LabPlan(
          obiettivo: 'Obiettivo pubblico',
          sicurezza: 'Occhiali obbligatori',
          passi: ['Passo approvato 1'],
          materiali: [LabMaterial(item: 'it-1', qta: 1)],
          bozza: false,
        ).toJson(),
        '102': const LabPlan(
          obiettivo: 'Obiettivo segreto in bozza',
          sicurezza: 'Sicurezza segreta in bozza',
          passi: ['Passo segreto in bozza'],
          materiali: [LabMaterial(item: 'it-1', qta: 1)],
          bozza: true,
        ).toJson(),
      },
    };
    final svc = LabService(
      readDoc: () => doc,
      readCourseTypes: () => [ct],
    );

    // 1) Lista istruttore: niente "Solo con piano", niente bozze, niente badge stato
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InstructorLabScreen(
            instructorId: 'i1',
            labService: svc,
            courseTypes: [ct],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Le mie'), findsOneWidget);
    expect(find.text('Solo con piano'), findsNothing);
    expect(find.text('Approvato'), findsNothing);
    expect(find.text('Bozza'), findsNothing);

    await tester.tap(find.text('M7 Maintenance Practices'));
    await tester.pumpAndSettle();
    expect(find.text('Rivettatura lamiera'), findsOneWidget);
    expect(find.text('Rimozione rivetti'), findsNothing);
    expect(find.text('Controllo senza piano'), findsNothing);

    // 2) Scheda task in bozza: "Piano non ancora disponibile", niente contenuto bozza
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InstructorLabTaskScreen(taskId: 102, labService: svc),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Piano non ancora disponibile'), findsOneWidget);
    expect(find.text('Obiettivo segreto in bozza'), findsNothing);
    expect(find.text('Sicurezza segreta in bozza'), findsNothing);
    expect(find.text('Passo segreto in bozza'), findsNothing);
    expect(find.text('Bozza'), findsNothing);

    // 3) Scheda task senza piano: "Piano non ancora disponibile"
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InstructorLabTaskScreen(taskId: 104, labService: svc),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Piano non ancora disponibile'), findsOneWidget);

    // 4) Scheda task approvato: mostra contenuto, senza badge "Approvato" né ubicazione
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InstructorLabTaskScreen(taskId: 101, labService: svc),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Obiettivo pubblico'), findsOneWidget);
    expect(find.text('Passo approvato 1'), findsOneWidget);
    expect(find.text('Approvato'), findsNothing);
    expect(find.text('Armadio nascosto'), findsNothing);
  });

  testWidgets('Dotazioni modalità modifica: cambia due giacenze e Salva chiama un solo salvataggio',
      (tester) async {
    tester.view.physicalSize = const Size(1366, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final ct = makeCourseType();
    final course = makeCourse(6);
    final doc = <String, dynamic>{
      'items': [
        const LabItem(
          id: 'it-a',
          nome: 'Pinza frenafili',
          categoria: LabCategory.attrezzo,
          unita: 'pz',
          giacenza: 3,
          ubicazione: 'Armadio X',
        ).toJson(),
        const LabItem(
          id: 'it-b',
          nome: 'Filo frenatura',
          categoria: LabCategory.consumabile,
          unita: 'm',
          giacenza: 10,
        ).toJson(),
      ],
      'piani': {
        '101': const LabPlan(
          perPostazione: 2,
          materiali: [LabMaterial(item: 'it-a', qta: 2)],
          bozza: false,
        ).toJson(),
      },
    };

    var editCalls = 0;
    final svc = LabService(
      readDoc: () => doc,
      readCourseTypes: () => [ct],
      editDoc: (edit) async {
        editCalls++;
        edit(doc);
      },
    );

    final tmUser = AppUser(
      id: 'tm1',
      nome: 'Mario',
      cognome: 'Rossi',
      role: 'admin_master',
      createdAt: now,
      updatedAt: now,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LabTab(
            tm: tmUser,
            labService: svc,
            courseTypes: [ct],
            courses: [course],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Passa alla scheda Dotazioni: senza allerte le categorie partono chiuse
    await tester.tap(find.text('Dotazioni'));
    await tester.pumpAndSettle();

    expect(find.text('Attrezzi'), findsOneWidget);
    expect(find.text('Consumabili'), findsOneWidget);
    expect(find.text('Pinza frenafili'), findsNothing);

    await tester.tap(find.text('Espandi tutto'));
    await tester.pumpAndSettle();

    expect(find.text('Pinza frenafili'), findsOneWidget);
    expect(find.text('Ubicazione'), findsNothing);
    expect(find.text('Armadio X'), findsNothing);
    expect(find.text('1 piano'), findsOneWidget);
    expect(find.text('Modifica'), findsOneWidget);

    // Entra in modalità modifica
    await tester.tap(find.text('Modifica'));
    await tester.pumpAndSettle();
    expect(find.text('0 modifiche'), findsOneWidget);
    expect(find.text('Aggiungi voce'), findsOneWidget);

    // Verifica Salva disabilitato prima di modifiche
    FilledButton saveBtn() => tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('Salva'),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
    expect(saveBtn().onPressed, isNull);

    // Trova i due campi giacenza (hintText == '0') in ordine visivo
    final giacFields = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == '0',
    );
    expect(giacFields, findsNWidgets(2));

    await tester.enterText(giacFields.at(0), '12');
    await tester.pump();
    // Invio sul primo campo giacenza sposta il focus sulla giacenza sotto
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    final secondField = tester.widget<TextField>(giacFields.at(1));
    expect(secondField.focusNode!.hasFocus, isTrue);

    await tester.enterText(giacFields.at(1), '7,5');
    await tester.pump();

    expect(find.text('2 modifiche'), findsOneWidget);
    expect(saveBtn().onPressed, isNotNull);

    // Salva: una sola chiamata al salvataggio e nessuna rettifica automatica
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();

    expect(editCalls, 1);
    expect(find.text('Modifica'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('7,5'), findsOneWidget);
    expect(svc.getItemsMap()['it-a']!.giacenza, 12);
    expect(svc.getItemsMap()['it-b']!.giacenza, 7.5);
    expect(doc.containsKey('movimenti'), isFalse);
  });

  testWidgets('Fabbisogno corso stile tabella e direttore senza bozze',
      (tester) async {
    tester.view.physicalSize = const Size(1366, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final ct = makeCourseType();
    final course = makeCourse(6); // 6 freq, 2/post -> 3 postazioni
    final doc = <String, dynamic>{
      'items': [
        const LabItem(
          id: 'it-a',
          nome: 'Pinza frenafili',
          categoria: LabCategory.attrezzo,
          unita: 'pz',
          giacenza: 1,
          ubicazione: 'Ubicazione nascosta',
        ).toJson(),
        const LabItem(
          id: 'it-b',
          nome: 'Rivetti bozza',
          categoria: LabCategory.consumabile,
          unita: 'pz',
          giacenza: 0,
        ).toJson(),
      ],
      'piani': {
        '101': const LabPlan(
          perPostazione: 2,
          materiali: [LabMaterial(item: 'it-a', qta: 1)], // fabbisogno 3, manc 2
          bozza: false,
        ).toJson(),
        '102': const LabPlan(
          perPostazione: 2,
          materiali: [LabMaterial(item: 'it-b', qta: 4)],
          bozza: true,
        ).toJson(),
      },
    };
    final svc = LabService(
      readDoc: () => doc,
      readCourseTypes: () => [ct],
    );

    // Direttore (tm == null)
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LabTab(
            labService: svc,
            courseTypes: [ct],
            courses: [course],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tab 1: niente filtri stato né bozze
    expect(find.text('Senza piano'), findsNothing);
    expect(find.text('Bozze'), findsNothing);
    expect(find.text('Approvati'), findsNothing);

    // Tab 2: direttore senza Modifica né pulsanti magazzino
    await tester.tap(find.text('Dotazioni'));
    await tester.pumpAndSettle();
    expect(find.text('Modifica'), findsNothing);
    expect(find.text('Carico'), findsNothing);
    expect(find.text('Scarico'), findsNothing);
    expect(find.text('Stampa'), findsNothing);
    expect(find.text('Sotto scorta'), findsNothing);
    expect(find.text('Tarature da fare'), findsNothing);
    expect(find.text('Ubicazione'), findsNothing);

    // Tab 3: Fabbisogno corso (senza azioni magazzino TM)
    await tester.tap(find.text('Fabbisogno corso'));
    await tester.pumpAndSettle();
    expect(find.text('Registra arrivi'), findsNothing);
    expect(find.text('Scarica consumi del corso'), findsNothing);

    // Raggruppato per categoria (aperto di default perché manca 1 voce),
    // niente Ubicazione, niente articolo della bozza
    expect(find.text('Attrezzi'), findsOneWidget);
    expect(find.text('1 da approvvigionare'), findsOneWidget);
    expect(find.text('Pinza frenafili'), findsOneWidget);
    expect(find.text('Rivetti bozza'), findsNothing);
    expect(find.text('Ubicazione nascosta'), findsNothing);

    // Nome articolo NON rosso, mancanza rosso e grassetto
    final itemText = tester.widget<Text>(find.text('Pinza frenafili'));
    expect(itemText.style?.color, kText);
    final mancText = tester.widget<Text>(find.text('2'));
    expect(mancText.style?.color, kError);
    expect(mancText.style?.fontWeight, FontWeight.w700);

    // Clic sulla riga espande e mostra "Task n · nome"
    await tester.tap(find.text('Pinza frenafili'));
    await tester.pumpAndSettle();
    expect(find.text('Task 1 · Rivettatura lamiera'), findsOneWidget);
  });

  testWidgets('Dotazioni modifica: validazione, Aggiungi voce, elimina bloccata e conferma annulla',
      (tester) async {
    tester.view.physicalSize = const Size(1366, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final ct = makeCourseType();
    final doc = <String, dynamic>{
      'items': [
        const LabItem(
          id: 'it-used',
          nome: 'Pinza frenafili',
          categoria: LabCategory.attrezzo,
          unita: 'pz',
          giacenza: 3,
        ).toJson(),
        const LabItem(
          id: 'it-free',
          nome: 'Cacciavite',
          categoria: LabCategory.attrezzo,
          unita: 'pz',
          giacenza: 4,
        ).toJson(),
      ],
      'piani': {
        '101': const LabPlan(
          materiali: [LabMaterial(item: 'it-used', qta: 1)],
          bozza: false,
        ).toJson(),
      },
    };
    final svc = LabService(
      readDoc: () => doc,
      readCourseTypes: () => [ct],
      editDoc: (edit) async {
        edit(doc);
      },
    );
    final tmUser = AppUser(
      id: 'tm1',
      nome: 'Mario',
      cognome: 'Rossi',
      role: 'admin_master',
      createdAt: now,
      updatedAt: now,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LabTab(
            tm: tmUser,
            labService: svc,
            courseTypes: [ct],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Dotazioni'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Modifica'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Espandi tutto'));
    await tester.pumpAndSettle();

    // Delete icon: it-used è bloccata, it-free è abilitata
    final deleteIcons = tester.widgetList<IconButton>(
      find.widgetWithIcon(IconButton, Icons.delete_outline),
    ).toList();
    expect(deleteIcons.length, 2);
    expect(deleteIcons.any((b) => b.onPressed == null), isTrue);
    expect(deleteIcons.any((b) => b.onPressed != null), isTrue);

    // Aggiungi voce nel gruppo Strumenti -> apre Strumenti, aggiunge riga vuota con errore nome e Salva disabilitato
    await tester.tap(find.text('Aggiungi voce'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Strumenti').last);
    await tester.pumpAndSettle();

    expect(find.text('Strumenti'), findsWidgets);
    expect(find.text('1 voce'), findsWidgets);
    expect(find.text('Nome obbligatorio'), findsOneWidget);
    FilledButton saveBtn() => tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('Salva'),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
    expect(saveBtn().onPressed, isNull);

    // Compila il nome della nuova voce -> errore sparisce, Salva abilitato
    final nomeFields = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == 'Nome…',
    );
    await tester.enterText(nomeFields.last, 'Micrometro');
    await tester.pump();
    expect(find.text('Nome obbligatorio'), findsNothing);
    expect(saveBtn().onPressed, isNotNull);

    // Svuota unità -> errore cella e Salva disabilitato
    final unitFields = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == 'pz',
    );
    await tester.enterText(unitFields.last, '');
    await tester.pump();
    expect(find.text('Unità obbligatoria'), findsOneWidget);
    expect(saveBtn().onPressed, isNull);

    // Annulla con modifiche non salvate chiede conferma
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.text('Annullare le modifiche?'), findsOneWidget);
    await tester.tap(find.text('Scarta modifiche'));
    await tester.pumpAndSettle();
    expect(find.text('Modifica'), findsOneWidget);
    expect(find.text('Micrometro'), findsNothing);
  });

  test('saveItems e savePlan conservano movimenti e chiavi sconosciute senza rettifiche',
      () async {
    final doc = <String, dynamic>{
      'items': [
        const LabItem(
          id: 'it-pinza',
          nome: 'Pinza frenafili',
          categoria: LabCategory.attrezzo,
          unita: 'pz',
          giacenza: 10,
        ).toJson(),
      ],
      'piani': <String, dynamic>{},
      'movimenti': [
        const {
          'id': 'm-init',
          'data': '2026-12-01',
          'item': 'it-pinza',
          'qta': 10,
          'causale': 'carico',
        },
      ],
      'customMeta': {'versione': 2},
    };
    final svc = LabService(
      readDoc: () => doc,
      editDoc: (edit) async {
        edit(doc);
      },
    );

    final pinza = svc.getItemsMap()['it-pinza']!;
    await svc.saveItems([pinza.copyWith(giacenza: 8)]);
    expect(svc.getItemsMap()['it-pinza']!.giacenza, 8);
    expect((doc['movimenti'] as List).length, 1);

    await svc.savePlan(
      102,
      const LabPlan(obiettivo: 'Nuovo piano', bozza: true),
    );
    expect((doc['movimenti'] as List).length, 1);
    expect(doc['customMeta'], {'versione': 2});
  });

  test('LabService.computeSummary: consistenze, copertura corsi, ordinamento carenze e più usati',
      () {
    const ctA = CourseTypeInfo(
      id: 'ct-a',
      code: 'CTA',
      name: 'Corso A',
      category: 'B1',
      maxAttendees: 20,
      schedule: ScheduleTemplate(mondayThursday: [], friday: [], hoursPerWeek: 20),
      modules: [
        ModuleInfo(
          number: 7,
          name: 'Manutenzione',
          theoryHours: 5,
          practicalHours: 5,
          submodules: [
            SubmoduleInfo(
              code: '7.1',
              name: 'Base',
              theoryHours: 1,
              practicalHours: 4,
              practicalTasks: [
                PracticalTask(id: 1, programTaskId: 1, name: 'Task 1', plannedHours: 2),
                PracticalTask(id: 2, programTaskId: 2, name: 'Task 2', plannedHours: 2),
              ],
            ),
          ],
        ),
      ],
    );
    const ctB = CourseTypeInfo(
      id: 'ct-b',
      code: 'CTB',
      name: 'Corso B',
      category: 'B2',
      maxAttendees: 20,
      schedule: ScheduleTemplate(mondayThursday: [], friday: [], hoursPerWeek: 20),
      modules: [
        ModuleInfo(
          number: 7,
          name: 'Manutenzione',
          theoryHours: 5,
          practicalHours: 5,
          submodules: [
            SubmoduleInfo(
              code: '7.2',
              name: 'Avionica',
              theoryHours: 1,
              practicalHours: 4,
              practicalTasks: [
                PracticalTask(id: 3, programTaskId: 1, name: 'Task 3', plannedHours: 2),
              ],
            ),
          ],
        ),
      ],
    );
    const ctEmpty = CourseTypeInfo(
      id: 'ct-empty',
      code: 'CTE',
      name: 'Corso Vuoto',
      category: 'B1',
      maxAttendees: 10,
      schedule: ScheduleTemplate(mondayThursday: [], friday: [], hoursPerWeek: 10),
      modules: [],
    );

    final items = <LabItem>[
      const LabItem(
        id: 'it-1',
        nome: 'Rivetti',
        categoria: LabCategory.consumabile,
        unita: 'pz',
        giacenza: 10,
      ),
      const LabItem(
        id: 'it-2',
        nome: 'Pinza',
        categoria: LabCategory.attrezzo,
        unita: 'pz',
        giacenza: 5,
      ),
      const LabItem(
        id: 'it-3',
        nome: 'Multimetro',
        categoria: LabCategory.strumento,
        unita: 'pz',
        giacenza: 1,
      ),
      const LabItem(
        id: 'it-4',
        nome: 'Pannello',
        categoria: LabCategory.componente,
        unita: 'pz',
        giacenza: 2,
      ),
      for (var i = 5; i <= 15; i++)
        LabItem(
          id: 'it-$i',
          nome: 'Articolo ${i.toString().padLeft(2, '0')}',
          categoria: LabCategory.consumabile,
          unita: 'pz',
          giacenza: 0,
        ),
    ];

    final piani = <String, LabPlan>{
      // Task 1 (approvato): usa it-1 (10/freq), it-2 (1/post), it-5..15
      '1': LabPlan(
        perPostazione: 2,
        materiali: [
          const LabMaterial(item: 'it-1', qta: 10, per: LabMaterial.perFrequentatore),
          const LabMaterial(item: 'it-2', qta: 1, per: LabMaterial.perPostazione),
          // riga duplicata nello stesso piano deve contare 1 piano per it-2
          const LabMaterial(item: 'it-2', qta: 1, per: LabMaterial.perPostazione),
          for (var i = 5; i <= 15; i++)
            LabMaterial(item: 'it-$i', qta: i.toDouble(), per: LabMaterial.perPostazione),
        ],
        bozza: false,
      ),
      // Task 2 (bozza): usa it-2 e it-3
      '2': const LabPlan(
        perPostazione: 2,
        materiali: [
          LabMaterial(item: 'it-2', qta: 1, per: LabMaterial.perPostazione),
          LabMaterial(item: 'it-3', qta: 2, per: LabMaterial.perPostazione),
        ],
        bozza: true,
      ),
      // Task 3 (approvato): usa it-1 (4/freq) e it-2 (1/post) e it-4 (1/post)
      '3': const LabPlan(
        perPostazione: 2,
        materiali: [
          LabMaterial(item: 'it-1', qta: 4, per: LabMaterial.perFrequentatore),
          LabMaterial(item: 'it-2', qta: 1, per: LabMaterial.perPostazione),
          LabMaterial(item: 'it-4', qta: 1, per: LabMaterial.perPostazione),
        ],
        bozza: false,
      ),
    };

    Course course(String id, String typeId, String status, int n, String title) =>
        Course(
          id: id,
          courseTypeId: typeId,
          title: title,
          status: status,
          attendeeIds: [for (var i = 0; i < n; i++) 'u$i'],
          createdBy: 'tm',
          createdAt: now,
          updatedAt: now,
        );

    final courses = [
      // Attivo: 4 freq -> 2 post. Con bozze: 14 voci in fabbisogno:
      // it-1 fab 40 (manca 30), it-2 fab 2 (coperta!), it-3 fab 4 (manca 3),
      // it-5..15 fab 2*i (mancano 10..30). Coperte 1/14 (7%).
      course('c-act', 'ct-a', 'active', 4, 'Corso Attivo'),
      // Programmato: 4 freq -> 2 post. Voci it-1 fab 16 (manca 6), it-2 fab 2 (ok), it-4 fab 2 (ok).
      // Coperte 2/3 (67%), 1 voce mancante.
      course('c-plan', 'ct-b', 'planning', 4, 'Corso Programmato'),
      // Programmato senza materiali -> coverageRatio == null
      course('c-empty', 'ct-empty', 'planning', 4, 'Corso Senza Materiali'),
      // Completato e Archiviato: DEVONO essere esclusi!
      course('c-comp', 'ct-a', 'completed', 20, 'Corso Completato'),
      course('c-arch', 'ct-a', 'archived', 20, 'Corso Archiviato'),
    ];

    CourseTypeInfo? typeOf(Course c) => switch (c.courseTypeId) {
          'ct-a' => ctA,
          'ct-b' => ctB,
          'ct-empty' => ctEmpty,
          _ => null,
        };

    final sumTm = LabService.computeSummary(
      items: items,
      piani: piani,
      courses: courses,
      courseTypeFor: typeOf,
      includeDrafts: true,
    );

    // 1) Consistenze per categoria
    final catMap = {for (final c in sumTm.categories) c.category: c};
    expect(catMap[LabCategory.consumabile]!.itemCount, 12); // it-1 + it-5..15
    expect(catMap[LabCategory.consumabile]!.inStock, greaterThan(0));
    expect(catMap[LabCategory.attrezzo]!.itemCount, 1);
    expect(catMap[LabCategory.attrezzo]!.inStock, 1);
    expect(catMap[LabCategory.strumento]!.itemCount, 1);
    expect(catMap[LabCategory.componente]!.itemCount, 1);

    // 2) Copertura corsi: esclusi completed e archived
    expect(sumTm.courses.map((c) => c.course.id).toSet(),
        {'c-act', 'c-plan', 'c-empty'});
    final covById = {for (final c in sumTm.courses) c.course.id: c};
    expect(covById['c-act']!.totalItems, 14);
    expect(covById['c-act']!.coveredItems, 1);
    expect(covById['c-act']!.missingItems, 13);
    expect(covById['c-act']!.coveragePercent, 7);
    expect(covById['c-plan']!.totalItems, 3);
    expect(covById['c-plan']!.coveredItems, 2);
    expect(covById['c-plan']!.missingItems, 1);
    expect(covById['c-plan']!.coveragePercent, 67);
    expect(covById['c-empty']!.coverageRatio, isNull);
    expect(covById['c-empty']!.coveragePercent, isNull);

    // 3) Top 10 carenze ordinate per mancanza totale decrescente (solo attivi + programmati)
    // it-1: 30 (attivo) + 6 (programmato) = 36 su 2 corsi! (NON sommati completato/archiviato)
    // it-15: 30 su 1 corso; it-14: 28; ...; it-7: 14 (10° posto)
    expect(sumTm.topShortages.length, 10);
    expect(sumTm.topShortages.first.item.id, 'it-1');
    expect(sumTm.topShortages.first.totalMissing, 36);
    expect(sumTm.topShortages.first.courseCount, 2);
    expect(sumTm.topShortages[1].item.id, 'it-15');
    expect(sumTm.topShortages[1].totalMissing, 30);
    expect(sumTm.topShortages[1].courseCount, 1);
    for (var i = 1; i < sumTm.topShortages.length; i++) {
      expect(
        sumTm.topShortages[i - 1].totalMissing,
        greaterThanOrEqualTo(sumTm.topShortages[i].totalMissing),
      );
    }

    // 4) Top 10 più usati nei piani (includeDrafts: true -> it-2 in 3 piani, it-1 in 2 piani, ...)
    expect(sumTm.mostUsedItems.length, 10);
    expect(sumTm.mostUsedItems.first.item.id, 'it-2');
    expect(sumTm.mostUsedItems.first.planCount, 3);
    expect(sumTm.mostUsedItems[1].item.id, 'it-1');
    expect(sumTm.mostUsedItems[1].planCount, 2);

    // Lato direttore (includeDrafts: false): Task 2 in bozza escluso!
    final sumDir = LabService.computeSummary(
      items: items,
      piani: piani,
      courses: courses,
      courseTypeFor: typeOf,
      includeDrafts: false,
    );
    final dirAct = sumDir.courses.firstWhere((c) => c.course.id == 'c-act');
    expect(dirAct.totalItems, 13); // senza it-3 che era solo in bozza
    final dirUsed = {for (final u in sumDir.mostUsedItems) u.item.id: u.planCount};
    expect(dirUsed['it-2'], 2); // solo Task 1 e Task 3 approvati
    expect(dirUsed.containsKey('it-3'), isFalse);

    // Zero carenze quando tutto è coperto
    final richItems = [
      for (final it in items) it.copyWith(giacenza: 500),
    ];
    final noShortSum = LabService.computeSummary(
      items: richItems,
      piani: piani,
      courses: courses,
      courseTypeFor: typeOf,
    );
    expect(noShortSum.topShortages, isEmpty);
    expect(
      noShortSum.courses.firstWhere((c) => c.course.id == 'c-plan').coveragePercent,
      100,
    );
  });

  testWidgets('Sintesi: barre, clic su corso apre Fabbisogno, nessuna carenza e desktop stretto',
      (tester) async {
    tester.view.physicalSize = const Size(1366, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final ct = makeCourseType();
    final activeCourse = Course(
      id: 'c-1',
      courseTypeId: 'b1',
      title: '10° Corso BTC',
      status: 'active',
      attendeeIds: const ['u1', 'u2', 'u3', 'u4'], // 4 freq -> 2 postazioni
      createdBy: 'tm',
      createdAt: now,
      updatedAt: now,
    );
    final fullCourse = Course(
      id: 'c-2',
      courseTypeId: 'b1-full',
      title: '11° Corso Coperto',
      status: 'planning',
      attendeeIds: const ['u1', 'u2'],
      createdBy: 'tm',
      createdAt: now,
      updatedAt: now,
    );
    final archivedCourse = Course(
      id: 'c-arch',
      courseTypeId: 'b1',
      title: '1° Corso Archiviato',
      status: 'archived',
      attendeeIds: const ['u1', 'u2', 'u3', 'u4', 'u5', 'u6'],
      createdBy: 'tm',
      createdAt: now,
      updatedAt: now,
    );

    const ctFull = CourseTypeInfo(
      id: 'b1-full',
      code: 'TF',
      name: 'Corso Full',
      category: 'B1',
      maxAttendees: 20,
      schedule: ScheduleTemplate(mondayThursday: [], friday: [], hoursPerWeek: 20),
      modules: [
        ModuleInfo(
          number: 7,
          name: 'Maintenance',
          theoryHours: 1,
          practicalHours: 2,
          submodules: [
            SubmoduleInfo(
              code: '7.1',
              name: 'Base',
              theoryHours: 0,
              practicalHours: 2,
              practicalTasks: [
                PracticalTask(id: 201, programTaskId: 1, name: 'Task coperto', plannedHours: 2),
              ],
            ),
          ],
        ),
      ],
    );

    final doc = <String, dynamic>{
      'items': [
        const LabItem(
          id: 'it-riv',
          nome: 'Rivetti aeronautici',
          categoria: LabCategory.consumabile,
          unita: 'pz',
          giacenza: 10,
        ).toJson(),
        const LabItem(
          id: 'it-pinza',
          nome: 'Pinza frenafili',
          categoria: LabCategory.attrezzo,
          unita: 'pz',
          giacenza: 10,
        ).toJson(),
      ],
      'piani': {
        '101': const LabPlan(
          perPostazione: 2,
          materiali: [
            LabMaterial(item: 'it-riv', qta: 10, per: LabMaterial.perFrequentatore), // fab 40 -> manca 30
            LabMaterial(item: 'it-pinza', qta: 1, per: LabMaterial.perPostazione), // fab 2 -> ok
          ],
          bozza: false,
        ).toJson(),
        '201': const LabPlan(
          perPostazione: 2,
          materiali: [
            LabMaterial(item: 'it-pinza', qta: 1, per: LabMaterial.perPostazione), // fab 1 -> ok
          ],
          bozza: false,
        ).toJson(),
      },
    };

    final svc = LabService(
      readDoc: () => doc,
      readCourseTypes: () => [ct, ctFull],
    );
    final tmUser = AppUser(
      id: 'tm1',
      nome: 'Mario',
      cognome: 'Rossi',
      role: 'admin_master',
      createdAt: now,
      updatedAt: now,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LabTab(
            tm: tmUser,
            labService: svc,
            courseTypes: [ct, ctFull],
            courses: [activeCourse, fullCourse, archivedCourse],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Dotazioni non ha Stampa / Carico / Scarico / Sotto scorta / Tarature da fare
    await tester.tap(find.text('Dotazioni'));
    await tester.pumpAndSettle();
    expect(find.text('Carico'), findsNothing);
    expect(find.text('Scarico'), findsNothing);
    expect(find.text('Stampa'), findsNothing);
    expect(find.text('Sotto scorta'), findsNothing);
    expect(find.text('Tarature da fare'), findsNothing);

    // Passa a Sintesi
    await tester.tap(find.text('Sintesi'));
    await tester.pumpAndSettle();

    expect(find.text('Consistenza per categoria'), findsOneWidget);
    expect(find.text('Copertura dei corsi'), findsOneWidget);
    expect(find.text('Articoli con più carenze'), findsOneWidget);
    expect(find.text('Articoli più usati nei piani'), findsOneWidget);

    // Corso archiviato escluso; 10° Corso BTC al 50% con "1 voce mancante"; 11° al 100% senza "voci mancanti"
    expect(find.textContaining('1° Corso Archiviato'), findsNothing);
    expect(find.textContaining('10° Corso BTC'), findsOneWidget);
    expect(find.textContaining('50% · '), findsOneWidget);
    expect(find.textContaining('1 voce mancante'), findsOneWidget);
    expect(find.textContaining('11° Corso Coperto'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(find.textContaining('0 voci mancanti'), findsNothing);

    // Carenze e più usati
    expect(find.text('manca 30 pz · 1 corso'), findsOneWidget);
    expect(find.textContaining('2 piani · '), findsOneWidget);

    // Clic sul corso coperto apre Fabbisogno su quel corso
    await tester.tap(find.textContaining('11° Corso Coperto'));
    await tester.pumpAndSettle();
    expect(find.text('Stampa fabbisogno'), findsOneWidget);
    expect(find.textContaining('11° Corso Coperto'), findsWidgets);

    // Desktop stretto (720px, 1 colonna) senza overflow
    tester.view.physicalSize = const Size(720, 820);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sintesi'));
    await tester.tap(find.text('Sintesi'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Quando non ci sono più carenze mostra la riga tenue dedicata
    doc['items'] = [
      const LabItem(
        id: 'it-riv',
        nome: 'Rivetti aeronautici',
        categoria: LabCategory.consumabile,
        unita: 'pz',
        giacenza: 50,
      ).toJson(),
      const LabItem(
        id: 'it-pinza',
        nome: 'Pinza frenafili',
        categoria: LabCategory.attrezzo,
        unita: 'pz',
        giacenza: 10,
      ).toJson(),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LabTab(
            tm: tmUser,
            labService: svc,
            courseTypes: [ct, ctFull],
            courses: [activeCourse, fullCourse],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sintesi'));
    await tester.pumpAndSettle();
    expect(
      find.text('Nessuna carenza nei corsi attivi e programmati'),
      findsOneWidget,
    );
  });
}
