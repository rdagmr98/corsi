import 'package:corsi/models/reference_models.dart';
import 'package:corsi/models/user_models.dart';
import 'package:corsi/screens/master/amc_widgets.dart';
import 'package:corsi/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AppUser _instr(String id, String nome, String cognome) => AppUser(
      id: id,
      nome: nome,
      cognome: cognome,
      role: 'instructor',
      createdAt: DateTime(2025, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

/// Harness completo che collega AmcHeaderBar, AmcFilterStrip e AmcMatrixView
/// esattamente come fa AmcTab, senza dipendere da GhDbService o dart:html.
class _AmcTestHarness extends StatefulWidget {
  const _AmcTestHarness({
    required this.theoryGrid,
    required this.practiceGrid,
    required this.uidToUser,
    required this.subNames,
    required this.goUids,
    required this.goUidsM10,
    this.onPrint,
    this.onEditRules,
    this.onReload,
  });

  final Map<String, List<String>> theoryGrid;
  final Map<String, List<String>> practiceGrid;
  final Map<String, AppUser> uidToUser;
  final Map<String, String> subNames;
  final Set<String> goUids;
  final Set<String> goUidsM10;
  final ValueChanged<AmcPrintAction>? onPrint;
  final VoidCallback? onEditRules;
  final VoidCallback? onReload;

  @override
  State<_AmcTestHarness> createState() => _AmcTestHarnessState();
}

class _AmcTestHarnessState extends State<_AmcTestHarness>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final _searchCtrl = TextEditingController();
  String _search = '';
  bool _onlyGo = true;
  String? _selectedModule;
  bool _onlyAtRisk = false;
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_onTab);
    _searchCtrl.addListener(() => setState(() => _search = _searchCtrl.text));
  }

  void _onTab() {
    if (_tabIndex == _tabs.index) return;
    setState(() {
      _tabIndex = _tabs.index;
      if (_selectedModule != null) {
        final nextGrid = _tabIndex == 0 ? widget.theoryGrid : widget.practiceGrid;
        if (!nextGrid.keys.any((c) => amcModuleKey(c) == _selectedModule)) {
          _selectedModule = null;
        }
      }
    });
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTab);
    _tabs.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _searchCtrl.clear();
    setState(() {
      _search = '';
      _selectedModule = null;
      _onlyAtRisk = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tVm = computeAmcView(
      grid: widget.theoryGrid,
      uidToUser: widget.uidToUser,
      subNames: widget.subNames,
      goUids: widget.goUids,
      goUidsM10: widget.goUidsM10,
      onlyGo: _onlyGo,
      search: _search,
      selectedModule: _selectedModule,
      onlyAtRisk: _onlyAtRisk,
    );
    final pVm = computeAmcView(
      grid: widget.practiceGrid,
      uidToUser: widget.uidToUser,
      subNames: widget.subNames,
      goUids: widget.goUids,
      goUidsM10: widget.goUidsM10,
      onlyGo: _onlyGo,
      search: _search,
      selectedModule: _selectedModule,
      onlyAtRisk: _onlyAtRisk,
    );
    final activeVm = _tabIndex == 0 ? tVm : pVm;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AmcHeaderBar(
          tabs: _tabs,
          onlyGo: _onlyGo,
          onPrintAction: (a) => widget.onPrint?.call(a),
          onEditRules: () => widget.onEditRules?.call(),
          onReload: () => widget.onReload?.call(),
        ),
        AmcFilterStrip(
          vm: activeVm,
          searchCtrl: _searchCtrl,
          onlyGo: _onlyGo,
          onlyAtRisk: _onlyAtRisk,
          onToggleOnlyGo: () => setState(() => _onlyGo = !_onlyGo),
          onToggleOnlyAtRisk: () => setState(() => _onlyAtRisk = !_onlyAtRisk),
          onSelectModule: (m) => setState(() => _selectedModule = m),
          onClearSearch: () {
            _searchCtrl.clear();
            setState(() => _search = '');
          },
          onClearAll: _clearFilters,
        ),
        const Divider(height: 1, color: kBorder),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              AmcMatrixView(
                vm: tVm,
                uidToUser: widget.uidToUser,
                moduleNames: const {},
                onlyGo: _onlyGo,
                onlyAtRisk: _onlyAtRisk,
                onShowAllInstructors: () => setState(() => _onlyGo = false),
                onClearFilters: _clearFilters,
              ),
              AmcMatrixView(
                vm: pVm,
                uidToUser: widget.uidToUser,
                moduleNames: const {},
                onlyGo: _onlyGo,
                onlyAtRisk: _onlyAtRisk,
                onShowAllInstructors: () => setState(() => _onlyGo = false),
                onClearFilters: _clearFilters,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

void main() {
  final users = {
    'u1': _instr('u1', 'Mario', 'Rossi'),
    'u2': _instr('u2', 'Luca', 'Bianchi'),
    'u3': _instr('u3', 'Anna', 'De Luca'),
    'u4': _instr('u4', 'Nicolò', 'Verdi'), // NO GO
  };
  final goUids = {'u1', 'u2', 'u3'};
  final goUidsM10 = {'u1'}; // solo u1 ha DAAA valido per M10

  final theoryGrid = {
    '1.1': ['u1', 'u2'], // 2 GO (coperto)
    '10.1': ['u1', 'u2'], // M10: solo u1 è GO M10 → 1 solo GO (ambra)
    '11A.1': ['u4'], // 0 GO, 1 NO GO → scoperto (rosso)
    '12.2': <String>[], // 0 GO, 0 abilitati → scoperto (rosso)
    '17.1': ['u3'], // 1 solo GO (ambra)
  };
  final practiceGrid = {
    '7.1': ['u1', 'u2', 'u3'], // 3 GO (coperto)
    '12.2': ['u2'], // 1 solo GO (ambra)
  };
  final subNames = {
    '1.1': 'Aritmetica',
    '7.1': 'Sicurezza officina',
    '10.1': 'Normativa aeronautica',
    '11A.1': 'Aerodinamica velivolo',
    '12.2': 'Elettricità e rotore elicottero',
    '17.1': 'Eliche a passo variabile',
  };

  group('Logica computeAmcView e ricerca unificata', () {
    test('calcola moduli ordinati, scoperture 0/1 GO e regola DAAA su M10', () {
      final vm = computeAmcView(
        grid: theoryGrid,
        uidToUser: users,
        subNames: subNames,
        goUids: goUids,
        goUidsM10: goUidsM10,
        onlyGo: true,
        search: '',
        selectedModule: null,
        onlyAtRisk: false,
      );

      expect(vm.modules.map((m) => m.modKey).toList(),
          ['1', '10', '11A', '12', '17']);
      expect(vm.tabZeroGo, 2); // 11A.1 e 12.2
      expect(vm.tabOneGo, 2); // 10.1 (DAAA!) e 17.1
      expect(vm.tabRiskCount, 4);
      expect(vm.visibleRows.length, 5);

      final m10 = vm.visibleRows.firstWhere((r) => r.code == '10.1');
      expect(m10.goCount, 1);
      expect(m10.isSingleGo, isTrue);
      expect(m10.shownUids, ['u1']);

      final m11a = vm.visibleRows.firstWhere((r) => r.code == '11A.1');
      expect(m11a.isUncovered, isTrue);
      expect(m11a.shownUids, isEmpty);
      expect(m11a.allUids, ['u4']);
    });

    test('ricerca unificata trova sottomoduli (anche senza accenti) e cognomi istruttori', () {
      // Ricerca per nome sottomodulo senza accento
      final bySub = computeAmcView(
        grid: theoryGrid,
        uidToUser: users,
        subNames: subNames,
        goUids: goUids,
        goUidsM10: goUidsM10,
        onlyGo: true,
        search: 'elettricita',
        selectedModule: null,
        onlyAtRisk: false,
      );
      expect(bySub.visibleRows.map((r) => r.code).toList(), ['12.2']);

      // Ricerca per cognome istruttore GO
      final bySurname = computeAmcView(
        grid: theoryGrid,
        uidToUser: users,
        subNames: subNames,
        goUids: goUids,
        goUidsM10: goUidsM10,
        onlyGo: true,
        search: 'De Luca',
        selectedModule: null,
        onlyAtRisk: false,
      );
      expect(bySurname.visibleRows.map((r) => r.code).toList(), ['17.1']);

      // Ricerca di un istruttore NO GO con Solo GO attivo segnala hiddenOnlyByGoFilter
      final hiddenNoGo = computeAmcView(
        grid: theoryGrid,
        uidToUser: users,
        subNames: subNames,
        goUids: goUids,
        goUidsM10: goUidsM10,
        onlyGo: true,
        search: 'Verdi',
        selectedModule: null,
        onlyAtRisk: false,
      );
      expect(hiddenNoGo.visibleRows, isEmpty);
      expect(hiddenNoGo.hiddenOnlyByGoFilter, isTrue);

      // Con Tutti gli istruttori, Verdi compare e la riga resta classificata 0 GO
      final shownNoGo = computeAmcView(
        grid: theoryGrid,
        uidToUser: users,
        subNames: subNames,
        goUids: goUids,
        goUidsM10: goUidsM10,
        onlyGo: false,
        search: 'Verdi',
        selectedModule: null,
        onlyAtRisk: false,
      );
      expect(shownNoGo.visibleRows.map((r) => r.code).toList(), ['11A.1']);
      expect(shownNoGo.visibleRows.single.isUncovered, isTrue);
    });

    test('filtro Scoperti / 1 solo GO e filtro modulo si combinano', () {
      final onlyRisk = computeAmcView(
        grid: theoryGrid,
        uidToUser: users,
        subNames: subNames,
        goUids: goUids,
        goUidsM10: goUidsM10,
        onlyGo: true,
        search: '',
        selectedModule: null,
        onlyAtRisk: true,
      );
      expect(onlyRisk.visibleRows.map((r) => r.code).toList(),
          ['10.1', '11A.1', '12.2', '17.1']);

      final mod1 = computeAmcView(
        grid: theoryGrid,
        uidToUser: users,
        subNames: subNames,
        goUids: goUids,
        goUidsM10: goUidsM10,
        onlyGo: true,
        search: '',
        selectedModule: '1',
        onlyAtRisk: true,
      );
      expect(mod1.scopeRiskCount, 0);
      expect(mod1.visibleRows, isEmpty);
    });
  });

  group('Widget Tabella AMC (desktop 1260×720, 1920×1080 e stretto 420×760)', () {
    Future<void> pumpApp(
      WidgetTester tester, {
      required Size size,
      double textScale = 1.0,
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
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: w!,
          ),
          home: Scaffold(body: child),
        ),
      );
    }

    testWidgets('barra unica, Stampe ▾, pillole modulo, ricerca istruttore e alert a 1260×720 (textScaler 1.35)',
        (tester) async {
      final prints = <AmcPrintAction>[];
      var editedRules = false;
      var reloaded = false;

      await pumpApp(
        tester,
        size: const Size(1260, 720),
        textScale: 1.35,
        child: _AmcTestHarness(
          theoryGrid: theoryGrid,
          practiceGrid: practiceGrid,
          uidToUser: users,
          subNames: subNames,
          goUids: goUids,
          goUidsM10: goUidsM10,
          onPrint: prints.add,
          onEditRules: () => editedRules = true,
          onReload: () => reloaded = true,
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Personale insegnante'), findsOneWidget);
      expect(find.text('Teoria'), findsOneWidget);
      expect(find.text('Pratica'), findsOneWidget);
      expect(find.text('Stampe'), findsOneWidget);
      expect(find.text('Criteri'), findsOneWidget);
      expect(find.text('Scoperti / 1 solo GO (4)'), findsOneWidget);

      // Menu unico Stampe ▾ contiene tutte e 3 le stampe
      await tester.tap(find.text('Stampe'));
      await tester.pumpAndSettle();
      expect(find.text('Elenco personale (MTOE-AL-04)'), findsOneWidget);
      expect(find.text('Conferimenti e stati di servizio'), findsOneWidget);
      expect(find.text('Criteri di assegnazione (Word)'), findsOneWidget);
      await tester.tap(find.text('Elenco personale (MTOE-AL-04)'));
      await tester.pumpAndSettle();
      expect(prints, [AmcPrintAction.al04]);

      // Pulsante Criteri e Ricarica
      await tester.tap(find.text('Criteri'));
      await tester.pump();
      expect(editedRules, isTrue);

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      expect(reloaded, isTrue);

      // Pillola modulo M12 filtra solo il modulo 12
      await tester.tap(find.text('M12'));
      await tester.pump();
      expect(find.text('12.2'), findsOneWidget);
      expect(find.text('1.1'), findsNothing);
      expect(find.text('Scoperti / 1 solo GO (1)'), findsOneWidget);

      // Ripristina Tutti
      await tester.tap(find.text('Tutti'));
      await tester.pump();
      expect(find.text('1.1'), findsOneWidget);

      // Filtro rapido Scoperti / 1 solo GO esclude 1.1 (2 GO)
      await tester.tap(find.text('Scoperti / 1 solo GO (4)'));
      await tester.pump();
      expect(find.text('1.1'), findsNothing);
      expect(find.text('11A.1'), findsOneWidget);
      expect(find.text('17.1'), findsOneWidget);

      // Verifica bordi rosso (0 GO) e ambra (1 GO)
      final row0 = tester.widget<Container>(
        find.descendant(
          of: find.ancestor(of: find.text('11A.1'), matching: find.byType(AmcMatrixRow)),
          matching: find.byType(Container),
        ).first,
      );
      final dec0 = row0.decoration! as BoxDecoration;
      expect((dec0.border! as Border).top.color, kError.withValues(alpha: 0.80));

      final row1 = tester.widget<Container>(
        find.descendant(
          of: find.ancestor(of: find.text('17.1'), matching: find.byType(AmcMatrixRow)),
          matching: find.byType(Container),
        ).first,
      );
      final dec1 = row1.decoration! as BoxDecoration;
      expect((dec1.border! as Border).top.color, kWarning.withValues(alpha: 0.80));

      // Disattiva Scoperti e cerca per cognome istruttore GO ('Rossi'): evidenzia il chip
      await tester.tap(find.text('Scoperti / 1 solo GO (4)'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Rossi');
      await tester.pump();
      expect(find.text('1.1'), findsOneWidget);
      expect(find.text('17.1'), findsNothing);
      final rossiChip = tester.widget<Container>(
        find
            .ancestor(
              of: find
                  .descendant(
                    of: find.byType(AmcMatrixRow),
                    matching: find.text('Rossi'),
                  )
                  .first,
              matching: find.byType(Container),
            )
            .first,
      );
      expect(((rossiChip.decoration! as BoxDecoration).border! as Border).top.color, kPrimary);

      // Cerca per cognome istruttore NO GO ('Verdi')
      await tester.enterText(find.byType(TextField), 'Verdi');
      await tester.pump();
      expect(find.text('Mostra anche i NO GO'), findsOneWidget);
      await tester.tap(find.text('Mostra anche i NO GO'));
      await tester.pump();
      expect(find.text('11A.1'), findsOneWidget);

      // Passaggio a tab Pratica aggiorna pillole e conteggio rischi
      await tester.tap(find.text('Azzera'));
      await tester.pump();
      await tester.tap(find.text('Pratica'));
      await tester.pumpAndSettle();
      expect(find.text('M7'), findsOneWidget);
      expect(find.text('M1'), findsNothing);
      expect(find.text('Scoperti / 1 solo GO (1)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('desktop 1260×768 e 1816×1080 con 22 moduli: intestazione compatta e tutta larghezza',
        (tester) async {
      final fullGrid = {
        for (final mk in [
          '1', '2', '3', '4', '5', '6', '7', '8', '9', '10',
          '11A', '11B', '12', '13', '14', '15', '16', '17',
          '50', '51', '53', '54',
        ])
          '$mk.1': ['u1', 'u2'],
      };

      // 1366×768 (area utile 1260×768)
      await pumpApp(
        tester,
        size: const Size(1260, 768),
        child: _AmcTestHarness(
          theoryGrid: fullGrid,
          practiceGrid: practiceGrid,
          uidToUser: users,
          subNames: subNames,
          goUids: goUids,
          goUidsM10: goUidsM10,
        ),
      );
      expect(tester.takeException(), isNull);
      final headerH = tester.getSize(find.byType(AmcHeaderBar)).height;
      final filterH = tester.getSize(find.byType(AmcFilterStrip)).height;
      // Barra unica + filtri + tutte le 22 pillole modulo restano sotto 150 px
      expect(headerH, lessThan(65));
      expect(headerH + filterH, lessThan(150));

      // 1920×1080 (area utile 1816×1080): sfrutta tutta la larghezza della finestra
      await pumpApp(
        tester,
        size: const Size(1816, 1080),
        child: _AmcTestHarness(
          theoryGrid: fullGrid,
          practiceGrid: practiceGrid,
          uidToUser: users,
          subNames: subNames,
          goUids: goUids,
          goUidsM10: goUidsM10,
        ),
      );
      expect(tester.takeException(), isNull);
      final refreshRight = tester.getTopRight(find.byIcon(Icons.refresh)).dx;
      expect(refreshRight, greaterThan(1740));
    });

    testWidgets('layout stretto 420×760: nessun overflow', (tester) async {
      await pumpApp(
        tester,
        size: const Size(420, 760),
        child: _AmcTestHarness(
          theoryGrid: theoryGrid,
          practiceGrid: practiceGrid,
          uidToUser: users,
          subNames: subNames,
          goUids: goUids,
          goUidsM10: goUidsM10,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Personale insegnante'), findsOneWidget);
      expect(find.text('11A.1'), findsOneWidget);
    });

    testWidgets('AmcRulesTable: scroll orizzontale su finestra stretta 480×680 senza overflow',
        (tester) async {
      final quals = [
        for (var i = 0; i < 28; i++)
          AmcQualification(
            id: 'q$i',
            label: 'Qualifica $i',
            group: i < 10 ? 'Categoria B1.3' : 'Categoria B2',
          ),
      ];
      final rules = {
        '1.1': {'q0'},
        '12.2': {'q15'},
      };
      final hCtrl = ScrollController();
      addTearDown(hCtrl.dispose);

      await pumpApp(
        tester,
        size: const Size(480, 680),
        child: StatefulBuilder(builder: (context, setD) {
          return Center(
            child: AlertDialog(
              insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              title: const Text('Criteri AMC'),
              content: SizedBox(
                width: AmcRulesTable.leadWidth + quals.length * 26.0 + 24,
                height: 400,
                child: AmcRulesTable(
                  codes: const ['1.1', '12.2'],
                  cols: quals,
                  groups: const [('B1.3', 10), ('B2', 18)],
                  rules: rules,
                  names: subNames,
                  horizontalController: hCtrl,
                  onToggleCell: (code, qId) => setD(() {
                    final s = rules[code]!;
                    s.contains(qId) ? s.remove(qId) : s.add(qId);
                  }),
                ),
              ),
            ),
          );
        }),
      );

      expect(tester.takeException(), isNull);
      expect(hCtrl.hasClients, isTrue);
      expect(hCtrl.position.maxScrollExtent, greaterThan(400));

      // Scorre orizzontalmente fino in fondo senza errori e attiva una cella a destra
      hCtrl.jumpTo(hCtrl.position.maxScrollExtent);
      await tester.pump();
      expect(hCtrl.offset, greaterThan(400));
      expect(rules['1.1']!.contains('q27'), isFalse);
      // ultima colonna della prima riga ('1.1', 'q27')
      await tester.tap(find.byKey(const ValueKey('cell:1.1:q27')));
      await tester.pump();
      expect(rules['1.1']!.contains('q27'), isTrue);
      // intestazione per modulo e conteggio dei titoli abilitati per riga
      expect(find.textContaining('Modulo 12'), findsOneWidget);
      expect(find.text('2'), findsOneWidget); // 1.1: q0 + q27
      expect(tester.takeException(), isNull);
    });
  });
}
