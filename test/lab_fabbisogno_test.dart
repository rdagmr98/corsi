import 'package:corsi/models/course_models.dart';
import 'package:corsi/models/lab_models.dart';
import 'package:corsi/models/reference_models.dart';
import 'package:corsi/models/schedule_models.dart';
import 'package:corsi/screens/instructor/instructor_lab_screen.dart';
import 'package:corsi/screens/shared/lab_tab.dart';
import 'package:corsi/screens/shared/lab_widgets.dart';
import 'package:corsi/services/gh_db_service.dart';
import 'package:corsi/services/lab_service.dart';
import 'package:corsi/services/pdf_export_service.dart';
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

  test('serializzazione modelli e mergeBackup laboratorio.json', () {
    const item = LabItem(
      id: 'id-1',
      nome: 'Chiave dinamometrica 5-25 Nm',
      categoria: LabCategory.strumento,
      unita: 'pz',
      giacenza: 2,
      ubicazione: 'Lab. meccanico, armadio 3',
      note: 'Tarata 2026',
    );
    final item2 = LabItem.fromJson(item.toJson());
    expect(item2.id, item.id);
    expect(item2.categoria, LabCategory.strumento);
    expect(item2.giacenza, 2);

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
      },
    });
    final outLab = merged['laboratorio.json']!.data as Map<String, dynamic>;
    expect((outLab['items'] as List).length, 2);
    expect(((outLab['items'] as List).first as Map)['nome'], 'Chiave dinamometrica 5-25 Nm');
    expect((outLab['piani'] as Map).keys.toSet(), {'101', '102'});
    expect(((outLab['piani'] as Map)['101'] as Map)['rev'], 3);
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

    await tester.tap(find.text('Dotazioni'));
    await tester.pumpAndSettle();
    expect(find.text('Nessuna dotazione inserita.'), findsOneWidget);

    await tester.tap(find.text('Fabbisogno corso'));
    await tester.pumpAndSettle();
    expect(find.text('Nessun corso aperto disponibile'), findsOneWidget);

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
}
