import 'package:corsi/models/reference_models.dart';
import 'package:corsi/models/user_models.dart';
import 'package:corsi/screens/master/currency_dashboard_widgets.dart';
import 'package:corsi/screens/master/users_master_detail_widgets.dart';
import 'package:corsi/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AppUser _fakeUser(
  String id,
  String nome,
  String cognome, {
  String role = 'instructor',
  String? username,
  String? email,
  String? mamlNumber,
  bool isActive = true,
  bool passwordResetRequested = false,
  bool goOverride = false,
  String? ojtKind,
  DateTime? daaExpiry,
  List<String>? qualifications,
}) =>
    AppUser(
      id: id,
      nome: nome,
      cognome: cognome,
      username: username ?? '${nome.toLowerCase()}.${cognome.toLowerCase()}',
      email: email,
      role: role,
      isActive: isActive,
      passwordResetRequested: passwordResetRequested,
      goOverride: goOverride,
      ojtKind: ojtKind,
      daaExpiry: daaExpiry,
      mamlNumber: mamlNumber,
      qualifications: qualifications,
      createdAt: DateTime(2025, 1, 10),
      updatedAt: DateTime(2026, 2, 1),
    );

const _fakeQuals = <AmcQualification>[
  AmcQualification(id: 'b1_3', label: 'Licenza B1.3', group: 'Licenze MAML'),
  AmcQualification(id: 'b2', label: 'Licenza B2', group: 'Licenze MAML'),
  AmcQualification(id: 'laurea_ing', label: 'Laurea Ingegneria', group: 'Titoli'),
  AmcQualification(id: 'corso_hf', label: 'Corso Human Factors', group: 'Corsi'),
];

({Set<String> theory, Set<String> practice}) _fakeTeachable(Set<String> quals) {
  final t = <String>{};
  final p = <String>{};
  if (quals.contains('b1_3')) {
    t.addAll({'6.1', '7.1', '12.1'});
    p.addAll({'7.1', '12.1'});
  }
  if (quals.contains('b2')) {
    t.addAll({'3.1', '4.1', '5.1'});
    p.addAll({'5.1'});
  }
  if (quals.contains('laurea_ing')) {
    t.addAll({'1.1', '2.1'});
  }
  if (quals.contains('corso_hf')) {
    t.add('9.1');
  }
  return (theory: t, practice: p);
}

void main() {
  final users = [
    _fakeUser(
      'u1',
      'Giulia',
      'Bianchi',
      role: 'admin_master',
      email: 'giulia.bianchi@esempio.test',
    ),
    _fakeUser(
      'u2',
      'Marco',
      'Verdi',
      role: 'course_director',
      mamlNumber: 'IT.EMAR66.000111',
    ),
    _fakeUser(
      'u3',
      'Luca',
      'Rossi',
      role: 'instructor',
      mamlNumber: 'IT.EMAR66.000222',
      qualifications: const ['b1_3'],
      daaExpiry: DateTime(2027, 6, 1),
    ),
    _fakeUser(
      'u4',
      'Sara',
      'Conti',
      role: 'instructor',
      passwordResetRequested: true,
      qualifications: const ['b2'],
      daaExpiry: DateTime(2025, 1, 1),
    ),
    _fakeUser(
      'u5',
      'Paolo',
      'Neri',
      role: 'attendee',
      isActive: false,
    ),
    _fakeUser(
      'u6',
      'Elena',
      'Gallo',
      role: 'attendee',
      passwordResetRequested: true,
    ),
  ];

  final goByUser = <String, InstructorGoSummary>{
    'u3': const InstructorGoSummary(
      isGo: true,
      teachH: 14,
      profH: 42,
      goT: true,
      goP: true,
      goDaa: true,
      mtoeAcked: true,
      theoryCodes: ['6.1', '7.1', '12.1'],
      practiceCodes: ['7.1', '12.1'],
    ),
    'u4': const InstructorGoSummary(
      isGo: false,
      teachH: 2,
      profH: 20,
      goT: false,
      goP: false,
      goDaa: false,
      mtoeAcked: false,
      amendmentNumber: 4,
      theoryCodes: ['3.1', '4.1', '5.1'],
      practiceCodes: ['5.1'],
    ),
  };

  group('filterAndSortUsers e pendingPasswordResets', () {
    test('mette in cima le richieste di reset e ordina alfabeticamente', () {
      final list = filterAndSortUsers(users, goByUser: goByUser);
      expect(list.map((u) => u.id).toList(), ['u4', 'u6', 'u1', 'u5', 'u3', 'u2']);

      final resets = pendingPasswordResets(users);
      expect(resets.map((u) => u.id).toList(), ['u4', 'u6']);
    });

    test('filtra per ricerca (nome, username, MAML), ruolo e stato', () {
      expect(
        filterAndSortUsers(users, search: '000222', goByUser: goByUser)
            .map((u) => u.id)
            .toList(),
        ['u3'],
      );
      expect(
        filterAndSortUsers(
          users,
          role: UserRole.instructor,
          status: UserStatusFilter.noGo,
          goByUser: goByUser,
        ).map((u) => u.id).toList(),
        ['u4'],
      );
      expect(
        filterAndSortUsers(
          users,
          status: UserStatusFilter.inactive,
          goByUser: goByUser,
        ).map((u) => u.id).toList(),
        ['u5'],
      );
      expect(
        filterAndSortUsers(
          users,
          status: UserStatusFilter.resetRequested,
          goByUser: goByUser,
        ).map((u) => u.id).toList(),
        ['u4', 'u6'],
      );
    });
  });

  group('Widget master-detail Utenti (desktop e stretto con textScaler 1.35)', () {
    Future<void> pumpApp(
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

    testWidgets(
      'desktop 1366×768: banner reset con Approva/Rifiuta, lista compatta e dettaglio con modifica inline e qualifiche AMC',
      (tester) async {
        AppUser selected = users[2]; // Rossi Luca (istruttore)
        String? approvedResetId;
        String? rejectedResetId;
        UserProfileDraft? savedDraft;
        Set<String>? savedQuals;
        var toggledActive = false;

        await pumpApp(
          tester,
          size: const Size(1366, 768),
          child: StatefulBuilder(
            builder: (context, setSt) {
              final resets = pendingPasswordResets(users);
              final filtered = filterAndSortUsers(users, goByUser: goByUser);
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 440,
                      child: Container(
                        decoration: BoxDecoration(
                          color: kSurface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: kBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(10),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  CurrencyFilterPill(
                                    label: 'Tutti (${users.length})',
                                    selected: true,
                                    color: kPrimary,
                                    onTap: () {},
                                  ),
                                  CurrencyFilterPill(
                                    label: 'Istruttore (2)',
                                    selected: false,
                                    color: kAccent,
                                    onTap: () {},
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                              child: PasswordResetBanner(
                                requests: resets,
                                onApprove: (u) => approvedResetId = u.id,
                                onReject: (u) => rejectedResetId = u.id,
                                onSelectUser: (u) => setSt(() => selected = u),
                              ),
                            ),
                            Expanded(
                              child: ListView.separated(
                                padding: const EdgeInsets.all(10),
                                itemCount: filtered.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 5),
                                itemBuilder: (_, i) => UserCompactTile(
                                  user: filtered[i],
                                  selected: selected.id == filtered[i].id,
                                  courses: filtered[i].userRole == UserRole.attendee
                                      ? const ['4° BTC']
                                      : const [],
                                  goSummary: goByUser[filtered[i].id],
                                  onTap: () =>
                                      setSt(() => selected = filtered[i]),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: UserDetailPanel(
                        key: ValueKey(selected.id),
                        user: selected,
                        allUsers: users,
                        courses: selected.userRole == UserRole.courseDirector
                            ? const ['4° BTC']
                            : const [],
                        goSummary: goByUser[selected.id],
                        allQualifications: _fakeQuals,
                        computeTeachable: _fakeTeachable,
                        onSaveProfile: (draft) async {
                          savedDraft = draft;
                          return true;
                        },
                        onSaveQualifications: (quals) async {
                          savedQuals = quals;
                          return true;
                        },
                        onApproveReset: () async =>
                            approvedResetId = selected.id,
                        onRejectReset: () async =>
                            rejectedResetId = selected.id,
                        onResetPassword: () async {},
                        onToggleActive: () async => toggledActive = true,
                        onDelete: () async {},
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.text('Richieste reset password'), findsOneWidget);
        expect(find.text('Abilitazioni e qualifiche AMC'), findsOneWidget);

        // Banner: Approva e Rifiuta diretti
        await tester.tap(find.text('Approva').first);
        await tester.pump();
        expect(approvedResetId, 'u4');

        await tester.tap(find.text('Rifiuta').first);
        await tester.pump();
        expect(rejectedResetId, 'u4');

        // Attiva/Disattiva dal pannello dettaglio
        await tester.tap(find.text('Disattiva'));
        await tester.pump();
        expect(toggledActive, isTrue);

        // Toggle chip AMC inline senza aprire finestre modali
        await tester.ensureVisible(find.text('Licenza B2'));
        await tester.tap(find.text('Licenza B2'));
        await tester.pump();
        expect(find.text('Salva qualifiche AMC'), findsOneWidget);
        await tester.ensureVisible(find.text('Salva qualifiche AMC'));
        await tester.tap(find.text('Salva qualifiche AMC'));
        await tester.pumpAndSettle();
        expect(savedQuals, {'b1_3', 'b2'});

        // Modifica anagrafica inline
        await tester.ensureVisible(find.text('Modifica'));
        await tester.tap(find.text('Modifica'));
        await tester.pump();
        expect(find.text('Modifica anagrafica'), findsOneWidget);
        await tester.ensureVisible(find.text('Salva modifiche'));
        await tester.tap(find.text('Salva modifiche'));
        await tester.pumpAndSettle();
        expect(savedDraft?.cognome, 'Rossi');
        expect(savedDraft?.nome, 'Luca');

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'desktop 1920×1080: anagrafica e qualifiche AMC affiancate nel pannello destro senza overflow',
      (tester) async {
        final instr = users[2]; // Rossi Luca
        await pumpApp(
          tester,
          size: const Size(1920, 1080),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 520,
                child: ListView(
                  padding: const EdgeInsets.all(10),
                  children: [
                    for (final u in users) ...[
                      UserCompactTile(
                        user: u,
                        selected: u.id == instr.id,
                        goSummary: goByUser[u.id],
                        onTap: () {},
                      ),
                      const SizedBox(height: 5),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: UserDetailPanel(
                  user: instr,
                  allUsers: users,
                  goSummary: goByUser[instr.id],
                  allQualifications: _fakeQuals,
                  computeTeachable: _fakeTeachable,
                  onSaveProfile: (_) async => true,
                  onSaveQualifications: (_) async => true,
                  onApproveReset: () async {},
                  onRejectReset: () async {},
                  onResetPassword: () async {},
                  onToggleActive: () async {},
                  onDelete: () async {},
                ),
              ),
            ],
          ),
        );

        expect(tester.takeException(), isNull);
        final anagRect = tester.getRect(find.text('Anagrafica e stato'));
        final amcRect = tester.getRect(find.text('Abilitazioni e qualifiche AMC'));
        // A 1920×1080 Anagrafica e AMC sono affiancate orizzontalmente.
        expect(amcRect.left, greaterThan(anagRect.right));
      },
    );

    testWidgets(
      'stretto 390×844: elenco + banner e pannello dettaglio in dialogo senza overflow',
      (tester) async {
        final instr = users[3]; // Conti Sara (NO GO + reset richiesto)
        var closed = false;

        await pumpApp(
          tester,
          size: const Size(390, 844),
          child: UserDetailPanel(
            user: instr,
            allUsers: users,
            goSummary: goByUser[instr.id],
            allQualifications: _fakeQuals,
            computeTeachable: _fakeTeachable,
            onClose: () => closed = true,
            onSaveProfile: (_) async => true,
            onSaveQualifications: (_) async => true,
            onApproveReset: () async {},
            onRejectReset: () async {},
            onResetPassword: () async {},
            onToggleActive: () async {},
            onDelete: () async {},
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.text('Richiesta di reset password in sospeso'), findsOneWidget);
        expect(find.text('NO GO'), findsWidgets);

        await tester.tap(find.byTooltip('Chiudi'));
        await tester.pump();
        expect(closed, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
