import 'package:corsi/theme.dart';
import 'package:corsi/widgets/home_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Larghezza telefono stretto (320 px) con lo stesso TextScaler 1.35 dell'app.
Future<void> _pumpMobile(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(320, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.35)),
        child: c!,
      ),
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
          children: [child],
        ),
      ),
    ),
  );
}

void _expectNoOverflowOrCutText(WidgetTester tester) {
  expect(tester.takeException(), isNull);
  for (final p
      in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
    expect(p.didExceedMaxLines, isFalse, reason: p.text.toPlainText());
  }
}

void main() {
  testWidgets('currency istruttore GO + DAAA valida a 320px/1.35x',
      (tester) async {
    var teachTapped = 0;
    var profTapped = 0;

    await _pumpMobile(
      tester,
      InstructorCurrencySection(
        overallGo: true,
        statusColor: kAccent,
        teachHours: 219,
        teachOk: true,
        teachUntil: DateTime(2027, 12, 5),
        onTapTeach: () => teachTapped++,
        profHours: 42.5,
        profOk: true,
        profUntil: DateTime(2027, 8, 10),
        onTapProf: () => profTapped++,
        daaExpiry: DateTime(2027, 6, 30),
        daaOk: true,
      ),
    );

    _expectNoOverflowOrCutText(tester);
    expect(find.text('Currency'), findsOneWidget);
    expect(find.text('GO'), findsOneWidget);
    expect(find.text('219 h'), findsOneWidget);
    expect(find.text('42.5 h'), findsOneWidget);
    expect(find.text('Fino al 05/12/27'), findsOneWidget);
    expect(find.text('Fino al 10/08/27'), findsOneWidget);
    expect(find.text('DAAA · Modulo 10'), findsOneWidget);
    expect(find.text('Valida fino al 30/06/2027'), findsOneWidget);

    await tester.tap(find.text('Insegnamento'));
    await tester.tap(find.text('Aggiornamento'));
    expect(teachTapped, 1);
    expect(profTapped, 1);
  });

  testWidgets('currency istruttore NO GO + nota + DAAA scaduta a 320px/1.35x',
      (tester) async {
    await _pumpMobile(
      tester,
      InstructorCurrencySection(
        overallGo: false,
        statusColor: kError,
        statusNote: 'Emendamento MTOE da visionare · aggiornamento < 35 h',
        teachHours: 12,
        teachOk: true,
        teachUntil: DateTime(2027, 11, 15),
        onTapTeach: () {},
        profHours: 22.5,
        profOk: false,
        profUntil: null,
        onTapProf: () {},
        daaExpiry: DateTime(2026, 1, 15),
        daaOk: false,
      ),
    );

    _expectNoOverflowOrCutText(tester);
    expect(find.text('NO GO'), findsOneWidget);
    expect(
      find.text('Emendamento MTOE da visionare · aggiornamento < 35 h'),
      findsOneWidget,
    );
    expect(find.text('Mancano 12.5 h'), findsOneWidget);
    expect(find.text('Scaduta il 15/01/2026'), findsOneWidget);
  });

  testWidgets('currency istruttore deroga OJT senza DAAA a 320px/1.35x',
      (tester) async {
    await _pumpMobile(
      tester,
      InstructorCurrencySection(
        overallGo: true,
        statusColor: kAccent,
        statusNote: 'Deroga affiancamento attiva',
        teachHours: 2,
        teachOk: true,
        teachGrace: true,
        teachUntil: DateTime(2027, 6, 18),
        onTapTeach: () {},
        profHours: 10,
        profOk: true,
        profGrace: true,
        profUntil: null,
        onTapProf: () {},
        daaExpiry: null,
      ),
    );

    _expectNoOverflowOrCutText(tester);
    expect(find.text('Deroga affiancamento attiva'), findsOneWidget);
    expect(find.text('Deroga al 18/06/27'), findsOneWidget);
    expect(find.text('Deroga OJT attiva'), findsOneWidget);
    expect(find.text('DAAA · Modulo 10'), findsNothing);
  });

  testWidgets('situazione frequentatore in regola (toRecover = 0) a 320px/1.35x',
      (tester) async {
    var attTapped = 0;
    var gradesTapped = 0;

    await _pumpMobile(
      tester,
      AttendeeSituationSection(
        confirmed: 180,
        planned: 430,
        completion: 180 / 430,
        present: 177,
        absent: 3,
        recovered: 0,
        toRecover: 0,
        toRecoverP: 0,
        toRecoverT: 0,
        hasGrades: true,
        avg: 27.40,
        rank: 3,
        totalAttendees: 18,
        onTapAttendance: () => attTapped++,
        onTapGrades: () => gradesTapped++,
      ),
    );

    _expectNoOverflowOrCutText(tester);
    expect(find.text('Situazione'), findsOneWidget);
    expect(find.text('IN REGOLA'), findsOneWidget);
    expect(find.text('Avanzamento'), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);
    expect(find.text('180 / 430 h'), findsOneWidget);
    expect(find.text('Presenze 98%'), findsOneWidget);
    expect(find.text('3 h assenze su 180 h'), findsOneWidget);
    expect(find.text('Nessun recupero'), findsOneWidget);
    expect(find.text('Assenze da recuperare'), findsNothing);
    expect(find.text('27.40'), findsOneWidget);
    expect(find.text('3° su 18'), findsOneWidget);

    await tester.tap(find.text('Avanzamento'));
    await tester.tap(find.text('Voti'));
    expect(attTapped, 1);
    expect(gradesTapped, 1);
  });

  testWidgets(
      'situazione frequentatore con recuperi pratica (arancione) a 320px/1.35x',
      (tester) async {
    var attTapped = 0;

    await _pumpMobile(
      tester,
      AttendeeSituationSection(
        confirmed: 120,
        planned: 400,
        completion: 120 / 400,
        present: 117,
        absent: 3,
        recovered: 1,
        toRecover: 2,
        toRecoverP: 2,
        toRecoverT: 0,
        hasGrades: false,
        avg: 0,
        rank: 0,
        totalAttendees: 15,
        onTapAttendance: () => attTapped++,
        onTapGrades: () {},
      ),
    );

    _expectNoOverflowOrCutText(tester);
    expect(
      AttendeeRecoveryCard.colorFor(toRecover: 2, toRecoverT: 0),
      kWarning,
    );
    expect(find.text('RECUPERI'), findsOneWidget);
    expect(find.text('Assenze da recuperare'), findsOneWidget);
    expect(find.text('2 h pratica'), findsOneWidget);
    expect(find.text('2 h'), findsOneWidget);
    expect(find.text('117 h presenti su 120 h svolte'), findsOneWidget);
    expect(find.text('Nessun voto'), findsOneWidget);

    await tester.tap(find.text('Assenze da recuperare'));
    expect(attTapped, 1);
  });

  testWidgets(
      'situazione frequentatore con recuperi teoria+pratica (rosso) e media < 22.5 a 320px/1.35x',
      (tester) async {
    await _pumpMobile(
      tester,
      AttendeeSituationSection(
        confirmed: 200,
        planned: 430,
        completion: 200 / 430,
        present: 184,
        absent: 16,
        recovered: 5,
        toRecover: 8,
        toRecoverP: 5,
        toRecoverT: 3,
        hasGrades: true,
        avg: 20.75,
        rank: 14,
        totalAttendees: 18,
        onTapAttendance: () {},
        onTapGrades: () {},
      ),
    );

    _expectNoOverflowOrCutText(tester);
    expect(
      AttendeeRecoveryCard.colorFor(toRecover: 8, toRecoverT: 3),
      kError,
    );
    expect(find.text('Assenze da recuperare'), findsOneWidget);
    expect(find.text('5 h pratica · 3 h teoria'), findsOneWidget);
    expect(find.text('8 h'), findsOneWidget);
    expect(find.text('92%'), findsOneWidget);
    expect(find.text('16 h'), findsOneWidget);
    expect(find.text('5 h'), findsOneWidget);
    expect(find.text('20.75'), findsOneWidget);
    expect(find.text('Sotto 22.5'), findsOneWidget);
  });

  testWidgets('situazione frequentatore corso non ancora avviato a 320px/1.35x',
      (tester) async {
    await _pumpMobile(
      tester,
      AttendeeSituationSection(
        confirmed: 0,
        planned: 350,
        completion: 0,
        present: 0,
        absent: 0,
        recovered: 0,
        toRecover: 0,
        toRecoverP: 0,
        toRecoverT: 0,
        hasGrades: false,
        avg: 0,
        rank: 0,
        totalAttendees: 12,
        onTapAttendance: () {},
        onTapGrades: () {},
      ),
    );

    _expectNoOverflowOrCutText(tester);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('0 / 350 h'), findsOneWidget);
    expect(find.text('Nessuna lezione svolta'), findsOneWidget);
    expect(find.text('IN REGOLA'), findsNothing);
    expect(find.text('RECUPERI'), findsNothing);
    expect(find.text('Assenze da recuperare'), findsNothing);
  });
}
