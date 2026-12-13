import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/reference_models.dart';
import '../../models/user_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/amc_docx_export.dart';
import '../../services/amc_service.dart';
import '../../services/conferimento.dart';
import '../../services/gh_db_service.dart';
import '../../services/grade_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/reference_service.dart';
import '../../services/schedule_service.dart';
import '../../services/user_service.dart';
import '../../theme.dart';
import '../../utils/pdf_download.dart';
import '../../utils/snackbar.dart';
import 'amc_widgets.dart';

class AmcTab extends ConsumerStatefulWidget {
  const AmcTab({super.key});
  @override
  ConsumerState<AmcTab> createState() => _AmcTabState();
}

class _AmcTabState extends ConsumerState<AmcTab>
    with SingleTickerProviderStateMixin {
  final _userService        = UserService();
  final _db                 = GhDbService();
  final _referenceService   = ReferenceService();
  final _gradeService       = GradeService();
  late final TabController _tabs = TabController(length: 2, vsync: this);

  final _searchCtrl = TextEditingController();
  String _search = '';
  bool _onlyGo = true; // false = tutti gli istruttori, true = solo i GO
  String? _selectedModule;
  bool _onlyAtRisk = false;
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_onTabChanged);
    _searchCtrl.addListener(() => setState(() => _search = _searchCtrl.text));
  }

  void _onTabChanged() {
    if (_tabIndex == _tabs.index) return;
    setState(() {
      _tabIndex = _tabs.index;
      if (_selectedModule != null) {
        final nextGrid = _grid(_tabIndex == 0);
        final hasMod =
            nextGrid.keys.any((c) => amcModuleKey(c) == _selectedModule);
        if (!hasMod) _selectedModule = null;
      }
    });
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChanged);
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

  Future<void> _reload() async {
    await ref.read(authProvider).reloadDb();
    setState(() {});
  }

  // ── Dati AMC ──────────────────────────────────────────────────────────────
  Map<String, List<String>> _grid(bool theory) {
    final key = theory ? 'theoryGrid' : 'practiceGrid';
    final raw = _db.amcData[key] as Map<String, dynamic>? ?? {};
    return raw.map((k, v) => MapEntry(k, List<String>.from(v as List)));
  }

  Map<String, String> _submoduleNames() {
    final fromAmc = Map<String, String>.from(_db.amcData['submoduleNames'] as Map? ?? {});
    if (fromAmc.isNotEmpty) return fromAmc;
    // Build from reference.json as fallback
    final result = <String, String>{};
    for (final ct in _referenceService.getCourseTypes()) {
      for (final m in ct.modules) {
        for (final s in m.submodules) {
          result[s.code] = s.name;
        }
      }
    }
    return result;
  }

  Map<String, String> _moduleNames() {
    final result = <String, String>{};
    for (final ct in _referenceService.getCourseTypes()) {
      for (final m in ct.modules) {
        result.putIfAbsent(m.displayCode.toUpperCase(), () => m.name);
      }
    }
    return result;
  }

  Map<String, AppUser> _uidToUser() =>
      {for (final u in _userService.getAllUsers()) u.id: u};

  List<String> _sortedCodes(Map<String, List<String>> grid) {
    return grid.keys.toList()..sort(Conferimento.compareCode);
  }

  void _handlePrintAction(
    AmcPrintAction action,
    Map<String, AppUser> uidToUser,
    Set<String> goUids,
    Set<String> goUidsM10,
  ) {
    switch (action) {
      case AmcPrintAction.al04:
        _printPersonnel(uidToUser, goUids, goUidsM10);
      case AmcPrintAction.conferimenti:
        _printConferimenti();
      case AmcPrintAction.criteriaDocx:
        AmcDocxExport.download(
          _referenceService.amcQualifications(),
          _referenceService.amcRuleMap(true),
          _referenceService.amcRuleMap(false),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final uidToUser  = _uidToUser();
    final subNames   = _submoduleNames();
    final modNames   = _moduleNames();
    final now        = DateTime.now();
    final goUids     = <String>{
      for (final u in uidToUser.values) if (_gradeService.isGo(u, now: now)) u.id
    };
    final goUidsM10  = <String>{
      for (final u in uidToUser.values)
        if (_gradeService.isGo(u, now: now, moduleNumber: 10)) u.id
    };

    final theoryVm = computeAmcView(
      grid: _grid(true),
      uidToUser: uidToUser,
      subNames: subNames,
      moduleNames: modNames,
      goUids: goUids,
      goUidsM10: goUidsM10,
      onlyGo: _onlyGo,
      search: _search,
      selectedModule: _selectedModule,
      onlyAtRisk: _onlyAtRisk,
    );
    final practiceVm = computeAmcView(
      grid: _grid(false),
      uidToUser: uidToUser,
      subNames: subNames,
      moduleNames: modNames,
      goUids: goUids,
      goUidsM10: goUidsM10,
      onlyGo: _onlyGo,
      search: _search,
      selectedModule: _selectedModule,
      onlyAtRisk: _onlyAtRisk,
    );
    final activeVm = _tabIndex == 0 ? theoryVm : practiceVm;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Intestazione unica: titolo, TabBar, Stampe ▾, Criteri, Ricarica ──
        AmcHeaderBar(
          tabs: _tabs,
          onlyGo: _onlyGo,
          onPrintAction: (a) => _handlePrintAction(a, uidToUser, goUids, goUidsM10),
          onEditRules: _editRules,
          onReload: _reload,
        ),
        // ── Ricerca unificata, alert scoperture, toggle GO e pillole modulo ──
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
                vm: theoryVm,
                uidToUser: uidToUser,
                moduleNames: modNames,
                onlyGo: _onlyGo,
                onlyAtRisk: _onlyAtRisk,
                onShowAllInstructors: () => setState(() => _onlyGo = false),
                onClearFilters: _clearFilters,
              ),
              AmcMatrixView(
                vm: practiceVm,
                uidToUser: uidToUser,
                moduleNames: modNames,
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

  /// Istruttori della riga secondo il filtro «Solo GO» (modulo 10: GO M10).
  List<String> _shown(String code, List<String> uids, Set<String> goUids,
      Set<String> goUidsM10) {
    if (!_onlyGo) return uids;
    final go = isAmcModule10(code) ? goUidsM10 : goUids;
    return uids.where(go.contains).toList();
  }

  Future<void> _printPersonnel(Map<String, AppUser> users, Set<String> goUids,
      Set<String> goUidsM10) async {
    Map<String, List<String>> shown(bool theory) {
      final grid = _grid(theory);
      return {
        for (final c in _sortedCodes(grid))
          c: _shown(c, grid[c]!, goUids, goUidsM10)
      };
    }

    try {
      await downloadPdf(
          await PdfExportService.al04Pdf(
            theory: shown(true),
            practice: shown(false),
            people: {for (final u in users.values) u.id: '${u.cognome.toUpperCase()} ${u.nome}'},
            rulesTheory: _referenceService.amcRuleMap(true),
            rulesPractice: _referenceService.amcRuleMap(false),
            quals: _referenceService.amcQualifications(),
            names: _submoduleNames(),
            filterInfo: _onlyGo ? 'Solo istruttori GO' : 'Tutti gli istruttori',
          ),
          'MTOE-AL-04_${DateFormat('yyyy-MM-dd').format(DateTime.now())}.pdf');
    } catch (e) {
      showAppError('Stampa elenco personale non riuscita: $e');
    }
  }

  /// Scrive una chiave di amc.json lasciando intatte le altre.
  Future<void> _saveAmcKey(String key, Object value) =>
      _db.saveAmc(Map<String, dynamic>.from(_db.amcData)..[key] = value);

  /// Gruppi firma del conferimento (TM propone, AM conferisce): righe libere.
  Future<(String, String)?> _editFirme(String tm, String am) {
    final tmCtrl = TextEditingController(text: tm);
    final amCtrl = TextEditingController(text: am);
    Widget field(String label, TextEditingController c, String hint) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: kTextDim, fontSize: 12)),
            const SizedBox(height: 4),
            TextField(
              controller: c,
              minLines: 2,
              maxLines: 4,
              style: const TextStyle(color: kText, fontSize: 13),
              decoration: InputDecoration(isDense: true, hintText: hint),
            ),
          ],
        );
    return showDialog<(String, String)>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Gruppi firma del conferimento'),
        content: SizedBox(
          width: 640,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            field('Propone: Training Manager', tmCtrl,
                'IL TRAINING MANAGER\nGrado Nome COGNOME'),
            const SizedBox(height: 14),
            field('Conferisce: Accountable Manager (Comandante)', amCtrl,
                'IL COMANDANTE\nGrado Nome COGNOME'),
            const SizedBox(height: 8),
            const Text('Una voce per riga: carica, poi grado e nome.',
                style: TextStyle(color: kTextDim, fontSize: 11)),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annulla')),
          ElevatedButton(
              onPressed: () =>
                  Navigator.pop(ctx, (tmCtrl.text.trim(), amCtrl.text.trim())),
              child: const Text('Salva')),
        ],
      ),
    );
  }

  /// Materie assegnate dall'AM: sottoinsieme di quelle insegnabili (griglia AMC).
  Future<(Set<String>, Set<String>)?> _editAssegnate(
    String who,
    List<String> teachT,
    List<String> teachP,
    Set<String> selT,
    Set<String> selP,
    Map<String, String> subNames,
  ) {
    final t = {...selT}, p = {...selP};
    return showDialog<(Set<String>, Set<String>)>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDlg) {
        List<Widget> section(String title, List<String> codes, Set<String> sel) {
          final bool? all = sel.isEmpty
              ? false
              : (sel.length == codes.length ? true : null);
          return [
            CheckboxListTile(
              tristate: true,
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: all,
              title: Text('$title  ${sel.length}/${codes.length}',
                  style: const TextStyle(
                      color: kText, fontSize: 13, fontWeight: FontWeight.w600)),
              onChanged: codes.isEmpty
                  ? null
                  : (_) => setDlg(
                      () => all == true ? sel.clear() : sel.addAll(codes)),
            ),
            if (codes.isEmpty)
              const Padding(
                padding: EdgeInsets.only(left: 24, bottom: 8),
                child: Text('Nessun sottomodulo insegnabile',
                    style: TextStyle(color: kTextDim, fontSize: 12)),
              ),
            for (final c in codes)
              CheckboxListTile(
                dense: true,
                contentPadding: const EdgeInsets.only(left: 24),
                controlAffinity: ListTileControlAffinity.leading,
                value: sel.contains(c),
                title: Text(
                  subNames[c] != null ? '$c  ${subNames[c]}' : c,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kText, fontSize: 12),
                ),
                onChanged: (v) =>
                    setDlg(() => v == true ? sel.add(c) : sel.remove(c)),
              ),
          ];
        }

        return AlertDialog(
          title: Text('Materie assegnate · $who',
              overflow: TextOverflow.ellipsis),
          content: SizedBox(
            width: wideDialogW(context, 560, 900),
            height: 520,
            child: ListView(children: [
              const Text(
                  "L'Accountable Manager assegna le materie tra quelle che "
                  "l'istruttore può insegnare secondo i criteri.",
                  style: TextStyle(color: kTextDim, fontSize: 11)),
              ...section('Teoria', teachT, t),
              const Divider(color: kBorder),
              ...section('Pratica', teachP, p),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Annulla')),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, (t, p)),
                child: const Text('Conferma')),
          ],
        );
      }),
    );
  }

  Future<void> _printConferimenti() async {
    final theoryGrid = _grid(true);
    final practiceGrid = _grid(false);
    final subNames = _submoduleNames();
    final firme = _db.amcData['conferimento_firme'] as Map? ?? const {};
    var firmaTm = (firme['tm'] as String?) ?? '';
    var firmaAm = (firme['am'] as String?) ?? '';
    final registro = _db.amcData['conferimenti'] as Map? ?? const {};

    final teachT = <String, List<String>>{};
    final teachP = <String, List<String>>{};
    for (final u in _userService.getAllUsers()) {
      teachT[u.id] = ConferimentoData.teachable(theoryGrid, u.id);
      teachP[u.id] = ConferimentoData.teachable(practiceGrid, u.id);
    }
    int nTeach(String uid) =>
        (teachT[uid]?.length ?? 0) + (teachP[uid]?.length ?? 0);
    // Direttori solo se nelle griglie: chi è anche istruttore ha un account dedicato.
    final instructors = _userService
        .getAllUsers()
        .where((u) =>
            u.userRole == UserRole.instructor ||
            (u.userRole == UserRole.courseDirector && nTeach(u.id) > 0))
        .toList()
      ..sort((a, b) {
        final c = a.cognome.toLowerCase().compareTo(b.cognome.toLowerCase());
        return c != 0 ? c : a.nome.toLowerCase().compareTo(b.nome.toLowerCase());
      });

    // Ultimo conferimento registrato, ristretto a ciò che oggi è insegnabile;
    // mai conferito = tutte le materie insegnabili.
    Set<String> initial(String uid, String key, List<String> teach) {
      final prev = (registro[uid] as Map?)?[key] as List?;
      return prev == null
          ? teach.toSet()
          : prev.whereType<String>().where(teach.contains).toSet();
    }

    final assT = {
      for (final u in instructors) u.id: initial(u.id, 'teoria', teachT[u.id]!)
    };
    final assP = {
      for (final u in instructors) u.id: initial(u.id, 'pratica', teachP[u.id]!)
    };

    final searchCtrl = TextEditingController();
    final selected = <String>{};
    var decorrenza = DateTime.now();
    final goIds = {for (final u in instructors) if (_gradeService.isGo(u)) u.id};
    var is03 = true, is04 = false, word = false, zip = false;
    Widget opt(String label, bool on, VoidCallback tap) => ChoiceChip(
          label: Text(label, style: const TextStyle(fontSize: 12)),
          selected: on,
          visualDensity: VisualDensity.compact,
          onSelected: (_) => tap(),
        );
    Widget group(String label, List<Widget> chips) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: const TextStyle(color: kTextDim, fontSize: 12)),
            const SizedBox(width: 6),
            for (final c in chips) Padding(padding: const EdgeInsets.only(right: 4), child: c),
          ],
        );

    final chosen = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final q = searchCtrl.text.trim().toLowerCase();
          final visible = q.isEmpty
              ? instructors
              : instructors
                  .where((u) =>
                      '${u.cognome} ${u.nome} ${u.mamlNumber ?? ''}'
                          .toLowerCase()
                          .contains(q))
                  .toList();
          final visSel = visible.where((u) => selected.contains(u.id)).length;
          final bool? allState = visible.isEmpty || visSel == 0
              ? false
              : (visSel == visible.length ? true : null);
          final firmeMancanti = firmaTm.isEmpty || firmaAm.isEmpty;

          return AlertDialog(
            title: const Text('Conferimenti e stati di servizio'),
            content: SizedBox(
              width: wideDialogW(context, 600),
              height: 600,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const Text('Decorrenza',
                        style: TextStyle(color: kTextDim, fontSize: 12)),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.event, size: 16),
                      label: Text(DateFormat('dd/MM/yyyy').format(decorrenza)),
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: ctx,
                          initialDate: decorrenza,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2040),
                        );
                        if (d != null) setDlg(() => decorrenza = d);
                      },
                    ),
                    const Spacer(),
                    Tooltip(
                      message: firmeMancanti
                          ? 'Gruppi firma non impostati: il modulo esce con le sole cariche'
                          : 'Propone:\n$firmaTm\n\nConferisce:\n$firmaAm',
                      child: OutlinedButton.icon(
                        icon: Icon(Icons.draw_outlined,
                            size: 16,
                            color: firmeMancanti ? kWarning : null),
                        label: Text('Gruppi firma',
                            style: TextStyle(
                                color: firmeMancanti ? kWarning : null)),
                        onPressed: () async {
                          final r = await _editFirme(firmaTm, firmaAm);
                          if (r == null) return;
                          setDlg(() {
                            firmaTm = r.$1;
                            firmaAm = r.$2;
                          });
                          try {
                            await _saveAmcKey('conferimento_firme',
                                {'tm': firmaTm, 'am': firmaAm});
                          } catch (e) {
                            showAppError('Gruppi firma non salvati: $e');
                          }
                        },
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Wrap(spacing: 16, runSpacing: 6, children: [
                    group('Moduli', [
                      FilterChip(
                        label: const Text('IS-03 conferimento', style: TextStyle(fontSize: 12)),
                        selected: is03,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) => setDlg(() => is03 = v),
                      ),
                      FilterChip(
                        label: const Text('IS-04 stato di servizio', style: TextStyle(fontSize: 12)),
                        selected: is04,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) => setDlg(() => is04 = v),
                      ),
                    ]),
                    group('Formato', [
                      opt('PDF', !word, () => setDlg(() => word = false)),
                      opt('Word', word, () => setDlg(() => word = true)),
                    ]),
                    group('File', [
                      opt('Unico', !zip, () => setDlg(() => zip = false)),
                      opt('Uno per istruttore (zip)', zip, () => setDlg(() => zip = true)),
                    ]),
                  ]),
                  const SizedBox(height: 10),
                  TextField(
                    controller: searchCtrl,
                    style: const TextStyle(color: kText, fontSize: 13),
                    onChanged: (_) => setDlg(() {}),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Cerca istruttore…',
                      prefixIcon:
                          const Icon(Icons.search, size: 18, color: kTextDim),
                      suffixIcon: searchCtrl.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear,
                                  size: 16, color: kTextDim),
                              onPressed: () {
                                searchCtrl.clear();
                                setDlg(() {});
                              },
                            ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  CheckboxListTile(
                    tristate: true,
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: allState,
                    title: Row(
                      children: [
                        const Flexible(
                          child: Text(
                            'Seleziona tutti',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: kText,
                                fontSize: 13,
                                fontWeight: FontWeight.w500),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${selected.length}/${instructors.length}',
                          style: const TextStyle(color: kTextDim, fontSize: 11),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => setDlg(() => selected
                            ..clear()
                            ..addAll(goIds)),
                          child: Text('Solo GO (${goIds.length})'),
                        ),
                      ],
                    ),
                    onChanged: visible.isEmpty
                        ? null
                        : (_) => setDlg(() {
                              if (allState == true) {
                                for (final u in visible) {
                                  selected.remove(u.id);
                                }
                              } else {
                                for (final u in visible) {
                                  selected.add(u.id);
                                }
                              }
                            }),
                  ),
                  const Divider(height: 1, color: kBorder),
                  Expanded(
                    child: visible.isEmpty
                        ? const Center(
                            child: Text('Nessun istruttore',
                                style: TextStyle(color: kTextDim)),
                          )
                        : ListView.builder(
                            itemCount: visible.length,
                            itemBuilder: (_, i) {
                              final u = visible[i];
                              final maml = (u.mamlNumber ?? '').trim();
                              final nAss =
                                  assT[u.id]!.length + assP[u.id]!.length;
                              final who = '${u.cognome} ${u.nome}'.trim();
                              return CheckboxListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                value: selected.contains(u.id),
                                secondary: IconButton(
                                  tooltip: 'Materie assegnate',
                                  icon: const Icon(Icons.tune,
                                      size: 18, color: kTextDim),
                                  onPressed: () async {
                                    final r = await _editAssegnate(
                                        who,
                                        teachT[u.id]!,
                                        teachP[u.id]!,
                                        assT[u.id]!,
                                        assP[u.id]!,
                                        subNames);
                                    if (r == null) return;
                                    setDlg(() {
                                      assT[u.id] = r.$1;
                                      assP[u.id] = r.$2;
                                    });
                                  },
                                ),
                                title: Text(
                                  who,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: kText,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500),
                                ),
                                subtitle: Text.rich(
                                  TextSpan(
                                    style: const TextStyle(
                                        color: kTextDim, fontSize: 11),
                                    children: [
                                      TextSpan(
                                        text: goIds.contains(u.id) ? 'GO' : 'NO GO',
                                        style: TextStyle(
                                            color: goIds.contains(u.id) ? kAccent : kError,
                                            fontWeight: FontWeight.w600),
                                      ),
                                      const TextSpan(text: ' · '),
                                      TextSpan(
                                        text: maml.isNotEmpty
                                            ? 'MAML $maml'
                                            : 'MAML mancante',
                                        style: maml.isEmpty
                                            ? const TextStyle(color: kWarning)
                                            : null,
                                      ),
                                      const TextSpan(text: ' · '),
                                      TextSpan(
                                        text:
                                            '$nAss/${nTeach(u.id)} sottomoduli assegnati',
                                        style: nAss == 0
                                            ? const TextStyle(color: kWarning)
                                            : null,
                                      ),
                                    ],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onChanged: (v) => setDlg(() {
                                  v == true
                                      ? selected.add(u.id)
                                      : selected.remove(u.id);
                                }),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Annulla'),
              ),
              ElevatedButton(
                onPressed: selected.isEmpty || !(is03 || is04)
                    ? null
                    : () => Navigator.pop(ctx, selected.toList()),
                child: Text('Scarica (${selected.length})'),
              ),
            ],
          );
        },
      ),
    );
    searchCtrl.dispose();
    if (chosen == null || chosen.isEmpty) return;

    List<String> sorted(Set<String> s) =>
        s.toList()..sort(Conferimento.compareCode);
    final chosenSet = chosen.toSet();
    // Registro: ultimo conferimento per istruttore (materie e decorrenza).
    // L'IS-04 stampato insieme legge già il conferimento nuovo.
    final reg = Map<String, dynamic>.from(
        _db.amcData['conferimenti'] as Map? ?? const {});
    if (is03) {
      final dec = DateFormat('yyyy-MM-dd').format(decorrenza);
      for (final uid in chosenSet) {
        reg[uid] = {
          'teoria': sorted(assT[uid]!),
          'pratica': sorted(assP[uid]!),
          'decorrenza': dec,
        };
      }
    }
    final qualMap = {for (final q in _referenceService.amcQualifications()) q.id: q};
    final users = {for (final u in _userService.getAllUsers()) u.id: u};
    final codes = [if (is03) 'MTOE-IS-03', if (is04) 'MTOE-IS-04'].join('_');
    final files = [
      for (final u in instructors)
        if (chosenSet.contains(u.id))
          ('${codes}_${u.cognome}_${u.nome}', [
            if (is03)
              PdfExportService.conferimentoSpec(
                  ConferimentoData.fromUser(u,
                      theoryCodes: sorted(assT[u.id]!),
                      practiceCodes: sorted(assP[u.id]!)),
                  decorrenza: DateFormat('dd/MM/yyyy').format(decorrenza),
                  firmaTm: firmaTm,
                  firmaAm: firmaAm),
            if (is04)
              PdfExportService.filledServiceRecord(
                u: u,
                gradeService: _gradeService,
                quals: [
                  for (final id in u.qualifications ?? const <String>[])
                    if (qualMap[id] case final q?) q
                ],
                users: users,
                conferimento: reg[u.id] as Map?,
              ),
          ]),
    ];
    try {
      await PdfExportService.downloadForms(files,
          word: word,
          zip: zip && files.length > 1,
          name: files.length == 1
              ? files.first.$1
              : '${codes}_${DateFormat('yyyy-MM-dd').format(DateTime.now())}');
    } catch (e) {
      showAppError('Stampa non riuscita: $e');
      return;
    }
    if (!is03) return;
    try {
      await _saveAmcKey('conferimenti', reg);
    } catch (e) {
      showAppError('Conferimenti stampati, registro non aggiornato: $e');
    }
  }

  // ── Editor criteri (reference.amcRules): sottomodulo × titolo/licenza ──
  Future<void> _editRules() async {
    final quals = [..._referenceService.amcQualifications()];
    var qualsChanged = false;
    final owners = <String, int>{}; // qualifica → istruttori che la possiedono
    for (final u in _userService.getAllUsers()) {
      for (final q in u.qualifications ?? const <String>[]) {
        owners[q] = (owners[q] ?? 0) + 1;
      }
    }
    final rules = {
      for (final t in [true, false])
        t: _referenceService
            .amcRuleMap(t)
            .map((k, v) => MapEntry(k, v.toSet())),
    };
    // sottomoduli dei programmi ancora senza criteri: righe vuote da compilare
    for (final ct in _referenceService.getCourseTypes()) {
      for (final m in ct.modules) {
        for (final s in m.submodules) {
          final c = ScheduleService.amcCode(s.code);
          if (s.theoryHours > 0) rules[true]!.putIfAbsent(c, () => {});
          if (s.practicalHours > 0) rules[false]!.putIfAbsent(c, () => {});
        }
      }
    }
    final names = _submoduleNames();
    final modNames = _moduleNames();
    var theory = true;
    var dirty = false; // modifiche non salvate: Annulla/Esc chiedono conferma
    var query = '';
    final hScrollCtrl = ScrollController();
    final searchCtrl = TextEditingController();

    // Aggiunge (q == null), modifica o elimina una colonna; true se cambiata.
    Future<bool> editCol(BuildContext ctx, AmcQualification? q) async {
      const kNew = '\u0000nuovo';
      final groups = {for (final x in quals) x.group}.toList();
      final label = TextEditingController(text: q?.label ?? '');
      final newGroup = TextEditingController();
      String? group = q?.group ?? (groups.isEmpty ? kNew : groups.first);
      var theoryOnly = q?.theoryOnly ?? false;
      String? copyFrom;
      final n = q == null ? 0 : owners[q.id] ?? 0;
      Widget lbl(String t) => Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Text(t, style: const TextStyle(color: kTextDim, fontSize: 12)),
          );
      final res = await showDialog<String>(
        context: ctx,
        builder: (c) => StatefulBuilder(builder: (c, set) => AlertDialog(
          title: Text(q == null ? 'Nuovo titolo/licenza' : 'Modifica colonna'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                lbl('Nome colonna (es. AW169)'),
                TextField(controller: label, autofocus: q == null),
                lbl('Gruppo'),
                DropdownButtonFormField<String>(
                  initialValue: group,
                  isExpanded: true,
                  items: [
                    for (final g in groups)
                      DropdownMenuItem(value: g, child: Text(g)),
                    const DropdownMenuItem(
                        value: kNew, child: Text('Nuovo gruppo…')),
                  ],
                  onChanged: (v) => set(() => group = v),
                ),
                if (group == kNew) ...[
                  lbl('Nome del nuovo gruppo (es. Categoria B1.3)'),
                  TextField(controller: newGroup),
                ],
                if (q == null) ...[
                  lbl('Copia i criteri da'),
                  DropdownButtonFormField<String?>(
                    initialValue: copyFrom,
                    isExpanded: true,
                    items: [
                      const DropdownMenuItem(
                          value: null, child: Text('Nessuna: colonna vuota')),
                      for (final x in quals)
                        DropdownMenuItem(
                          value: x.id,
                          child: Text(
                              '${x.group.replaceFirst('Categoria ', '')} · ${x.label}'),
                        ),
                    ],
                    onChanged: (v) => set(() => copyFrom = v),
                  ),
                ],
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: theoryOnly,
                  onChanged: (v) => set(() => theoryOnly = v ?? false),
                  title: const Text('Solo teoria (come lauree, SV, NAM)'),
                ),
                if (n > 0)
                  Text('La possiedono $n istruttori.',
                      style: const TextStyle(color: kTextDim, fontSize: 12)),
              ],
            ),
          ),
          actions: [
            if (q != null)
              TextButton(
                onPressed: () => Navigator.pop(c, 'delete'),
                child: const Text('Elimina', style: TextStyle(color: kError)),
              ),
            TextButton(
                onPressed: () => Navigator.pop(c), child: const Text('Annulla')),
            ElevatedButton(
                onPressed: () => Navigator.pop(c, 'save'),
                child: const Text('OK')),
          ],
        )),
      );
      if (res == null || !ctx.mounted) return false;

      if (res == 'delete') {
        final sure = await showDialog<bool>(
          context: ctx,
          builder: (c) => AlertDialog(
            title: Text('Eliminare la colonna «${q!.label}»?'),
            content: Text(n > 0
                ? '$n istruttori la possiedono: al salvataggio perdono i '
                    'sottomoduli che dipendono solo da questa colonna.'
                : 'Nessun istruttore la possiede.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Annulla')),
              ElevatedButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Elimina')),
            ],
          ),
        );
        if (sure != true) return false;
        quals.remove(q);
        for (final m in rules.values) {
          for (final set in m.values) {
            set.remove(q!.id);
          }
        }
        return true;
      }

      final l = label.text.trim();
      final g = (group == kNew ? newGroup.text : group ?? '').trim();
      if (l.isEmpty || g.isEmpty) {
        showAppError('Nome colonna e gruppo sono obbligatori');
        return false;
      }
      // i gruppi restano contigui: la colonna va in coda al suo gruppo
      void place(AmcQualification x) {
        final i = quals.lastIndexWhere((y) => y.group == x.group);
        quals.insert(i < 0 ? quals.length : i + 1, x);
      }

      final String id;
      if (q != null) {
        id = q.id;
        final i = quals.indexOf(q);
        quals.removeAt(i);
        final nq = AmcQualification(
            id: id, label: l, group: g, theoryOnly: theoryOnly);
        g == q.group ? quals.insert(i, nq) : place(nq);
      } else {
        // id da gruppo + nome (es. b1.3_aw169), univoco
        String slug(String t) =>
            t.toLowerCase().replaceAll(RegExp(r'[^a-z0-9.]'), '');
        final base = '${slug(g.replaceFirst('Categoria ', ''))}_${slug(l)}';
        var nid = base;
        for (var k = 2; quals.any((x) => x.id == nid); k++) {
          nid = '${base}_$k';
        }
        id = nid;
        place(AmcQualification(
            id: id, label: l, group: g, theoryOnly: theoryOnly));
        if (copyFrom != null) {
          for (final e in rules.entries) {
            for (final set in e.value.values) {
              if (set.contains(copyFrom)) set.add(id);
            }
          }
        }
      }
      if (theoryOnly) {
        for (final set in rules[false]!.values) {
          set.remove(id);
        }
      }
      return true;
    }

    Future<void> cancel(BuildContext ctx) async {
      final drop = !dirty ||
          await showDialog<bool>(
                context: ctx,
                builder: (c) => AlertDialog(
                  title: const Text('Uscire senza salvare?'),
                  content: const Text(
                      'Le modifiche ai criteri e alle colonne andranno perse.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(c, false),
                        child: const Text('Continua a modificare')),
                    ElevatedButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('Esci senza salvare')),
                  ],
                ),
              ) ==
              true;
      if (drop && ctx.mounted) Navigator.pop(ctx, false);
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final r = rules[theory]!;
        final needle = normalizeAmcSearch(query);
        final codes = r.keys
            .where((c) =>
                needle.isEmpty ||
                normalizeAmcSearch('$c ${names[c] ?? ''}').contains(needle))
            .toList()
          ..sort(Conferimento.compareCode);
        final cols =
            theory ? quals : quals.where((q) => !q.theoryOnly).toList();
        // Intestazione gruppi (Laurea, B1.1, ... B2, Altro)
        final groups = <(String, int)>[];
        for (final q in cols) {
          final g = q.group.replaceFirst('Categoria ', '');
          if (groups.isNotEmpty && groups.last.$1 == g) {
            groups.last = (g, groups.last.$2 + 1);
          } else {
            groups.add((g, 1));
          }
        }
        return PopScope(
          canPop: !dirty,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) cancel(ctx);
          },
          child: AlertDialog(
          insetPadding: const EdgeInsets.all(16),
          title: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Criteri di assegnazione delle materie'),
              for (final t in [true, false])
                ChoiceChip(
                  label: Text(t ? 'Teoria' : 'Pratica'),
                  selected: theory == t,
                  onSelected: (_) {
                    if (hScrollCtrl.hasClients) hScrollCtrl.jumpTo(0);
                    setD(() => theory = t);
                  },
                ),
              SizedBox(
                width: 300,
                child: TextField(
                  controller: searchCtrl,
                  style: const TextStyle(fontSize: 14),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search, size: 18),
                    hintText: 'Cerca codice o nome (es. 12.14, landing)',
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () => setD(() {
                              searchCtrl.clear();
                              query = '';
                            }),
                          ),
                  ),
                  onChanged: (v) => setD(() => query = v),
                ),
              ),
              if (dirty)
                const Text('Modifiche non salvate',
                    style: TextStyle(
                        color: kWarning,
                        fontSize: 13,
                        fontWeight: FontWeight.bold)),
            ],
          ),
          content: SizedBox(
            width: MediaQuery.sizeOf(ctx).width,
            height: MediaQuery.sizeOf(ctx).height * 0.8,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Riquadro blu = chi ha quel titolo o licenza può insegnare il '
                  'sottomodulo. Tocca un riquadro per aggiungerlo o toglierlo; '
                  'tocca il nome di una colonna per rinominarla, spostarla o '
                  'eliminarla. N = titoli abilitati per riga (0 = nessun criterio).'
                  '${theory ? '' : ' In pratica non compaiono lauree, SV e NAM (solo teoria).'}',
                  style: const TextStyle(color: kTextDim, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: AmcRulesTable(
                    codes: codes,
                    cols: cols,
                    groups: groups,
                    rules: r,
                    names: names,
                    moduleNames: modNames,
                    horizontalController: hScrollCtrl,
                    onToggleCell: (code, qId) => setD(() {
                      final set = r[code]!;
                      set.contains(qId) ? set.remove(qId) : set.add(qId);
                      dirty = true;
                    }),
                    onTapColumn: (q) async {
                      if (await editCol(ctx, q)) {
                        setD(() => qualsChanged = dirty = true);
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Aggiungi titolo/licenza'),
              onPressed: () async {
                if (await editCol(ctx, null)) {
                  setD(() => qualsChanged = dirty = true);
                }
              },
            ),
            TextButton(
                onPressed: () => cancel(ctx), child: const Text('Annulla')),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Salva e ricalcola griglie')),
          ],
        ));
      }),
    );
    hScrollCtrl.dispose();
    searchCtrl.dispose();
    if (ok != true) return;

    // righe lasciate vuote non diventano criteri (svuoterebbero la griglia)
    Map<String, List<String>> out(Map<String, Set<String>> m) => {
          for (final e in m.entries)
            if (e.value.isNotEmpty)
              e.key: [for (final q in quals) if (e.value.contains(q.id)) q.id],
        };
    try {
      await _referenceService.saveAmcRules(
          out(rules[true]!), out(rules[false]!),
          qualifications: qualsChanged ? quals : null);
      await AmcService().reapplyAll();
      showAppInfo('Criteri salvati, materie insegnabili ricalcolate');
    } catch (e) {
      showAppError('Salvataggio criteri non riuscito: $e');
    }
    if (mounted) setState(() {});
  }
}
