import 'package:corsi/models/user_models.dart';
import 'package:corsi/screens/master/currency_dashboard_widgets.dart';
import 'package:corsi/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AppUser _user(
  String id,
  String nome,
  String cognome, {
  bool goOverride = false,
  String? ojtKind,
  DateTime? daaExpiry,
  DateTime? currencyLostAt,
}) =>
    AppUser(
      id: id,
      nome: nome,
      cognome: cognome,
      role: 'instructor',
      goOverride: goOverride,
      ojtKind: ojtKind,
      daaExpiry: daaExpiry,
      currencyLostAt: currencyLostAt,
      createdAt: DateTime(2025, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

CurrencyRowData _row(
  AppUser u, {
  double teachH = 10,
  double profH = 40,
  bool goT = true,
  bool goP = true,
  bool goDaa = true,
  bool mtoeAcked = true,
  bool go = true,
  bool expiringSoon = false,
  bool lossPending = false,
  int bucket = 2,
  int? amendmentNumber,
}) =>
    CurrencyRowData(
      instr: u,
      teachH: teachH,
      profH: profH,
      goT: goT,
      goP: goP,
      goDaa: goDaa,
      mtoeAcked: mtoeAcked,
      go: go,
      expiringSoon: expiringSoon,
      lossPending: lossPending,
      bucket: bucket,
      amendmentNumber: amendmentNumber,
    );

void main() {
  group('initialsOf', () {
    test('estrae le iniziali da nome e cognome', () {
      expect(initialsOf('Mario', 'Rossi'), 'MR');
      expect(initialsOf('  anna ', ' bianchi '), 'AB');
      expect(initialsOf('', 'Verdi'), 'VE');
      expect(initialsOf('', ''), '?');
    });
  });

  group('classifyInstructorAttention e groupAttentionRows', () {
    test('esclude GO pienamente operativi e ordina per gravità e numerosità', () {
      final rows = [
        // GO sano: non entra nel pannello attenzione
        _row(_user('g1', 'Mario', 'Bianchi')),
        // 3 istruttori con aggiornamento < 35 h (severity 0, gruppo più numeroso)
        _row(_user('p1', 'Luca', 'Verdi'),
            profH: 20, goP: false, go: false, bucket: 0),
        _row(_user('p2', 'Paolo', 'Neri'),
            profH: 10, goP: false, go: false, bucket: 0),
        _row(_user('p3', 'Marco', 'Gialli'),
            profH: 30, goP: false, go: false, bucket: 0),
        // 1 istruttore bloccato solo da emendamento MTOE (severity 0)
        _row(_user('m1', 'Giulia', 'Conti'),
            mtoeAcked: false, go: false, bucket: 0, amendmentNumber: 4),
        // 1 perdita da validare (severity 0)
        _row(_user('l1', 'Andrea', 'Russo'),
            teachH: 2, goT: false, go: false, lossPending: true, bucket: 0),
        // 2 GO in scadenza (severity 1)
        _row(_user('e1', 'Elena', 'Greco'), expiringSoon: true, bucket: 1),
        _row(_user('e2', 'Sara', 'Marino'), expiringSoon: true, bucket: 1),
        // 1 DAAA M10 scaduto ma GO altri moduli (severity 1)
        _row(
          _user('d1', 'Fabio', 'Costa', daaExpiry: DateTime(2025, 6, 1)),
          goDaa: false,
          bucket: 2,
        ),
        // 1 NO GO con perdita già validata (severity 2)
        _row(
          _user('v1', 'Pietro', 'Fontana', currencyLostAt: DateTime(2025, 3, 10)),
          teachH: 0,
          profH: 0,
          goT: false,
          goP: false,
          go: false,
          bucket: 3,
        ),
      ];

      expect(classifyInstructorAttention(rows.first), isNull);

      final groups = groupAttentionRows(rows);
      expect(groups.map((g) => g.key).toList(), [
        'missing_prof', // severity 0, 3 persone (gruppo più numeroso prima)
        'mtoe_unacked', // severity 0, 1 persona (titolo "Emendamento 4...")
        'loss_pending', // severity 0, 1 persona (titolo "Perdita...")
        'expiring_soon', // severity 1, 2 persone
        'daa_expired', // severity 1, 1 persona
        'loss_validated', // severity 2, 1 persona
      ]);
      expect(groups.first.items.length, 3);
      expect(groups[1].title, contains('Emendamento 4'));
      expect(groups[4].badgeOfFirst, 'Solo M10');
    });
  });

  group('Widget cruscotto Stati di servizio (1366×768 e stretto con textScaler 1.35)', () {
    Future<void> pumpLayout(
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

    testWidgets('layout desktop 1260×720: KPI, griglia e pannello attenzione senza overflow',
        (tester) async {
      final rows = [
        _row(_user('1', 'Alessandro', 'Materni', goOverride: true, ojtKind: 'iniziale')),
        _row(_user('2', 'Massimiliano', 'Santangelo'),
            mtoeAcked: false, go: false, bucket: 0, amendmentNumber: 3),
        _row(_user('3', 'Gianmarco', 'Della Rocca', daaExpiry: DateTime(2025, 1, 1)),
            goDaa: false, bucket: 2),
        _row(_user('4', 'Francesco', 'Rossi'),
            teachH: 3, profH: 20, goT: false, goP: false, go: false, lossPending: true, bucket: 0),
        _row(_user('5', 'Roberto', 'Esposito'), expiringSoon: true, bucket: 1),
      ];
      final groups = groupAttentionRows(rows);
      AppUser? tapped;

      await pumpLayout(
        tester,
        size: const Size(1260, 720),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: CurrencyKpiCard(
                        title: 'Da validare',
                        subtitle: '2 agg. · 1 MAML',
                        value: '3',
                        icon: Icons.pending_actions,
                        accent: kWarning,
                        onTap: () {},
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: CurrencyKpiCard(
                        title: 'Attenzione',
                        subtitle: '2 NO GO · 1 in scad.',
                        value: '4',
                        icon: Icons.warning_amber_rounded,
                        accent: kError,
                        onTap: () {},
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: CurrencyKpiCard(
                        title: 'GO operativi',
                        subtitle: '60% · 1 aff.',
                        value: '3',
                        icon: Icons.check_circle_outline,
                        accent: kAccent,
                        onTap: () {},
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: CurrencyKpiCard(
                        title: 'Istruttori',
                        subtitle: '5 attivi',
                        value: '5',
                        icon: Icons.groups_outlined,
                        accent: kPrimary,
                        onTap: () {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: GridView.builder(
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 126,
                          childAspectRatio: 0.94,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                        itemCount: rows.length,
                        itemBuilder: (_, i) => CurrencyStatusGridTile(
                          row: rows[i],
                          onTap: () => tapped = rows[i].instr,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    SizedBox(
                      width: 380,
                      child: ListView(
                        children: [
                          for (final g in groups) ...[
                            CurrencyAttentionGroupCard(
                              group: g,
                              onSelect: (u) => tapped = u,
                            ),
                            const SizedBox(height: 8),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Perdita currency da validare'), findsOneWidget);
      expect(find.text('Emendamento 3 MTOE non visionato'), findsOneWidget);

      // Tap su una riga del pannello attenzione apre il dettaglio istruttore
      await tester.tap(find.text('Rossi Francesco'));
      await tester.pump();
      expect(tapped?.id, '4');

      // Tap sull'intestazione del gruppo lo collassa
      await tester.tap(find.text('Perdita currency da validare'));
      await tester.pump();
      expect(find.text('Rossi Francesco'), findsNothing);
    });

    testWidgets('layout stretto 380×760: card e gruppi senza overflow',
        (tester) async {
      final rows = [
        _row(_user('1', 'Massimiliano', 'Della Torre'),
            teachH: 2, goT: false, go: false, bucket: 0),
        _row(_user('2', 'Alessandro', 'Bianchi'), expiringSoon: true, bucket: 1),
      ];
      final groups = groupAttentionRows(rows);

      await pumpLayout(
        tester,
        size: const Size(380, 760),
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: CurrencyKpiCard(
                      title: 'Da validare',
                      subtitle: 'Tutto in ordine',
                      value: '0',
                      icon: Icons.pending_actions,
                      accent: kTextDim,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: CurrencyKpiCard(
                      title: 'Attenzione',
                      subtitle: '1 NO GO · 1 scad.',
                      value: '2',
                      icon: Icons.warning_amber_rounded,
                      accent: kError,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                CurrencyFilterPill(
                  label: 'Tutti (2)',
                  selected: true,
                  color: kPrimary,
                  onTap: () {},
                ),
                CurrencyFilterPill(
                  label: 'NO GO (1)',
                  selected: false,
                  color: kError,
                  onTap: () {},
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final g in groups) ...[
              CurrencyAttentionGroupCard(group: g, onSelect: (_) {}),
              const SizedBox(height: 8),
            ],
          ],
        ),
      );

      expect(tester.takeException(), isNull);
    });
  });
}

extension on AttentionGroup {
  String get badgeOfFirst => items.first.badge;
}
