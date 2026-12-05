import 'package:flutter/material.dart';

import '../../models/course_models.dart';
import '../../models/lab_models.dart';
import '../../models/reference_models.dart';
import '../../models/user_models.dart';
import '../../services/course_service.dart';
import '../../services/gh_db_service.dart';
import '../../services/lab_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/reference_service.dart';
import '../../theme.dart';
import '../../utils/snackbar.dart';
import '../../widgets/status_card.dart';
import 'lab_widgets.dart';

enum _PlanStatusFilter { all, missing, draft, approved }

class LabTab extends StatefulWidget {
  const LabTab({
    super.key,
    this.tm,
    this.directorUserId,
    this.onReload,
  });

  final AppUser? tm;
  final String? directorUserId;
  final Future<void> Function()? onReload;

  @override
  State<LabTab> createState() => _LabTabState();
}

class _LabTabState extends State<LabTab>
    with SingleTickerProviderStateMixin {
  final _lab = LabService();
  final _ref = ReferenceService();
  final _courses = CourseService();

  late final TabController _tabCtrl = TabController(length: 3, vsync: this);
  bool _reloading = false;

  // Tab 1: Piani dei task
  String? _selectedTypeId;
  String? _selectedModuleCode;
  int? _selectedTaskId;
  final _planSearchCtrl = TextEditingController();
  _PlanStatusFilter _planStatus = _PlanStatusFilter.all;

  // Tab 2: Dotazioni
  final _itemSearchCtrl = TextEditingController();
  LabCategory? _itemCatFilter;

  // Tab 3: Fabbisogno corso
  String? _selectedCourseId;
  final _needSearchCtrl = TextEditingController();
  bool _onlyMissing = false;
  final Set<String> _expandedNeedItems = {};
  bool _showMissingPlanTasks = false;

  bool get _canEdit => widget.tm != null;

  @override
  void initState() {
    super.initState();
    GhDbService().changes.addListener(_onDbChanged);
  }

  @override
  void dispose() {
    GhDbService().changes.removeListener(_onDbChanged);
    _tabCtrl.dispose();
    _planSearchCtrl.dispose();
    _itemSearchCtrl.dispose();
    _needSearchCtrl.dispose();
    super.dispose();
  }

  void _onDbChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _reload() async {
    if (_reloading) return;
    setState(() => _reloading = true);
    try {
      if (widget.onReload != null) {
        await widget.onReload!();
      } else {
        await GhDbService().refresh();
      }
    } catch (e) {
      showAppError('Aggiornamento non riuscito: $e');
    } finally {
      if (mounted) setState(() => _reloading = false);
    }
  }

  BoxDecoration _flatCard({Color? borderColor, Color? fillColor}) =>
      BoxDecoration(
        color: fillColor ?? kCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor ?? kBorder),
      );

  Widget _tabItem(IconData icon, String label) => Tab(
        height: 36,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17),
            const SizedBox(width: 7),
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final pad = box.maxWidth >= 1100 ? 20.0 : 14.0;
        final content = Padding(
          padding: EdgeInsets.all(pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: _flatCard(),
                      padding: const EdgeInsets.all(4),
                      child: TabBar(
                        controller: _tabCtrl,
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        dividerColor: Colors.transparent,
                        indicatorSize: TabBarIndicatorSize.tab,
                        indicator: BoxDecoration(
                          color: kPrimary.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: kPrimary),
                        ),
                        splashBorderRadius: BorderRadius.circular(7),
                        labelColor: kText,
                        unselectedLabelColor: kTextDim,
                        labelStyle: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600),
                        unselectedLabelStyle: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w500),
                        tabs: [
                          _tabItem(
                              Icons.assignment_outlined, 'Piani dei task'),
                          _tabItem(Icons.inventory_2_outlined, 'Dotazioni'),
                          _tabItem(
                              Icons.fact_check_outlined, 'Fabbisogno corso'),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Tooltip(
                    message: 'Ricarica dati da GitHub',
                    child: OutlinedButton.icon(
                      onPressed: _reloading ? null : _reload,
                      icon: _reloading
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh, size: 17),
                      label: const Text('Aggiorna'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: TabBarView(
                  controller: _tabCtrl,
                  children: [
                    _buildPlansTab(box.maxWidth),
                    _buildItemsTab(box.maxWidth),
                    _buildNeedTab(box.maxWidth),
                  ],
                ),
              ),
            ],
          ),
        );
        return box.hasBoundedHeight
            ? content
            : SizedBox(height: 760, child: content);
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // SCHEDA 1: PIANI DEI TASK
  // ═══════════════════════════════════════════════════════════════════════════

  List<CourseTypeInfo> _courseTypesWithTasks() {
    final all = _ref.getCourseTypes();
    final withTasks = [
      for (final ct in all)
        if (ct.modules
            .any((m) => m.submodules.any((s) => s.practicalTasks.isNotEmpty)))
          ct,
    ];
    return withTasks.isNotEmpty ? withTasks : all;
  }

  Future<void> _approve(LabTaskRef taskRef, LabPlan plan) async {
    final ok = await askLabApproval(context,
        title: 'Approva il piano del task ${taskRef.task.programTaskId}');
    if (ok == null) return;
    try {
      final saved = await _lab.savePlan(
          taskRef.task.id, plan.copyWith(bozza: false),
          newRev: ok.$2);
      if (!mounted) return;
      setState(() {});
      showAppInfo('Piano approvato (rev. ${saved.rev})');
    } catch (e) {
      showAppError('Approvazione non riuscita: $e');
    }
  }

  /// Tutte le bozze del tipo corso scelto o di tutti i tipi corso.
  Future<void> _approveAll(CourseTypeInfo selType) async {
    final piani = _lab.getPiani();
    List<int> drafts(Iterable<CourseTypeInfo> types) => [
          for (final t in types)
            for (final m in t.modules)
              for (final s in m.submodules)
                for (final k in s.practicalTasks)
                  if (piani['${k.id}']?.bozza ?? false) k.id,
        ];
    final mine = drafts([selType]);
    final all = drafts(_courseTypesWithTasks());
    final ok = await askLabApproval(context,
        title: 'Approva le bozze',
        message: 'Approva i piani in bozza così come sono. '
            'Il direttore e gli istruttori li vedranno come definitivi.',
        scopes: [('Solo ${selType.code}', mine.length), ('Tutti i tipi corso', all.length)]);
    if (ok == null) return;
    try {
      final n = await _lab.approvePlans(ok.$1 == 0 ? mine : all, newRev: ok.$2);
      if (!mounted) return;
      setState(() {});
      showAppInfo('$n ${n == 1 ? 'piano approvato' : 'piani approvati'}');
    } catch (e) {
      showAppError('Approvazione non riuscita: $e');
    }
  }

  Future<void> _openPlanEditor(
    LabTaskRef taskRef, {
    LabPlan? existing,
    LabPlan? copiedFrom,
  }) async {
    final saved = await showLabPlanEditorDialog(
      context,
      taskRef: taskRef,
      initialPlan: existing,
      copiedFrom: copiedFrom,
    );
    if (saved != null && mounted) {
      setState(() => _selectedTaskId = taskRef.task.id);
      showAppInfo(
        'Piano Task ${taskRef.task.programTaskId} salvato (rev. ${saved.rev})',
      );
    }
  }

  Future<void> _copyFromAnotherTask(LabTaskRef target) async {
    final picked = await showCopyLabPlanDialog(
      context,
      targetTaskId: target.task.id,
      preferredCourseTypeId: target.courseType?.id,
    );
    if (picked == null || !mounted) return;
    await _openPlanEditor(
      target,
      existing: _lab.getPlan(target.task.id),
      copiedFrom: picked.plan,
    );
  }

  Future<void> _printDataModule(
    LabTaskRef taskRef,
    LabPlan plan,
    Map<String, LabItem> itemsMap,
  ) async {
    try {
      await PdfExportService.downloadLabPlan(
        taskRef: taskRef,
        plan: plan,
        itemsMap: itemsMap,
      );
    } catch (e) {
      showAppError('Stampa PDF non riuscita: $e');
    }
  }

  Future<void> _printManual(
    CourseTypeInfo courseType,
    Map<String, LabPlan> piani,
    Map<String, LabItem> itemsMap,
  ) async {
    final includeDrafts = await showLabManualPrintDialog(
      context,
      courseType: courseType,
      piani: piani,
    );
    if (includeDrafts == null || !mounted) return;
    try {
      await PdfExportService.downloadLabManual(
        courseType: courseType,
        piani: piani,
        itemsMap: itemsMap,
        includeDrafts: includeDrafts,
      );
    } catch (e) {
      showAppError('Stampa manuale non riuscita: $e');
    }
  }

  Widget _buildPlansTab(double width) {
    final types = _courseTypesWithTasks();
    if (types.isEmpty) {
      return const Center(
        child: Text(
          'Nessun tipo corso configurato',
          style: TextStyle(color: kTextDim),
        ),
      );
    }
    final selType = types.where((t) => t.id == _selectedTypeId).firstOrNull ??
        types.first;
    final piani = _lab.getPiani();
    final itemsMap = _lab.getItemsMap();

    final modulesWithTasks = [
      for (final m in selType.modules)
        if (m.submodules.any((s) => s.practicalTasks.isNotEmpty)) m,
    ];

    final q = _planSearchCtrl.text.trim().toLowerCase();
    final filtering = q.isNotEmpty || _planStatus != _PlanStatusFilter.all;

    bool matchesTask(ModuleInfo m, SubmoduleInfo s, PracticalTask t) {
      final p = piani['${t.id}'];
      switch (_planStatus) {
        case _PlanStatusFilter.all:
          break;
        case _PlanStatusFilter.missing:
          if (p != null) return false;
        case _PlanStatusFilter.draft:
          if (p == null || !p.bozza) return false;
        case _PlanStatusFilter.approved:
          if (p == null || p.bozza) return false;
      }
      if (q.isEmpty) return true;
      return '${t.programTaskId}'.contains(q) ||
          t.name.toLowerCase().contains(q) ||
          s.code.toLowerCase().contains(q) ||
          s.name.toLowerCase().contains(q) ||
          'm${m.displayCode}'.toLowerCase().contains(q) ||
          m.name.toLowerCase().contains(q);
    }

    LabTaskRef? findSelectedRef() {
      if (_selectedTaskId == null) return null;
      for (final m in modulesWithTasks) {
        for (final s in m.submodules) {
          for (final t in s.practicalTasks) {
            if (t.id == _selectedTaskId) {
              return LabTaskRef(
                courseType: selType,
                module: m,
                submodule: s,
                task: t,
              );
            }
          }
        }
      }
      return null;
    }

    final openMod = filtering
        ? null
        : modulesWithTasks
            .where((m) => m.displayCode == _selectedModuleCode)
            .firstOrNull;
    final selectedRef = findSelectedRef();
    final split = width >= 1040 && (openMod != null || filtering);

    Widget moduleGrid() {
      if (modulesWithTasks.isEmpty) {
        return const Center(
          child: Text(
            'Nessun task pratico definito per questo tipo corso',
            style: TextStyle(color: kTextDim),
          ),
        );
      }
      return GridView.builder(
        padding: EdgeInsets.zero,
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 310,
          mainAxisExtent: 146,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: modulesWithTasks.length,
        itemBuilder: (_, i) {
          final m = modulesWithTasks[i];
          final tasks = [
            for (final s in m.submodules) ...s.practicalTasks,
          ];
          final total = tasks.length;
          var planned = 0;
          var drafts = 0;
          for (final t in tasks) {
            final p = piani['${t.id}'];
            if (p != null) {
              planned++;
              if (p.bozza) drafts++;
            }
          }
          final color = moduleColor(m.number);
          final countColor = planned == 0
              ? kTextDim
              : (planned == total && drafts == 0 ? kAccent : kWarning);
          return Card(
            color: kCard,
            elevation: 0,
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: kBorder),
            ),
            child: InkWell(
              onTap: () => setState(() {
                _selectedModuleCode = m.displayCode;
                _selectedTaskId = null;
              }),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(height: 4, color: color),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'M${m.displayCode}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: kText,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const Icon(Icons.chevron_right,
                                  color: kTextDim, size: 18),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            m.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: kTextDim,
                              fontSize: 12,
                            ),
                          ),
                          const Spacer(),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '$planned/$total piani',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: countColor,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (drafts > 0)
                                Text(
                                  '$drafts ${drafts == 1 ? 'bozza' : 'bozze'}',
                                  style: const TextStyle(
                                    color: kWarning,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          thinBar(total == 0 ? 0 : planned / total, countColor),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    Widget taskRow(LabTaskRef taskRef) {
      final t = taskRef.task;
      final plan = piani['${t.id}'];
      final selected = _selectedTaskId == t.id && split;
      return InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          setState(() => _selectedTaskId = t.id);
          if (!split) {
            showDialog(
              context: context,
              builder: (ctx) => Dialog(
                backgroundColor: kCard,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: kBorder),
                ),
                child: SizedBox(
                  width: wideDialogW(ctx, 680),
                  height: MediaQuery.sizeOf(ctx).height * 0.82,
                  child: _taskSheet(
                    taskRef,
                    piani['${t.id}'],
                    itemsMap,
                    onClose: () => Navigator.pop(ctx),
                  ),
                ),
              ),
            );
          }
        },
        child: Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: _flatCard(
            borderColor: selected ? kPrimary : kBorder,
            fillColor:
                selected ? kPrimary.withValues(alpha: 0.12) : kCard,
          ),
          child: Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: kSurface,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: kBorder),
                ),
                child: Text(
                  'Task ${t.programTaskId}',
                  style: const TextStyle(
                    color: kPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.name.isNotEmpty
                          ? t.name
                          : 'Task ${t.programTaskId}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        '${fmtLabNum(t.plannedHours)} h',
                        if (plan != null) ...[
                          '${plan.passi.length} passi',
                          '${plan.materiali.length} materiali',
                          'rev. ${plan.rev}',
                        ],
                      ].join(' · '),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kTextDim, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              labStatusBadge(plan),
            ],
          ),
        ),
      );
    }

    Widget taskList() {
      final modsToShow = openMod != null ? [openMod] : modulesWithTasks;
      final sections = <Widget>[];
      for (final m in modsToShow) {
        final subWidgets = <Widget>[];
        for (final s in m.submodules) {
          final tasks = [
            for (final t in s.practicalTasks)
              if (matchesTask(m, s, t)) t,
          ];
          if (tasks.isEmpty) continue;
          subWidgets.add(
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${s.code}  ${s.name}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kTextDim,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
          for (final t in tasks) {
            subWidgets.add(taskRow(LabTaskRef(
              courseType: selType,
              module: m,
              submodule: s,
              task: t,
            )));
          }
        }
        if (subWidgets.isEmpty) continue;
        if (openMod == null) {
          sections.add(
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 2),
              child: Row(
                children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: moduleColor(m.number),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'M${m.displayCode}  ${m.name}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        sections.addAll(subWidgets);
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (openMod != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Tutti i moduli',
                    icon: const Icon(Icons.arrow_back, size: 20),
                    onPressed: () => setState(() {
                      _selectedModuleCode = null;
                      _selectedTaskId = null;
                    }),
                  ),
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: moduleColor(openMod.number),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'M${openMod.displayCode}  ${openMod.name}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: sections.isEmpty
                ? const Center(
                    child: Text(
                      'Nessun task trovato con questi filtri',
                      style: TextStyle(color: kTextDim),
                    ),
                  )
                : ListView(children: sections),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final ct in types)
                    ChoiceChip(
                      label: Text(ct.code),
                      selected: ct.id == selType.id,
                      onSelected: (_) => setState(() {
                        _selectedTypeId = ct.id;
                        _selectedModuleCode = null;
                        _selectedTaskId = null;
                      }),
                    ),
                ],
              ),
            ),
            if (_canEdit && piani.values.any((p) => p.bozza)) ...[
              const SizedBox(width: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: kAccent),
                onPressed: () => _approveAll(selType),
                icon: const Icon(Icons.verified_outlined, size: 17),
                label: const Text('Approva bozze'),
              ),
            ],
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: () => _printManual(selType, piani, itemsMap),
              icon: const Icon(Icons.print_outlined, size: 17),
              label: const Text('Stampa manuale'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: width >= 960 ? 340 : double.infinity,
              child: TextField(
                controller: _planSearchCtrl,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(color: kText, fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Cerca task per numero, nome o sottomodulo…',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: _planSearchCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Cancella',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(_planSearchCtrl.clear),
                        ),
                ),
              ),
            ),
            for (final (f, label) in const [
              (_PlanStatusFilter.all, 'Tutti'),
              (_PlanStatusFilter.missing, 'Senza piano'),
              (_PlanStatusFilter.draft, 'Bozze'),
              (_PlanStatusFilter.approved, 'Approvati'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _planStatus == f,
                onSelected: (_) => setState(() => _planStatus = f),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: openMod == null && !filtering
              ? moduleGrid()
              : split
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 5, child: taskList()),
                        const SizedBox(width: 14),
                        Expanded(
                          flex: 4,
                          child: Container(
                            decoration: _flatCard(),
                            child: selectedRef == null
                                ? const Center(
                                    child: Padding(
                                      padding: EdgeInsets.all(24),
                                      child: Text(
                                        'Seleziona un task dall’elenco per aprire la scheda di laboratorio.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(color: kTextDim),
                                      ),
                                    ),
                                  )
                                : _taskSheet(
                                    selectedRef,
                                    piani['${selectedRef.task.id}'],
                                    itemsMap,
                                  ),
                          ),
                        ),
                      ],
                    )
                  : taskList(),
        ),
      ],
    );
  }

  Widget _taskSheet(
    LabTaskRef taskRef,
    LabPlan? plan,
    Map<String, LabItem> itemsMap, {
    VoidCallback? onClose,
  }) {
    final t = taskRef.task;
    // Raggruppa materiali per categoria mantenendo l'ordine di LabCategory.
    final matsByCat = <LabCategory, List<(LabMaterial, LabItem?)>>{};
    if (plan != null) {
      for (final m in plan.materiali) {
        final item = itemsMap[m.item];
        final cat = item?.categoria ?? LabCategory.attrezzo;
        matsByCat.putIfAbsent(cat, () => []).add((m, item));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: kBorder),
                    ),
                    child: Text(
                      'Task ${t.programTaskId}',
                      style: const TextStyle(
                        color: kPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  labStatusBadge(plan),
                  const Spacer(),
                  if (onClose != null)
                    IconButton(
                      tooltip: 'Chiudi',
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: onClose,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                t.name.isNotEmpty ? t.name : 'Task ${t.programTaskId}',
                style: const TextStyle(
                  color: kText,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                [
                  'M${taskRef.module.displayCode}',
                  '${taskRef.submodule.code} ${taskRef.submodule.name}',
                  '${fmtLabNum(t.plannedHours)} h',
                  if (plan != null) 'Rev. ${plan.rev} (${fmtLabAggDate(plan.agg)})',
                ].join(' · '),
                style: const TextStyle(color: kTextDim, fontSize: 12),
              ),
              if (_canEdit || plan != null) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (_canEdit && plan != null && plan.bozza)
                      Tooltip(
                        message:
                            'Il piano diventa definitivo: niente più segno di bozza, entra nel manuale «solo approvati»',
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: kAccent),
                          onPressed: () => _approve(taskRef, plan),
                          icon: const Icon(Icons.verified_outlined, size: 16),
                          label: const Text('Approva'),
                        ),
                      ),
                    if (_canEdit) ...[
                      FilledButton.icon(
                        onPressed: () async {
                          await _openPlanEditor(taskRef, existing: plan);
                          if (onClose != null && mounted) setState(() {});
                        },
                        icon: Icon(
                          plan == null ? Icons.add : Icons.edit_outlined,
                          size: 16,
                        ),
                        label: Text(plan == null ? 'Crea piano' : 'Modifica'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _copyFromAnotherTask(taskRef),
                        icon: const Icon(Icons.content_copy_outlined, size: 16),
                        label: const Text('Copia da altro task'),
                      ),
                    ],
                    if (plan != null)
                      OutlinedButton.icon(
                        onPressed: () =>
                            _printDataModule(taskRef, plan, itemsMap),
                        icon: const Icon(Icons.print_outlined, size: 16),
                        label: const Text('Stampa data module'),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const Divider(height: 1, color: kBorder),
        Expanded(
          child: plan == null
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Nessun piano di laboratorio ancora inserito per questo task.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: kTextDim),
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (plan.sicurezza.trim().isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: kWarning.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: kWarning),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.warning_amber_rounded,
                                    color: kWarning, size: 18),
                                SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    'SICUREZZA',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: kWarning,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              plan.sicurezza,
                              style: const TextStyle(color: kText, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (plan.obiettivo.trim().isNotEmpty) ...[
                      const Text(
                        'Obiettivo',
                        style: TextStyle(
                          color: kTextDim,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        plan.obiettivo,
                        style: const TextStyle(color: kText, fontSize: 13),
                      ),
                      const SizedBox(height: 14),
                    ],
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: _flatCard(fillColor: kSurface),
                      child: Row(
                        children: [
                          const Icon(Icons.groups_outlined,
                              color: kPrimary, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Frequentatori per postazione: ${plan.perPostazione}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: kText,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Passi (${plan.passi.length})',
                      style: const TextStyle(
                        color: kTextDim,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (plan.passi.isEmpty)
                      const Text(
                        'Nessun passo definito.',
                        style: TextStyle(color: kTextDim, fontSize: 12),
                      )
                    else
                      for (var i = 0; i < plan.passi.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 24,
                                height: 24,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: kPrimary.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${i + 1}',
                                  style: const TextStyle(
                                    color: kPrimary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  plan.passi[i],
                                  style: const TextStyle(
                                    color: kText,
                                    fontSize: 13,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    const SizedBox(height: 14),
                    Text(
                      'Materiali (${plan.materiali.length})',
                      style: const TextStyle(
                        color: kTextDim,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (plan.materiali.isEmpty)
                      const Text(
                        'Nessun materiale associato.',
                        style: TextStyle(color: kTextDim, fontSize: 12),
                      )
                    else
                      for (final cat in LabCategory.values)
                        if (matsByCat.containsKey(cat)) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 8, bottom: 4),
                            child: labCategoryBadge(cat),
                          ),
                          for (final (mat, item) in matsByCat[cat]!)
                            Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 8),
                              decoration: _flatCard(fillColor: kSurface),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item?.nome ??
                                              'Articolo non trovato (${mat.item})',
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: kText,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        if (item != null &&
                                            item.ubicazione.isNotEmpty)
                                          Text(
                                            item.ubicazione,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: kTextDim,
                                              fontSize: 11,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    '${fmtLabNum(mat.qta)} ${item?.unita ?? 'pz'} / '
                                    '${mat.isPerFrequentatore ? 'freq.' : 'post.'}',
                                    style: const TextStyle(
                                      color: kPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                  ],
                ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // SCHEDA 2: DOTAZIONI
  // ═══════════════════════════════════════════════════════════════════════════

  Future<void> _showItemPlansUsage(LabItem item) async {
    final refs = _lab.tasksUsingItem(item.id);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: Text(
          'Piani che usano "${item.nome}"',
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: kText),
        ),
        content: SizedBox(
          width: wideDialogW(ctx, 560),
          child: refs.isEmpty
              ? const Text(
                  'Nessun piano utilizza questa dotazione.',
                  style: TextStyle(color: kTextDim),
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 380),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: refs.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: kBorder),
                    itemBuilder: (_, i) {
                      final r = refs[i];
                      return ListTile(
                        dense: true,
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Task ${r.task.programTaskId}: ${r.task.name}',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: kText,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Text(
                          '${r.courseType?.code ?? ''} · M${r.module.displayCode} · ${r.submodule.code}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: kTextDim, fontSize: 11),
                        ),
                      );
                    },
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Chiudi'),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteItem(LabItem item, int usageCount) async {
    if (usageCount > 0) {
      showAppError(
        'Impossibile eliminare "${item.nome}": usato in $usageCount ${usageCount == 1 ? 'piano' : 'piani'}.',
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Elimina dotazione', style: TextStyle(color: kText)),
        content: Text(
          'Eliminare "${item.nome}" dalle dotazioni di laboratorio?',
          style: const TextStyle(color: kTextDim),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kError),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _lab.deleteItem(item.id);
      if (mounted) {
        setState(() {});
        showAppInfo('Dotazione "${item.nome}" eliminata');
      }
    } catch (e) {
      showAppError('$e'.replaceFirst('Bad state: ', ''));
    }
  }

  Widget _buildItemsTab(double width) {
    final allItems = _lab.getItems();
    final usageCounts = _lab.itemUsageCounts();
    final q = _itemSearchCtrl.text.trim().toLowerCase();
    final filtered = [
      for (final it in allItems)
        if ((_itemCatFilter == null || it.categoria == _itemCatFilter) &&
            (q.isEmpty ||
                it.nome.toLowerCase().contains(q) ||
                it.ubicazione.toLowerCase().contains(q) ||
                it.note.toLowerCase().contains(q)))
          it,
    ];

    Widget headerCell(String label, {int flex = 1, TextAlign align = TextAlign.left}) =>
        Expanded(
          flex: flex,
          child: Text(
            label,
            textAlign: align,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: kTextDim,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _itemSearchCtrl,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(color: kText, fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Cerca per nome, ubicazione o note…',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: _itemSearchCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Cancella',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(_itemSearchCtrl.clear),
                        ),
                ),
              ),
            ),
            if (_canEdit) ...[
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: () async {
                  final created = await showLabItemDialog(context);
                  if (created != null && mounted) {
                    setState(() {});
                    showAppInfo('Dotazione "${created.nome}" aggiunta');
                  }
                },
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Nuova dotazione'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: Text('Tutte (${allItems.length})'),
              selected: _itemCatFilter == null,
              onSelected: (_) => setState(() => _itemCatFilter = null),
            ),
            for (final c in LabCategory.values)
              ChoiceChip(
                label: Text(
                  '${c.pluralLabel} (${allItems.where((i) => i.categoria == c).length})',
                ),
                selected: _itemCatFilter == c,
                onSelected: (_) => setState(() => _itemCatFilter = c),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Text(
                    allItems.isEmpty
                        ? 'Nessuna dotazione inserita.'
                        : 'Nessuna dotazione trovata.',
                    style: const TextStyle(color: kTextDim),
                  ),
                )
              : Container(
                  decoration: _flatCard(),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      Container(
                        color: kSurface,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        child: Row(
                          children: [
                            headerCell('Nome', flex: 4),
                            headerCell('Categoria', flex: 2),
                            headerCell('Unità', flex: 1, align: TextAlign.center),
                            headerCell('Giacenza', flex: 1, align: TextAlign.right),
                            headerCell('Ubicazione', flex: 3),
                            headerCell('Piani', flex: 1, align: TextAlign.center),
                            if (_canEdit)
                              const SizedBox(
                                width: 88,
                                child: Text(
                                  'Azioni',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    color: kTextDim,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const Divider(height: 1, color: kBorder),
                      Expanded(
                        child: ListView.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1, color: kBorder),
                          itemBuilder: (_, i) {
                            final it = filtered[i];
                            final used = usageCounts[it.id] ?? 0;
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 4,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          it.nome,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: kText,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        if (it.note.isNotEmpty)
                                          Text(
                                            it.note,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: kTextDim,
                                              fontSize: 11,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: labCategoryBadge(it.categoria),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 1,
                                    child: Text(
                                      it.unita,
                                      textAlign: TextAlign.center,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: kTextDim,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 1,
                                    child: Text(
                                      fmtLabNum(it.giacenza),
                                      textAlign: TextAlign.right,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: it.giacenza > 0 ? kText : kTextDim,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    flex: 3,
                                    child: Text(
                                      it.ubicazione.isEmpty ? '—' : it.ubicazione,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: kTextDim,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 1,
                                    child: Center(
                                      child: used == 0
                                          ? const Text(
                                              '0',
                                              style: TextStyle(
                                                color: kTextDim,
                                                fontSize: 12,
                                              ),
                                            )
                                          : InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              onTap: () => _showItemPlansUsage(it),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                        vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: kPrimary
                                                      .withValues(alpha: 0.14),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                    color: kPrimary
                                                        .withValues(alpha: 0.45),
                                                  ),
                                                ),
                                                child: Text(
                                                  '$used',
                                                  style: const TextStyle(
                                                    color: kPrimary,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                    ),
                                  ),
                                  if (_canEdit)
                                    SizedBox(
                                      width: 88,
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.end,
                                        children: [
                                          IconButton(
                                            tooltip: 'Modifica',
                                            icon: const Icon(
                                              Icons.edit_outlined,
                                              size: 18,
                                              color: kTextDim,
                                            ),
                                            onPressed: () async {
                                              final updated =
                                                  await showLabItemDialog(
                                                context,
                                                existing: it,
                                              );
                                              if (updated != null && mounted) {
                                                setState(() {});
                                                showAppInfo(
                                                    'Dotazione "${updated.nome}" aggiornata');
                                              }
                                            },
                                          ),
                                          IconButton(
                                            tooltip: used > 0
                                                ? 'Eliminazione bloccata: usato in $used ${used == 1 ? 'piano' : 'piani'}'
                                                : 'Elimina',
                                            icon: Icon(
                                              Icons.delete_outline,
                                              size: 18,
                                              color: used > 0
                                                  ? kBorder
                                                  : kError,
                                            ),
                                            onPressed: () =>
                                                _deleteItem(it, used),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // SCHEDA 3: FABBISOGNO CORSO
  // ═══════════════════════════════════════════════════════════════════════════

  List<Course> _openCourses() {
    final all = (widget.tm == null &&
            widget.directorUserId != null &&
            widget.directorUserId!.isNotEmpty)
        ? _courses.getCoursesForDirector(widget.directorUserId!)
        : _courses.getAllCourses();
    return [
      for (final c in all)
        if (c.courseStatus == CourseStatus.planning ||
            c.courseStatus == CourseStatus.active)
          c,
    ];
  }

  Widget _summaryCard({
    required String label,
    required String value,
    required String sub,
    required Color color,
    required IconData icon,
  }) =>
      Container(
        padding: const EdgeInsets.all(14),
        decoration: _flatCard(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kTextDim, fontSize: 12),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              sub,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: kTextDim, fontSize: 11),
            ),
          ],
        ),
      );

  Widget _buildNeedTab(double width) {
    final openCourses = _openCourses();
    if (openCourses.isEmpty) {
      return const Center(
        child: Text(
          'Nessun corso aperto disponibile',
          style: TextStyle(color: kTextDim),
        ),
      );
    }

    final course = openCourses
            .where((c) => c.id == _selectedCourseId)
            .firstOrNull ??
        openCourses.first;
    final need = _lab.courseNeed(course);
    final q = _needSearchCtrl.text.trim().toLowerCase();
    final rows = [
      for (final r in need.items)
        if ((!_onlyMissing || r.isMissing) &&
            (q.isEmpty ||
                r.item.nome.toLowerCase().contains(q) ||
                r.item.ubicazione.toLowerCase().contains(q)))
          r,
    ];

    final stationsSub = need.minStations != need.maxStations
        ? 'da ${need.minStations} a ${need.maxStations} nei task (${need.typicalPerPostazione}/post.)'
        : '${need.typicalPerPostazione} freq. per postazione';
    final coverageColor = need.totalTasksCount == 0
        ? kTextDim
        : (need.missingPlanTasks.isEmpty ? kAccent : kWarning);
    final missingColor = need.missingItemsCount > 0 ? kError : kAccent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            SizedBox(
              width: width >= 920 ? width - 430 : double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  labFieldLabel('Corso'),
                  DropdownButtonFormField<String>(
                    key: ValueKey(course.id),
                    initialValue: course.id,
                    isExpanded: true,
                    dropdownColor: kSurface,
                    style: const TextStyle(color: kText, fontSize: 13),
                    decoration: const InputDecoration(isDense: true),
                    items: [
                      for (final c in openCourses)
                        DropdownMenuItem(
                          value: c.id,
                          child: Text(
                            '${c.title} · ${c.courseStatus.label} (${c.attendeeIds.length} freq.)',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() {
                        _selectedCourseId = v;
                        _expandedNeedItems.clear();
                        _showMissingPlanTasks = false;
                      });
                    },
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Stampa fabbisogno',
              onSelected: (choice) async {
                switch (choice) {
                  case 'full':
                    final notes = await showLabNeedsNotesDialog(
                      context,
                      courseTitle: course.title,
                    );
                    if (notes == null || !mounted) return;
                    try {
                      await PdfExportService.downloadLabNeedsReport(
                        need,
                        notes: notes,
                      );
                    } catch (e) {
                      showAppError('Stampa PDF non riuscita: $e');
                    }
                  case 'procurement':
                    if (need.missingItems.isEmpty) {
                      showAppInfo(
                        'Nessuna voce da approvvigionare: le giacenze coprono tutto il fabbisogno.',
                      );
                      return;
                    }
                    try {
                      await PdfExportService.downloadLabProcurement(need);
                    } catch (e) {
                      showAppError('Stampa PDF non riuscita: $e');
                    }
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'full',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.assignment_outlined,
                      color: kPrimary,
                      size: 20,
                    ),
                    title: Text(
                      'Fabbisogno completo (giustificativo / riesame)',
                      style: TextStyle(color: kText, fontSize: 13),
                    ),
                  ),
                ),
                PopupMenuItem(
                  value: 'procurement',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.shopping_cart_outlined,
                      color: kWarning,
                      size: 20,
                    ),
                    title: Text(
                      'Solo da approvvigionare',
                      style: TextStyle(color: kText, fontSize: 13),
                    ),
                  ),
                ),
              ],
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: kPrimary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.print_outlined, size: 18, color: Colors.white),
                    SizedBox(width: 8),
                    Text(
                      'Stampa fabbisogno',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(width: 4),
                    Icon(Icons.arrow_drop_down, size: 18, color: Colors.white),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (width >= 760)
          Row(
            children: [
              Expanded(
                child: _summaryCard(
                  label: 'Frequentatori',
                  value: '${need.attendeeCount}',
                  sub: need.courseType?.code ?? course.courseTypeId,
                  color: kPrimary,
                  icon: Icons.people_outline,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _summaryCard(
                  label: 'Postazioni tipiche',
                  value: '${need.typicalStations}',
                  sub: stationsSub,
                  color: kPrimary,
                  icon: Icons.workspaces_outline,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _summaryCard(
                  label: 'Copertura piani',
                  value: '${need.plannedTasksCount}/${need.totalTasksCount}',
                  sub: need.missingPlanTasks.isEmpty
                      ? (need.draftPlansCount > 0
                          ? '${need.draftPlansCount} in bozza'
                          : 'Tutti i task pianificati')
                      : '${need.missingPlanTasks.length} senza piano',
                  color: coverageColor,
                  icon: Icons.assignment_turned_in_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _summaryCard(
                  label: 'Voci mancanti',
                  value: '${need.missingItemsCount}',
                  sub: need.missingItemsCount > 0
                      ? 'Da approvvigionare'
                      : 'Tutto disponibile',
                  color: missingColor,
                  icon: need.missingItemsCount > 0
                      ? Icons.warning_amber_rounded
                      : Icons.check_circle_outline,
                ),
              ),
            ],
          )
        else
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              SizedBox(
                width: (width - 44) / 2,
                child: _summaryCard(
                  label: 'Frequentatori',
                  value: '${need.attendeeCount}',
                  sub: need.courseType?.code ?? course.courseTypeId,
                  color: kPrimary,
                  icon: Icons.people_outline,
                ),
              ),
              SizedBox(
                width: (width - 44) / 2,
                child: _summaryCard(
                  label: 'Postazioni tipiche',
                  value: '${need.typicalStations}',
                  sub: stationsSub,
                  color: kPrimary,
                  icon: Icons.workspaces_outline,
                ),
              ),
              SizedBox(
                width: (width - 44) / 2,
                child: _summaryCard(
                  label: 'Copertura piani',
                  value: '${need.plannedTasksCount}/${need.totalTasksCount}',
                  sub: need.missingPlanTasks.isEmpty
                      ? 'Tutti pianificati'
                      : '${need.missingPlanTasks.length} senza piano',
                  color: coverageColor,
                  icon: Icons.assignment_turned_in_outlined,
                ),
              ),
              SizedBox(
                width: (width - 44) / 2,
                child: _summaryCard(
                  label: 'Voci mancanti',
                  value: '${need.missingItemsCount}',
                  sub: need.missingItemsCount > 0
                      ? 'Da approvvigionare'
                      : 'Tutto disponibile',
                  color: missingColor,
                  icon: need.missingItemsCount > 0
                      ? Icons.warning_amber_rounded
                      : Icons.check_circle_outline,
                ),
              ),
            ],
          ),
        if (need.missingPlanTasks.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            decoration: _flatCard(borderColor: kWarning.withValues(alpha: 0.6)),
            child: Column(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(
                      () => _showMissingPlanTasks = !_showMissingPlanTasks),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 9),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline,
                            color: kWarning, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${need.missingPlanTasks.length} task pratici del corso non hanno ancora un piano di laboratorio (esclusi dal calcolo)',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: kWarning,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Icon(
                          _showMissingPlanTasks
                              ? Icons.expand_less
                              : Icons.expand_more,
                          color: kWarning,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_showMissingPlanTasks) ...[
                  const Divider(height: 1, color: kBorder),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 170),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: need.missingPlanTasks.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, color: kBorder),
                      itemBuilder: (_, i) {
                        final r = need.missingPlanTasks[i];
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'M${r.module.displayCode} · ${r.submodule.code} · Task ${r.task.programTaskId}: ${r.task.name}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: kText,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              if (_canEdit)
                                TextButton(
                                  onPressed: () => _openPlanEditor(r),
                                  child: const Text('Compila piano'),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _needSearchCtrl,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(color: kText, fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Cerca articolo nel fabbisogno…',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: _needSearchCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Cancella',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(_needSearchCtrl.clear),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            FilterChip(
              label: const Text('Solo da approvvigionare'),
              selected: _onlyMissing,
              onSelected: (v) => setState(() => _onlyMissing = v),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    need.items.isEmpty
                        ? 'Nessun materiale previsto nei piani di questo corso.'
                        : (_onlyMissing
                            ? 'Nessuna voce mancante: le giacenze coprono tutto.'
                            : 'Nessun articolo trovato.'),
                    style: const TextStyle(color: kTextDim),
                  ),
                )
              : Container(
                  decoration: _flatCard(),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      Container(
                        color: kSurface,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        child: const Row(
                          children: [
                            Expanded(
                              flex: 4,
                              child: Text(
                                'Articolo',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: kTextDim,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                'Categoria',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: kTextDim,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                'Fabbisogno',
                                textAlign: TextAlign.right,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: kTextDim,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                'Giacenza',
                                textAlign: TextAlign.right,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: kTextDim,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                'Mancanza',
                                textAlign: TextAlign.right,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: kTextDim,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            SizedBox(width: 32),
                          ],
                        ),
                      ),
                      const Divider(height: 1, color: kBorder),
                      Expanded(
                        child: ListView.separated(
                          itemCount: rows.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1, color: kBorder),
                          itemBuilder: (_, i) {
                            final r = rows[i];
                            final expanded =
                                _expandedNeedItems.contains(r.item.id);
                            final missing = r.isMissing;
                            final u = r.item.unita;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                InkWell(
                                  onTap: () => setState(() {
                                    if (!expanded) {
                                      _expandedNeedItems.add(r.item.id);
                                    } else {
                                      _expandedNeedItems.remove(r.item.id);
                                    }
                                  }),
                                  child: Container(
                                    color: missing
                                        ? kError.withValues(alpha: 0.06)
                                        : null,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 10),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 4,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                r.item.nome,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color:
                                                      missing ? kError : kText,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              Text(
                                                [
                                                  if (r.item.ubicazione
                                                      .isNotEmpty)
                                                    r.item.ubicazione,
                                                  '${r.usages.length} task',
                                                  r.item.categoria.isConsumable
                                                      ? 'somma consumi'
                                                      : 'picco riusabile',
                                                ].join(' · '),
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: kTextDim,
                                                  fontSize: 11,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Expanded(
                                          flex: 2,
                                          child: Align(
                                            alignment: Alignment.centerLeft,
                                            child: labCategoryBadge(
                                                r.item.categoria),
                                          ),
                                        ),
                                        Expanded(
                                          flex: 2,
                                          child: Text(
                                            '${fmtLabNum(r.fabbisogno)} $u',
                                            textAlign: TextAlign.right,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: kText,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          flex: 2,
                                          child: Text(
                                            '${fmtLabNum(r.giacenza)} $u',
                                            textAlign: TextAlign.right,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: kTextDim,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          flex: 2,
                                          child: Text(
                                            missing
                                                ? '${fmtLabNum(r.mancanza)} $u'
                                                : '0',
                                            textAlign: TextAlign.right,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color:
                                                  missing ? kError : kAccent,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 32,
                                          child: Icon(
                                            expanded
                                                ? Icons.expand_less
                                                : Icons.expand_more,
                                            color: kTextDim,
                                            size: 20,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (expanded)
                                  Container(
                                    color: kSurface,
                                    padding: const EdgeInsets.fromLTRB(
                                        24, 8, 16, 10),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          r.item.categoria.isConsumable
                                              ? 'Task che lo usano (fabbisogno = somma sui task):'
                                              : 'Task che lo usano (fabbisogno = massimo tra i task):',
                                          style: const TextStyle(
                                            color: kTextDim,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        for (final us in r.usages)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                bottom: 4),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    'M${us.taskRef.module.displayCode} · ${us.taskRef.submodule.code} · '
                                                    'Task ${us.taskRef.task.programTaskId}: ${us.taskRef.task.name}',
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: kText,
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 12),
                                                Text(
                                                  '${fmtLabNum(us.qtyForTask)} $u '
                                                  '(${us.per == LabMaterial.perFrequentatore ? '${need.attendeeCount} freq.' : '${us.stations} post.'})',
                                                  style: const TextStyle(
                                                    color: kPrimary,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
