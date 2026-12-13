import 'package:flutter/material.dart';
import '../../models/reference_models.dart';
import '../../models/user_models.dart';
import '../../services/conferimento.dart';
import '../../theme.dart';

/// Azioni di stampa nel menu «Stampe ▾» della Tabella AMC.
enum AmcPrintAction { al04, conferimenti, criteriaDocx }

/// Estrae la chiave modulo dal codice sottomodulo (es. «11a.3» → «11A», «5.12» → «5»).
String amcModuleKey(String code) {
  final trimmed = code.trim();
  final m = RegExp(r'^(\d+[A-Za-z]?)').firstMatch(trimmed);
  return (m?.group(1) ?? trimmed).toUpperCase();
}

/// True se il sottomodulo appartiene al Modulo 10 (soggetto a scadenza DAAA).
bool isAmcModule10(String code) => amcModuleKey(code) == '10';

/// Normalizza una stringa per la ricerca (minuscolo e vocali accentate italiane).
String normalizeAmcSearch(String input) {
  const from = 'àáèéìíòóùú';
  const to = 'aaeeiioouu';
  final low = input.trim().toLowerCase();
  if (low.isEmpty) return '';
  final buf = StringBuffer();
  for (var i = 0; i < low.length; i++) {
    final ch = low[i];
    final idx = from.indexOf(ch);
    buf.write(idx < 0 ? ch : to[idx]);
  }
  return buf.toString();
}

/// Verifica se un istruttore corrisponde alla query già normalizzata.
bool amcInstructorMatches(AppUser? user, String uid, String normQuery) {
  if (normQuery.isEmpty) return false;
  if (user == null) return normalizeAmcSearch(uid).contains(normQuery);
  final cog = normalizeAmcSearch(user.cognome);
  final nom = normalizeAmcSearch(user.nome);
  if (cog.contains(normQuery) || nom.contains(normQuery)) return true;
  return '$cog $nom'.contains(normQuery) || '$nom $cog'.contains(normQuery);
}

/// Riepilogo copertura di un singolo modulo nella scheda attiva (Teoria o Pratica).
class AmcModuleSummary {
  const AmcModuleSummary({
    required this.modKey,
    this.modName,
    required this.totalCount,
    required this.zeroGoCount,
    required this.oneGoCount,
  });

  final String modKey;
  final String? modName;
  final int totalCount;
  final int zeroGoCount;
  final int oneGoCount;

  int get riskCount => zeroGoCount + oneGoCount;
}

/// Riga calcolata della matrice AMC.
class AmcRowEntry {
  const AmcRowEntry({
    required this.code,
    required this.modKey,
    required this.subName,
    required this.allUids,
    required this.shownUids,
    required this.goSet,
    required this.goCount,
  });

  final String code;
  final String modKey;
  final String subName;
  final List<String> allUids;
  final List<String> shownUids;
  final Set<String> goSet;
  final int goCount;

  bool get isUncovered => goCount == 0;
  bool get isSingleGo => goCount == 1;
  bool get isAtRisk => goCount <= 1;
}

/// Stato derivato per la vista Tabella AMC (pillole modulo, alert scoperture, righe filtrate).
class AmcViewModel {
  const AmcViewModel({
    required this.modules,
    required this.effectiveModule,
    required this.totalInTab,
    required this.scopeZeroGo,
    required this.scopeOneGo,
    required this.tabZeroGo,
    required this.tabOneGo,
    required this.visibleRows,
    required this.hiddenOnlyByGoFilter,
    required this.normQuery,
    required this.rawQuery,
  });

  final List<AmcModuleSummary> modules;
  final String? effectiveModule;
  final int totalInTab;
  final int scopeZeroGo;
  final int scopeOneGo;
  final int tabZeroGo;
  final int tabOneGo;
  final List<AmcRowEntry> visibleRows;
  final bool hiddenOnlyByGoFilter;
  final String normQuery;
  final String rawQuery;

  int get scopeRiskCount => scopeZeroGo + scopeOneGo;
  int get tabRiskCount => tabZeroGo + tabOneGo;
}

/// Calcola riepiloghi modulo, conteggi scoperture e righe visibili per Teoria o Pratica.
AmcViewModel computeAmcView({
  required Map<String, List<String>> grid,
  required Map<String, AppUser> uidToUser,
  required Map<String, String> subNames,
  Map<String, String> moduleNames = const {},
  required Set<String> goUids,
  required Set<String> goUidsM10,
  required bool onlyGo,
  required String search,
  required String? selectedModule,
  required bool onlyAtRisk,
}) {
  final sortedCodes = grid.keys.toList()..sort(Conferimento.compareCode);
  final rawQuery = search.trim();
  final normQuery = normalizeAmcSearch(rawQuery);

  int compareUid(String a, String b, Set<String> goSet) {
    final aGo = goSet.contains(a);
    final bGo = goSet.contains(b);
    if (aGo != bGo) return aGo ? -1 : 1;
    final ua = uidToUser[a];
    final ub = uidToUser[b];
    final ca = (ua?.cognome ?? a).toLowerCase();
    final cb = (ub?.cognome ?? b).toLowerCase();
    final c = ca.compareTo(cb);
    if (c != 0) return c;
    return (ua?.nome ?? '').toLowerCase().compareTo((ub?.nome ?? '').toLowerCase());
  }

  final allRows = <AmcRowEntry>[];
  final modOrder = <String>[];
  final modTotal = <String, int>{};
  final modZero = <String, int>{};
  final modOne = <String, int>{};
  var tabZeroGo = 0;
  var tabOneGo = 0;

  for (final code in sortedCodes) {
    final modKey = amcModuleKey(code);
    final allUids = grid[code] ?? const <String>[];
    final goSet = isAmcModule10(code) ? goUidsM10 : goUids;
    final goCount = allUids.where(goSet.contains).length;
    final shownUids = (onlyGo ? allUids.where(goSet.contains) : allUids).toList()
      ..sort((a, b) => compareUid(a, b, goSet));

    if (!modTotal.containsKey(modKey)) {
      modOrder.add(modKey);
      modTotal[modKey] = 0;
      modZero[modKey] = 0;
      modOne[modKey] = 0;
    }
    modTotal[modKey] = modTotal[modKey]! + 1;
    if (goCount == 0) {
      modZero[modKey] = modZero[modKey]! + 1;
      tabZeroGo++;
    } else if (goCount == 1) {
      modOne[modKey] = modOne[modKey]! + 1;
      tabOneGo++;
    }

    allRows.add(AmcRowEntry(
      code: code,
      modKey: modKey,
      subName: subNames[code] ?? '',
      allUids: allUids,
      shownUids: shownUids,
      goSet: goSet,
      goCount: goCount,
    ));
  }

  final modules = [
    for (final mk in modOrder)
      AmcModuleSummary(
        modKey: mk,
        modName: moduleNames[mk] ?? Conferimento.moduleNames[mk],
        totalCount: modTotal[mk]!,
        zeroGoCount: modZero[mk]!,
        oneGoCount: modOne[mk]!,
      ),
  ];

  final effectiveModule =
      selectedModule != null && modTotal.containsKey(selectedModule)
          ? selectedModule
          : null;

  final scopeZeroGo =
      effectiveModule == null ? tabZeroGo : (modZero[effectiveModule] ?? 0);
  final scopeOneGo =
      effectiveModule == null ? tabOneGo : (modOne[effectiveModule] ?? 0);

  bool matchesRow(AmcRowEntry row, {required bool includeNoGo}) {
    if (effectiveModule != null && row.modKey != effectiveModule) return false;
    if (onlyAtRisk && !row.isAtRisk) return false;
    if (normQuery.isEmpty) return true;
    if (normalizeAmcSearch(row.code).contains(normQuery)) return true;
    if (normalizeAmcSearch(row.subName).contains(normQuery)) return true;
    final pool = includeNoGo ? row.allUids : row.shownUids;
    return pool.any((uid) => amcInstructorMatches(uidToUser[uid], uid, normQuery));
  }

  final visibleRows = [
    for (final row in allRows)
      if (matchesRow(row, includeNoGo: false)) row,
  ];

  final hiddenOnlyByGoFilter = visibleRows.isEmpty &&
      onlyGo &&
      normQuery.isNotEmpty &&
      allRows.any((r) => matchesRow(r, includeNoGo: true));

  return AmcViewModel(
    modules: modules,
    effectiveModule: effectiveModule,
    totalInTab: allRows.length,
    scopeZeroGo: scopeZeroGo,
    scopeOneGo: scopeOneGo,
    tabZeroGo: tabZeroGo,
    tabOneGo: tabOneGo,
    visibleRows: visibleRows,
    hiddenOnlyByGoFilter: hiddenOnlyByGoFilter,
    normQuery: normQuery,
    rawQuery: rawQuery,
  );
}

/// Barra superiore unificata: titolo, TabBar integrata (Teoria / Pratica),
/// menu unico «Stampe ▾», pulsante «Criteri» e ricarica.
class AmcHeaderBar extends StatelessWidget {
  const AmcHeaderBar({
    super.key,
    required this.tabs,
    required this.onlyGo,
    required this.onPrintAction,
    required this.onEditRules,
    required this.onReload,
  });

  final TabController tabs;
  final bool onlyGo;
  final ValueChanged<AmcPrintAction> onPrintAction;
  final VoidCallback onEditRules;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 6),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 8,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 8,
            children: [
              Text('Tabella AMC',
                  style: Theme.of(context).textTheme.titleLarge),
              Builder(builder: (context) {
                final scale =
                    MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.45);
                return Container(
                  width: 176 * scale,
                  height: 36,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: kSurface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: kBorder),
                  ),
                  child: TabBar(
                    controller: tabs,
                    dividerColor: Colors.transparent,
                    indicatorSize: TabBarIndicatorSize.tab,
                    indicator: BoxDecoration(
                      color: kPrimary.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: kPrimary.withValues(alpha: 0.65)),
                    ),
                    splashBorderRadius: BorderRadius.circular(7),
                    labelColor: kText,
                    unselectedLabelColor: kTextDim,
                    labelStyle: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w600),
                    unselectedLabelStyle: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w500),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                    tabs: const [
                      Tab(
                        height: 28,
                        child: Text('Teoria',
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      Tab(
                        height: 28,
                        child: Text('Pratica',
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              PopupMenuButton<AmcPrintAction>(
                tooltip: 'Stampe PDF e Word',
                offset: const Offset(0, 40),
                onSelected: onPrintAction,
                itemBuilder: (_) => [
                  _printItem(
                    value: AmcPrintAction.al04,
                    icon: Icons.groups_outlined,
                    iconColor: kPrimary,
                    title: 'Elenco personale (MTOE-AL-04)',
                    subtitle:
                        'PDF · istruttori mostrati (${onlyGo ? 'solo GO' : 'tutti'}) e criteri',
                  ),
                  _printItem(
                    value: AmcPrintAction.conferimenti,
                    icon: Icons.workspace_premium_outlined,
                    iconColor: kAccent,
                    title: 'Conferimenti (MTOE-IS-03)',
                    subtitle: 'PDF · una pagina per istruttore',
                  ),
                  _printItem(
                    value: AmcPrintAction.criteriaDocx,
                    icon: Icons.description_outlined,
                    iconColor: kTextDim,
                    title: 'Criteri AMC (DOCX)',
                    subtitle: 'Word · tabelle criteri Annesso MTOE 3.6',
                  ),
                ],
                child: Container(
                  height: 36,
                  constraints: const BoxConstraints(maxWidth: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: kSurface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: kBorder),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.print_outlined, size: 16, color: kText),
                      SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Stampe',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: kText,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      SizedBox(width: 2),
                      Icon(Icons.arrow_drop_down, size: 18, color: kTextDim),
                    ],
                  ),
                ),
              ),
              Tooltip(
                message: 'Modifica titoli e licenze richiesti per sottomodulo',
                child: OutlinedButton.icon(
                  onPressed: onEditRules,
                  icon: const Icon(Icons.rule, size: 16),
                  label: const Text('Criteri',
                      style:
                          TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kPrimary,
                    side: BorderSide(color: kPrimary.withValues(alpha: 0.65)),
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Ricarica',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                icon: const Icon(Icons.refresh, color: kTextDim, size: 20),
                onPressed: onReload,
              ),
            ],
          ),
        ],
      ),
    );
  }

  static PopupMenuItem<AmcPrintAction> _printItem({
    required AmcPrintAction value,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
  }) =>
      PopupMenuItem<AmcPrintAction>(
        value: value,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: 18, color: iconColor),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kText,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kTextDim, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

/// Fascia filtri: ricerca unificata (sottomodulo o cognome istruttore),
/// filtro rapido «Scoperti / 1 solo GO (N)», toggle Solo GO e pillole modulo.
class AmcFilterStrip extends StatelessWidget {
  const AmcFilterStrip({
    super.key,
    required this.vm,
    required this.searchCtrl,
    required this.onlyGo,
    required this.onlyAtRisk,
    required this.onToggleOnlyGo,
    required this.onToggleOnlyAtRisk,
    required this.onSelectModule,
    required this.onClearSearch,
    required this.onClearAll,
  });

  final AmcViewModel vm;
  final TextEditingController searchCtrl;
  final bool onlyGo;
  final bool onlyAtRisk;
  final VoidCallback onToggleOnlyGo;
  final VoidCallback onToggleOnlyAtRisk;
  final ValueChanged<String?> onSelectModule;
  final VoidCallback onClearSearch;
  final VoidCallback onClearAll;

  bool get _hasActiveFilters =>
      vm.effectiveModule != null || onlyAtRisk || vm.rawQuery.isNotEmpty;

  String _riskTooltip() {
    String fmt(int zero, int one) =>
        '${zero == 1 ? '1 scoperto (0 GO)' : '$zero scoperti (0 GO)'} · '
        '${one == 1 ? '1 con 1 solo GO' : '$one con 1 solo GO'}';
    final scope = fmt(vm.scopeZeroGo, vm.scopeOneGo);
    if (vm.effectiveModule != null) {
      return 'In M${vm.effectiveModule}: $scope\n'
          'Totale scheda: ${fmt(vm.tabZeroGo, vm.tabOneGo)}';
    }
    return 'Filtra sottomoduli a rischio operativo: $scope';
  }

  String _moduleTooltip(AmcModuleSummary m) {
    final head = m.modName != null
        ? 'Modulo ${m.modKey} · ${m.modName}'
        : 'Modulo ${m.modKey}';
    final base = m.totalCount == 1
        ? '1 sottomodulo'
        : '${m.totalCount} sottomoduli';
    if (m.riskCount == 0) return '$head\n$base';
    final parts = <String>[
      if (m.zeroGoCount > 0)
        m.zeroGoCount == 1 ? '1 scoperto' : '${m.zeroGoCount} scoperti',
      if (m.oneGoCount > 0)
        m.oneGoCount == 1 ? '1 con 1 solo GO' : '${m.oneGoCount} con 1 solo GO',
    ];
    return '$head\n$base · ${parts.join(', ')}';
  }

  @override
  Widget build(BuildContext context) {
    final riskCount = vm.scopeRiskCount;
    final riskAccent = vm.scopeZeroGo > 0
        ? kError
        : (vm.scopeOneGo > 0 ? kWarning : kTextDim);

    final searchField = SizedBox(
      height: 34,
      child: TextField(
        controller: searchCtrl,
        style: const TextStyle(color: kText, fontSize: 12.5),
        decoration: InputDecoration(
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          hintText: 'Cerca sottomodulo (codice, nome) o istruttore…',
          hintStyle: const TextStyle(color: kTextDim, fontSize: 12),
          prefixIcon: const Icon(Icons.search, size: 17, color: kTextDim),
          prefixIconConstraints:
              const BoxConstraints(minWidth: 32, minHeight: 32),
          suffixIcon: vm.rawQuery.isNotEmpty
              ? IconButton(
                  tooltip: 'Pulisci ricerca',
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  icon: const Icon(Icons.clear, size: 16, color: kTextDim),
                  onPressed: onClearSearch,
                )
              : null,
        ),
      ),
    );

    final riskButton = Tooltip(
      message: _riskTooltip(),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onToggleOnlyAtRisk,
        child: Container(
          height: 34,
          constraints: const BoxConstraints(maxWidth: 280),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: onlyAtRisk
                ? riskAccent.withValues(alpha: 0.24)
                : (riskCount > 0
                    ? riskAccent.withValues(alpha: 0.10)
                    : kSurface),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: onlyAtRisk
                  ? riskAccent
                  : (riskCount > 0
                      ? riskAccent.withValues(alpha: 0.50)
                      : kBorder),
              width: onlyAtRisk ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                riskCount > 0
                    ? Icons.warning_amber_rounded
                    : Icons.check_circle_outline,
                size: 15,
                color: riskCount > 0 ? riskAccent : kAccent,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Scoperti / 1 solo GO ($riskCount)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: onlyAtRisk
                        ? kText
                        : (riskCount > 0 ? riskAccent : kTextDim),
                    fontWeight:
                        (onlyAtRisk || riskCount > 0) ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final goToggle = Tooltip(
      message: onlyGo
          ? 'Mostra solo istruttori GO (clicca per includere anche i NO GO)'
          : 'Mostra tutti gli istruttori abilitati (clicca per filtrare solo GO)',
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onToggleOnlyGo,
        child: Container(
          height: 34,
          constraints: const BoxConstraints(maxWidth: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: onlyGo ? kAccent.withValues(alpha: 0.16) : kSurface,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: onlyGo ? kAccent : kBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                onlyGo ? Icons.check_circle : Icons.groups_outlined,
                size: 15,
                color: onlyGo ? kAccent : kTextDim,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  onlyGo ? 'Solo GO' : 'Tutti gli istruttori',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: onlyGo ? kAccent : kTextDim,
                    fontWeight: onlyGo ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final countLabel = _hasActiveFilters
        ? '${vm.visibleRows.length} di ${vm.totalInTab} sottomoduli'
        : '${vm.totalInTab} sottomoduli';

    final summaryTail = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            countLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: kTextDim, fontSize: 11.5),
          ),
        ),
        if (_hasActiveFilters) ...[
          const SizedBox(width: 4),
          TextButton(
            onPressed: onClearAll,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: const Size(0, 30),
            ),
            child: const Text('Azzera', style: TextStyle(fontSize: 11.5)),
          ),
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(builder: (_, box) {
            if (box.maxWidth >= 960) {
              return Row(
                children: [
                  SizedBox(
                    width: box.maxWidth >= 1180 ? 360 : 270,
                    child: searchField,
                  ),
                  const SizedBox(width: 10),
                  riskButton,
                  const SizedBox(width: 8),
                  goToggle,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: summaryTail,
                    ),
                  ),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                searchField,
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    riskButton,
                    goToggle,
                    summaryTail,
                  ],
                ),
              ],
            );
          }),
          if (vm.modules.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _ModulePill(
                  label: 'Tutti',
                  tooltip:
                      'Mostra tutti i moduli (${vm.totalInTab} sottomoduli)',
                  selected: vm.effectiveModule == null,
                  riskColor: null,
                  dimmed: false,
                  onTap: () => onSelectModule(null),
                ),
                for (final m in vm.modules)
                  _ModulePill(
                    label: 'M${m.modKey}',
                    tooltip: _moduleTooltip(m),
                    selected: vm.effectiveModule == m.modKey,
                    riskColor: m.zeroGoCount > 0
                        ? kError
                        : (m.oneGoCount > 0 ? kWarning : null),
                    dimmed: onlyAtRisk &&
                        m.riskCount == 0 &&
                        vm.effectiveModule != m.modKey,
                    onTap: () => onSelectModule(
                        vm.effectiveModule == m.modKey ? null : m.modKey),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ModulePill extends StatelessWidget {
  const _ModulePill({
    required this.label,
    required this.tooltip,
    required this.selected,
    required this.riskColor,
    required this.dimmed,
    required this.onTap,
  });

  final String label;
  final String tooltip;
  final bool selected;
  final Color? riskColor;
  final bool dimmed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final borderColor = selected
        ? kPrimary
        : (dimmed ? kBorder.withValues(alpha: 0.45) : kBorder);
    final textColor = selected
        ? kText
        : (dimmed ? kTextDim.withValues(alpha: 0.45) : kTextDim);

    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 140),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: selected ? kPrimary.withValues(alpha: 0.22) : kSurface,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: textColor,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
              if (riskColor != null) ...[
                const SizedBox(width: 4),
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: riskColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Matrice sottomodulo × istruttori con evidenziazione rosso/ambra per 0 o 1 GO.
class AmcMatrixView extends StatelessWidget {
  const AmcMatrixView({
    super.key,
    required this.vm,
    required this.uidToUser,
    required this.moduleNames,
    required this.onlyGo,
    required this.onlyAtRisk,
    required this.onShowAllInstructors,
    required this.onClearFilters,
  });

  final AmcViewModel vm;
  final Map<String, AppUser> uidToUser;
  final Map<String, String> moduleNames;
  final bool onlyGo;
  final bool onlyAtRisk;
  final VoidCallback onShowAllInstructors;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    if (vm.visibleRows.isEmpty) {
      return _emptyState();
    }

    // Pre-computa intestazioni di modulo prima del ListView per evitare
    // artefatti dovuti al rendering lazy di ListView.builder.
    final items = <({AmcRowEntry row, bool showHeader})>[];
    String? lastMod;
    for (final row in vm.visibleRows) {
      items.add((row: row, showHeader: row.modKey != lastMod));
      lastMod = row.modKey;
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 24),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final item = items[i];
        final row = item.row;
        final modName =
            moduleNames[row.modKey] ?? Conferimento.moduleNames[row.modKey];
        final headerText = modName != null
            ? 'Modulo ${row.modKey} · $modName'
            : 'Modulo ${row.modKey}';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (item.showHeader)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 4 : 12, bottom: 4),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        headerText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kTextDim,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            AmcMatrixRow(
              row: row,
              uidToUser: uidToUser,
              onlyGo: onlyGo,
              normQuery: vm.normQuery,
            ),
          ],
        );
      },
    );
  }

  Widget _emptyState() {
    if (vm.totalInTab == 0) {
      return const Center(
        child: Text('Nessun dato AMC', style: TextStyle(color: kTextDim)),
      );
    }
    if (vm.hiddenOnlyByGoFilter) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Nessun risultato per "${vm.rawQuery}" tra gli istruttori GO',
                textAlign: TextAlign.center,
                style: const TextStyle(color: kTextDim),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: onShowAllInstructors,
                icon: const Icon(Icons.visibility_outlined, size: 16),
                label: const Text('Mostra anche i NO GO'),
              ),
            ],
          ),
        ),
      );
    }
    if (onlyAtRisk && vm.rawQuery.isEmpty) {
      final msg = vm.effectiveModule != null
          ? 'Nessun sottomodulo scoperto o con 1 solo GO in M${vm.effectiveModule}'
          : 'Nessun sottomodulo scoperto o con 1 solo GO';
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check_circle_outline, color: kAccent, size: 28),
              const SizedBox(height: 8),
              Text(msg,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kTextDim)),
              const SizedBox(height: 8),
              TextButton(
                onPressed: onClearFilters,
                child: const Text('Mostra tutti i sottomoduli'),
              ),
            ],
          ),
        ),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              vm.rawQuery.isNotEmpty
                  ? 'Nessun risultato per "${vm.rawQuery}"'
                  : 'Nessun sottomodulo corrispondente ai filtri',
              textAlign: TextAlign.center,
              style: const TextStyle(color: kTextDim),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: onClearFilters,
              child: const Text('Azzera filtri'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Singola riga della matrice AMC con bordo rosso (0 GO) o ambra (1 solo GO).
class AmcMatrixRow extends StatelessWidget {
  const AmcMatrixRow({
    super.key,
    required this.row,
    required this.uidToUser,
    required this.onlyGo,
    required this.normQuery,
  });

  final AmcRowEntry row;
  final Map<String, AppUser> uidToUser;
  final bool onlyGo;
  final String normQuery;

  @override
  Widget build(BuildContext context) {
    final Color borderColor;
    final double borderWidth;
    final Color bgColor;

    if (row.isUncovered) {
      borderColor = kError.withValues(alpha: 0.80);
      borderWidth = 1.3;
      bgColor = Color.alphaBlend(kError.withValues(alpha: 0.08), kCard);
    } else if (row.isSingleGo) {
      borderColor = kWarning.withValues(alpha: 0.80);
      borderWidth = 1.2;
      bgColor = Color.alphaBlend(kWarning.withValues(alpha: 0.06), kCard);
    } else {
      borderColor = kBorder;
      borderWidth = 1.0;
      bgColor = kCard;
    }

    final countBadge = _buildCountBadge();
    final chipsWrap = _buildChips();

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: LayoutBuilder(builder: (_, box) {
          if (box.maxWidth >= 680) {
            final nameWidth = box.maxWidth >= 1060 ? 300.0 : 200.0;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 56,
                  child: Text(
                    row.code,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kText,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                SizedBox(
                  width: nameWidth,
                  child: Tooltip(
                    message: row.subName,
                    child: Text(
                      row.subName.isNotEmpty ? row.subName : '—',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: row.subName.isNotEmpty ? kTextDim : kBorder,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(width: 54, child: Center(child: countBadge)),
                const SizedBox(width: 10),
                Expanded(child: chipsWrap),
              ],
            );
          }
          // Layout compatto per finestre strette
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 72),
                    child: Text(
                      row.code,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Tooltip(
                      message: row.subName,
                      child: Text(
                        row.subName.isNotEmpty ? row.subName : '—',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: row.subName.isNotEmpty ? kTextDim : kBorder,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  countBadge,
                ],
              ),
              const SizedBox(height: 5),
              chipsWrap,
            ],
          );
        }),
      ),
    );
  }

  Widget _buildCountBadge() {
    if (row.isUncovered) {
      final noGo = row.allUids.length;
      final tip = noGo > 0
          ? 'Scoperto: 0 istruttori GO ($noGo NO GO abilitati)'
          : 'Scoperto: nessun istruttore abilitato';
      return Tooltip(
        message: tip,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
          decoration: BoxDecoration(
            color: kError.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: kError.withValues(alpha: 0.6)),
          ),
          child: const Text(
            '0 GO',
            style: TextStyle(
              color: kError,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    }
    if (row.isSingleGo) {
      final tot = row.allUids.length;
      final tip = tot > 1
          ? 'Rischio operativo: 1 solo istruttore GO su $tot abilitati'
          : 'Rischio operativo: un solo istruttore GO';
      return Tooltip(
        message: tip,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
          decoration: BoxDecoration(
            color: kWarning.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: kWarning.withValues(alpha: 0.6)),
          ),
          child: const Text(
            '1 GO',
            style: TextStyle(
              color: kWarning,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    }
    final label = (!onlyGo && row.shownUids.length != row.goCount)
        ? '${row.goCount}/${row.shownUids.length}'
        : '${row.shownUids.length}';
    final tip = (!onlyGo && row.shownUids.length != row.goCount)
        ? '${row.goCount} GO su ${row.shownUids.length} abilitati'
        : '${row.goCount} istruttori GO';
    return Tooltip(
      message: tip,
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: kTextDim,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildChips() {
    if (row.shownUids.isEmpty) {
      final msg = row.allUids.isEmpty
          ? 'Nessun istruttore abilitato'
          : 'Nessun istruttore GO (${row.allUids.length} NO GO)';
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, size: 13, color: kError),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              msg,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: kError,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      );
    }
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final uid in row.shownUids) _instructorChip(uid),
      ],
    );
  }

  Widget _instructorChip(String uid) {
    final user = uidToUser[uid];
    final label = user?.cognome.isNotEmpty == true ? user!.cognome : uid;
    final full = user != null ? '${user.cognome} ${user.nome}'.trim() : uid;
    final isGo = row.goSet.contains(uid);
    final isMatch =
        normQuery.isNotEmpty && amcInstructorMatches(user, uid, normQuery);

    final Color bg;
    final Color border;
    final Color fg;
    if (isMatch) {
      bg = kPrimary.withValues(alpha: 0.30);
      border = kPrimary;
      fg = kText;
    } else if (isGo) {
      bg = kAccent.withValues(alpha: 0.18);
      border = kAccent.withValues(alpha: 0.50);
      fg = kAccent;
    } else {
      bg = kSurface;
      border = kBorder;
      fg = kTextDim;
    }

    return Tooltip(
      message: '$full · ${isGo ? 'GO' : 'NO GO'}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: border),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: fg,
            fontSize: 10.5,
            fontWeight: (isGo || isMatch) ? FontWeight.bold : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

/// Tabella sottomodulo × qualifica per l'editor «Criteri» con scroll orizzontale
/// su finestre strette (intestazioni e righe scorrono insieme). Le celle si
/// allargano fino a riempire la finestra; riga e colonna sotto il mouse sono
/// evidenziate; un'intestazione per modulo separa i sottomoduli.
class AmcRulesTable extends StatefulWidget {
  const AmcRulesTable({
    super.key,
    required this.codes,
    required this.cols,
    required this.groups,
    required this.rules,
    required this.names,
    required this.horizontalController,
    required this.onToggleCell,
    this.moduleNames = const {},
    this.onTapColumn,
    this.cellWidth = 26.0,
    this.rowHeight = 24.0,
  });

  final List<String> codes;
  final List<AmcQualification> cols;
  final List<(String, int)> groups;
  final Map<String, Set<String>> rules;
  final Map<String, String> names;
  final Map<String, String> moduleNames; // «12» → nome del modulo
  final ScrollController horizontalController;
  final void Function(String code, String qualId) onToggleCell;
  final void Function(AmcQualification q)? onTapColumn;
  final double cellWidth; // larghezza minima: sotto si scorre in orizzontale
  final double rowHeight;

  static const double codeWidth = 56.0;
  static const double nameWidth = 280.0;
  static const double countWidth = 36.0;
  static const double leadWidth = codeWidth + nameWidth;

  @override
  State<AmcRulesTable> createState() => _AmcRulesTableState();
}

class _AmcRulesTableState extends State<AmcRulesTable> {
  final _hover = ValueNotifier<(String?, String?)>((null, null));

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    const fixed = AmcRulesTable.leadWidth + AmcRulesTable.countWidth + 12;
    // righe: intestazione modulo (String con prefisso '#') o codice sottomodulo
    final items = <String>[];
    for (final c in w.codes) {
      final m = amcModuleKey(c);
      if (items.isEmpty || amcModuleKey(items.last.replaceFirst('#', '')) != m) {
        items.add('#$m');
      }
      items.add(c);
    }

    return LayoutBuilder(builder: (_, box) {
      final cw = ((box.maxWidth - fixed) / w.cols.length)
          .clamp(w.cellWidth, 40.0)
          .toDouble();
      final tableWidth = fixed + w.cols.length * cw;
      final needsHScroll = box.maxWidth < tableWidth;
      final innerWidth = needsHScroll ? tableWidth : box.maxWidth;
      final tint = kPrimary.withValues(alpha: 0.12);

      Widget header(AmcQualification q) => ValueListenableBuilder(
            valueListenable: _hover,
            builder: (_, h, __) {
              final on = h.$2 == q.id;
              final n = w.rules.values.where((s) => s.contains(q.id)).length;
              return InkWell(
                onTap: w.onTapColumn == null ? null : () => w.onTapColumn!(q),
                child: Tooltip(
                  message: '${q.group} · ${q.label}\n'
                      '$n sottomoduli in questa vista'
                      '${w.onTapColumn == null ? '' : '\nTocca per rinominare, spostare o eliminare'}',
                  child: Container(
                    width: cw,
                    height: 104,
                    color: on ? tint : null,
                    child: Column(children: [
                      Expanded(
                        child: RotatedBox(
                          quarterTurns: 3,
                          child: Text(
                            q.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: kText,
                              fontSize: 11,
                              fontWeight: on ? FontWeight.bold : null,
                            ),
                          ),
                        ),
                      ),
                      if (w.onTapColumn != null)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 2),
                          child: Icon(Icons.edit, size: 11, color: kTextDim),
                        ),
                    ]),
                  ),
                ),
              );
            },
          );

      Widget moduleRow(String m) => Container(
            height: w.rowHeight,
            padding: const EdgeInsets.only(left: 4, top: 6),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: kBorder)),
            ),
            child: Text(
              'Modulo $m${w.moduleNames[m] == null ? '' : ' · ${w.moduleNames[m]}'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: kPrimary, fontSize: 11, fontWeight: FontWeight.bold),
            ),
          );

      Widget codeRow(String code) => ValueListenableBuilder(
            valueListenable: _hover,
            builder: (_, h, __) {
              final set = w.rules[code]!;
              final rowOn = h.$1 == code;
              return Container(
                color: rowOn ? tint : null,
                child: Row(children: [
                  SizedBox(
                    width: AmcRulesTable.codeWidth,
                    child: Text(
                      code,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: kText, fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                  ),
                  SizedBox(
                    width: AmcRulesTable.nameWidth,
                    child: Tooltip(
                      message: w.names[code] ?? '',
                      child: Text(
                        w.names[code] ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: rowOn ? kText : kTextDim, fontSize: 11),
                      ),
                    ),
                  ),
                  for (final q in w.cols)
                    MouseRegion(
                      onEnter: (_) => _hover.value = (code, q.id),
                      child: InkWell(
                        key: ValueKey('cell:$code:${q.id}'),
                        onTap: () => w.onToggleCell(code, q.id),
                        child: Container(
                          width: cw,
                          height: w.rowHeight,
                          decoration: BoxDecoration(
                            color: set.contains(q.id)
                                ? kPrimary
                                : (h.$2 == q.id ? tint : null),
                            border: Border.all(color: kBorder, width: 0.5),
                          ),
                          child: set.contains(q.id)
                              ? const Icon(Icons.check, size: 14, color: Colors.white)
                              : null,
                        ),
                      ),
                    ),
                  SizedBox(
                    width: AmcRulesTable.countWidth,
                    child: Tooltip(
                      message: set.isEmpty
                          ? 'Nessun titolo: il sottomodulo non ha criteri'
                          : '${set.length} titoli/licenze abilitati',
                      child: Text(
                        set.isEmpty ? '0' : '${set.length}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: set.isEmpty ? kWarning : kTextDim,
                          fontSize: 11,
                          fontWeight: set.isEmpty ? FontWeight.bold : null,
                        ),
                      ),
                    ),
                  ),
                ]),
              );
            },
          );

      return Scrollbar(
        controller: w.horizontalController,
        thumbVisibility: needsHScroll,
        child: SingleChildScrollView(
          controller: w.horizontalController,
          scrollDirection: Axis.horizontal,
          child: MouseRegion(
            onExit: (_) => _hover.value = (null, null),
            child: SizedBox(
              width: innerWidth,
              height: box.maxHeight,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const SizedBox(width: AmcRulesTable.leadWidth),
                    for (final g in w.groups)
                      Container(
                        width: g.$2 * cw,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          border: Border(
                            left: BorderSide(color: kBorder),
                            bottom: BorderSide(color: kBorder),
                          ),
                        ),
                        child: Text(
                          g.$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: kTextDim,
                              fontSize: 11,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                  ]),
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    const SizedBox(
                      width: AmcRulesTable.leadWidth,
                      child: Text('Sottomodulo',
                          style: TextStyle(color: kTextDim, fontSize: 11)),
                    ),
                    for (final q in w.cols) header(q),
                    const SizedBox(
                      width: AmcRulesTable.countWidth,
                      child: Tooltip(
                        message: 'Titoli/licenze abilitati per riga',
                        child: Text('N',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: kTextDim, fontSize: 11)),
                      ),
                    ),
                  ]),
                  const Divider(height: 1, color: kBorder),
                  Expanded(
                    child: items.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('Nessun sottomodulo trovato',
                                style: TextStyle(color: kTextDim)),
                          )
                        : ListView.builder(
                            primary: false,
                            itemCount: items.length,
                            itemExtent: w.rowHeight,
                            itemBuilder: (_, i) => items[i].startsWith('#')
                                ? moduleRow(items[i].substring(1))
                                : codeRow(items[i]),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}
