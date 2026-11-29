import 'package:corsi/models/course_models.dart';
import 'package:corsi/models/reference_models.dart';
import 'package:corsi/models/schedule_models.dart';
import 'package:corsi/models/user_models.dart';
import 'package:corsi/screens/master/certificates_tab.dart';
import 'package:corsi/services/attendance_service.dart';
import 'package:corsi/services/certificate_service.dart';
import 'package:corsi/services/reference_service.dart';
import 'package:corsi/services/user_service.dart';
import 'package:corsi/theme.dart';
import 'package:corsi/widgets/course_attendance_panels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAttendanceService extends AttendanceService {
  final List<AttendanceRecord> _records;
  _FakeAttendanceService(this._records);

  @override
  List<AttendanceRecord> getAllRecords() =>
      _records.where((r) => r.validated).toList();

  @override
  List<AttendanceRecord> getRecordsForAttendee(String courseId, String attendeeId) =>
      getAllRecords()
          .where((r) => r.courseId == courseId && r.attendeeId == attendeeId)
          .toList();

  @override
  List<AttendanceRecord> getRecordsForLesson(String scheduleId) =>
      getAllRecords().where((r) => r.scheduleId == scheduleId).toList();
}

class _FakeReferenceService extends ReferenceService {
  final Map<String, String> _org;
  _FakeReferenceService({Map<String, String>? org})
      : _org = org ?? {'address': 'Via Prova 1, Viterbo', 'approval': 'IT.147.0001'};

  @override
  Map<String, String> certificateOrg() => Map<String, String>.from(_org);

  @override
  String? taskLabelFor(CourseTypeInfo? typeInfo, dynamic taskId) => null;
}

class _FakeUserService extends UserService {
  final Map<String, String> births;
  _FakeUserService([Map<String, String>? births]) : births = births ?? {};

  @override
  String birthOf(String userId) => births[userId] ?? '';

  @override
  Future<void> setBirth(String userId, String birth) async {
    births[userId] = birth;
  }
}

class _FakeCertificateService extends CertificateService {
  final List<Map<String, dynamic>> certs;
  final Map<String, List<(String, String, DateTime)>> passedByAttendee;

  _FakeCertificateService({
    required this.certs,
    required this.passedByAttendee,
  });

  @override
  List<Map<String, dynamic>> forCourse(String courseId) =>
      certs.where((c) => c['course_id'] == courseId).toList();

  @override
  List<(String, String, DateTime)> passedExams(
    String courseId,
    String attendeeId,
    List<ModuleInfo> modules,
  ) =>
      passedByAttendee[attendeeId] ?? const [];
}

Course _fakeCourse() => Course(
      id: 'course001',
      courseTypeId: 'b1',
      title: '9° Corso BTC di prova',
      startDate: DateTime(2026, 1, 12),
      endDate: DateTime(2027, 6, 30),
      status: 'active',
      directorIds: const ['dir1'],
      attendeeIds: const ['att1', 'att2', 'att3'],
      durationWeeks: 76,
      defaultAula: 3,
      createdBy: 'tm1',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

AppUser _fakeUser(String id, String nome, String cognome) => AppUser(
      id: id,
      nome: nome,
      cognome: cognome,
      role: 'attendee',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

const _fakeModules = [
  ModuleInfo(
    number: 1,
    name: 'Matematica',
    theoryHours: 20,
    practicalHours: 0,
    submodules: [
      SubmoduleInfo(code: '1.1', name: 'Aritmetica', theoryHours: 20, practicalHours: 0),
    ],
  ),
  ModuleInfo(
    number: 7,
    name: 'Pratiche di manutenzione',
    theoryHours: 10,
    practicalHours: 10,
    submodules: [
      SubmoduleInfo(code: '7.1', name: 'Sicurezza', theoryHours: 10, practicalHours: 10),
    ],
  ),
];

const _fakeTypeInfo = CourseTypeInfo(
  id: 'b1',
  code: 'B1.3',
  name: 'Corso Basic B1.3',
  category: 'B1',
  maxAttendees: 28,
  schedule: ScheduleTemplate(mondayThursday: [], friday: [], hoursPerWeek: 27),
  modules: _fakeModules,
);

void main() {
  Future<void> pumpScaled(
    WidgetTester tester, {
    required Size size,
    required Widget child,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.35)),
          child: w!,
        ),
        home: Scaffold(body: child),
      ),
    );
  }

  group('CourseAttendancePanels (TM e Direttore)', () {
    final course = _fakeCourse();
    final a1 = _fakeUser('att1', 'Marco', 'Bianchi');
    final a2 = _fakeUser('att2', 'Luca', 'Rossi');
    final a3 = _fakeUser('att3', 'Giulia', 'Verdi');

    final lessons = [
      for (var i = 1; i <= 5; i++)
        ScheduledLesson(
          id: 'lp$i',
          courseId: course.id,
          moduleNumber: 7,
          submoduleCode: '7.1',
          topic: 'Pratica $i',
          type: 'pratica',
          date: DateTime(2026, 2, i),
          timeSlot: i,
          confirmed: true,
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      for (var i = 1; i <= 4; i++)
        ScheduledLesson(
          id: 'lt$i',
          courseId: course.id,
          moduleNumber: 1,
          submoduleCode: '1.1',
          topic: 'Teoria $i',
          type: 'teoria',
          date: DateTime(2026, 2, 10 + i),
          timeSlot: i,
          confirmed: true,
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
    ];

    // a2 (Rossi) ha 3 assenze di pratica (3h da rec.), a1 (Bianchi) ha 1 assenza di pratica (1h da rec.),
    // a3 (Verdi) ha 1 assenza di teoria entro soglia 10% (0h da rec., in regola).
    final records = [
      for (var i = 1; i <= 3; i++)
        AttendanceRecord(
          id: 'r_a2_$i',
          scheduleId: 'lp$i',
          courseId: course.id,
          attendeeId: a2.id,
          present: false,
        ),
      AttendanceRecord(
        id: 'r_a1_1',
        scheduleId: 'lp1',
        courseId: course.id,
        attendeeId: a1.id,
        present: false,
      ),
      AttendanceRecord(
        id: 'r_a3_1',
        scheduleId: 'lt1',
        courseId: course.id,
        attendeeId: a3.id,
        present: false,
      ),
    ];

    final fakeAtt = _FakeAttendanceService(records);
    final fakeRef = _FakeReferenceService();

    test('ordina «Da recuperare» per ore mancanti decrescenti e separa «In regola»', () {
      final res = computeCourseAttendanceBreakdown(
        courseId: course.id,
        attendees: [a1, a2, a3],
        allLessons: lessons,
        typeInfo: _fakeTypeInfo,
        attendanceService: fakeAtt,
      );
      expect(res.toRecover.map((s) => s.attendee.id).toList(), ['att2', 'att1']);
      expect(res.regular.map((s) => s.attendee.id).toList(), ['att3']);
      expect(res.totalPendingHours, 4);
    });

    testWidgets('desktop TM (1342×700, 1.35x): «Da recuperare» a sinistra e «In regola» a destra senza overflow',
        (tester) async {
      await pumpScaled(
        tester,
        size: const Size(1342, 700),
        child: CourseAttendancePanels(
          course: course,
          attendees: [a1, a2, a3],
          allLessons: lessons,
          typeInfo: _fakeTypeInfo,
          attendanceService: fakeAtt,
          refService: fakeRef,
          toRecoverFirst: true,
        ),
      );

      final leftFinder = find.text('Da recuperare (2)');
      final rightFinder = find.text('In regola (1)');
      expect(leftFinder, findsOneWidget);
      expect(rightFinder, findsOneWidget);
      expect(tester.getTopLeft(leftFinder).dx,
          lessThan(tester.getTopLeft(rightFinder).dx));
      expect(find.textContaining('M7: 3h P'), findsOneWidget);
      expect(find.byType(ActionChip), findsNothing);
    });

    testWidgets('stretto (360×700, 1.35x): impila in verticale senza overflow',
        (tester) async {
      await pumpScaled(
        tester,
        size: const Size(360, 700),
        child: CourseAttendancePanels(
          course: course,
          attendees: [a1, a2, a3],
          allLessons: lessons,
          typeInfo: _fakeTypeInfo,
          attendanceService: fakeAtt,
          refService: fakeRef,
          toRecoverFirst: true,
        ),
      );
      expect(find.text('Da recuperare (2)'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('In regola (1)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('In regola (1)'), findsOneWidget);
    });
  });

  group('CertificatesTab (barra emissione in cima separata dal registro)', () {
    final course = _fakeCourse();
    final a1 = _fakeUser('att1', 'Marco', 'Bianchi');
    final a2 = _fakeUser('att2', 'Luca', 'Rossi');
    final a3 = _fakeUser('att3', 'Giulia', 'Verdi');

    final passed = <String, List<(String, String, DateTime)>>{
      a1.id: [
        ('1', 'Matematica', DateTime(2026, 3, 1)),
        ('7', 'Pratiche di manutenzione', DateTime(2026, 4, 15)),
      ],
      a2.id: [
        ('1', 'Matematica', DateTime(2026, 3, 1)),
      ],
      a3.id: const [],
    };

    final certs = [
      {
        'id': 'c1',
        'number': '001/2026',
        'year': 2026,
        'seq': 1,
        'type': 'ES-05',
        'course_id': course.id,
        'course_title': course.title,
        'attendee_id': a2.id,
        'name': 'LUCA ROSSI',
        'birth': '1 January 2000, Viterbo',
        'modules': [
          {'code': '1', 'title': 'Matematica', 'date': '2026-03-01'},
        ],
        'issued_at': '2026-03-10',
        'issued_by': 'tm1',
      },
      {
        'id': 'c0',
        'number': '002/2026',
        'year': 2026,
        'seq': 2,
        'type': 'ES-04',
        'course_id': course.id,
        'course_title': course.title,
        'attendee_id': a1.id,
        'name': 'MARCO BIANCHI',
        'birth': '5 May 1999, Roma',
        'modules': [
          {'code': '1', 'title': 'Matematica', 'date': '2026-03-01'},
          {'code': '7', 'title': 'Pratiche di manutenzione', 'date': '2026-04-15'},
        ],
        'issued_at': '2026-04-20',
        'issued_by': 'tm1',
        'revoked_at': '2026-04-22',
      },
    ];

    testWidgets('desktop (1342×700, 1.35x): barra ES-04/ES-05 in cima, registro e idoneità separati',
        (tester) async {
      final fakeCerts = _FakeCertificateService(
        certs: certs,
        passedByAttendee: passed,
      );
      await pumpScaled(
        tester,
        size: const Size(1342, 700),
        child: CertificatesTab(
          course: course,
          modules: _fakeModules,
          attendees: [a1, a2, a3],
          issuedBy: 'tm1',
          certificateService: fakeCerts,
          referenceService: _FakeReferenceService(),
          userService: _FakeUserService({a1.id: '5 May 1999, Roma'}),
        ),
      );

      // Comandi di emissione raggruppati in cima, una sola volta
      expect(find.text('Emissione certificati'), findsOneWidget);
      expect(find.text('Emetti ES-04'), findsOneWidget);
      expect(find.text('Emetti ES-05'), findsOneWidget);
      expect(find.text('Dati MTO'), findsOneWidget);

      // Pannelli registro e idoneità sotto la barra
      expect(find.text('Registro certificati (2)'), findsOneWidget);
      expect(find.text('Idoneità frequentatori (3)'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Emetti ES-04')).dy,
        lessThan(tester.getTopLeft(find.text('Registro certificati (2)')).dy),
      );

      // Righe del registro con azioni ristampa/revoca separate
      expect(find.text('001/2026'), findsOneWidget);
      expect(find.text('002/2026'), findsOneWidget);
      expect(find.text('Revocato'), findsOneWidget);
      expect(find.byTooltip('Ristampa PDF'), findsNWidgets(2));
      expect(find.byTooltip('Revoca certificato'), findsOneWidget);

      // Apri dialog ES-05 dalla barra e verifica validazione live del campo nascita
      await tester.tap(find.text('Emetti ES-05'));
      await tester.pumpAndSettle();
      expect(find.text('Emetti MTOE-ES-05 (esami di modulo)'), findsOneWidget);
      expect(find.text('Frequentatore'), findsOneWidget);
      expect(find.text('Data e luogo di nascita'), findsOneWidget);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();

      // Clicca un frequentatore per filtrare il registro
      await tester.tap(find.text('Rossi Luca').last);
      await tester.pumpAndSettle();
      expect(find.text('Registro certificati (1)'), findsOneWidget);
      expect(find.text('001/2026'), findsOneWidget);
      expect(find.text('002/2026'), findsNothing);
    });

    testWidgets('stretto (360×700, 1.35x): nessun overflow', (tester) async {
      final fakeCerts = _FakeCertificateService(
        certs: certs,
        passedByAttendee: passed,
      );
      await pumpScaled(
        tester,
        size: const Size(360, 700),
        child: CertificatesTab(
          course: course,
          modules: _fakeModules,
          attendees: [a1, a2, a3],
          issuedBy: 'tm1',
          certificateService: fakeCerts,
          referenceService: _FakeReferenceService(),
          userService: _FakeUserService(),
        ),
      );
      expect(find.text('Emetti ES-04'), findsOneWidget);
      expect(find.text('Emetti ES-05'), findsOneWidget);
    });
  });
}
