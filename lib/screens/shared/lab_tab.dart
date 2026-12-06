import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;

import '../../models/course_models.dart';
import '../../models/lab_models.dart';
import '../../models/reference_models.dart';
import '../../models/user_models.dart';
import '../../services/course_service.dart';
import '../../services/gh_db_service.dart';
import '../../services/lab_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/reference_service.dart';
import '../../services/user_service.dart';
import '../../theme.dart';
import '../../utils/snackbar.dart';
import 'lab_widgets.dart';

enum _PlanStatusFilter { all, missing, draft, approved }

class _ItemEditRow {
  _ItemEditRow({
    required this.keyId,
    required this.original,
    required this.isNew,
    required this.categoria,
    required String nome,
    required String unita,
    required String giacenzaText,
    required String scortaText,
    this.taratura,
  })  : nomeCtrl = TextEditingController(text: nome),
        unitaCtrl = TextEditingController(text: unita),
        giacenzaCtrl = TextEditingController(text: giacenzaText),
        scortaCtrl = TextEditingController(text: scortaText);

  final String keyId;
  final LabItem? original;
  final bool isNew;
  LabCategory categoria;
  String? taratura;
  final TextEditingController nomeCtrl;
  final TextEditingController unitaCtrl;
  final TextEditingController giacenzaCtrl;
  final TextEditingController scortaCtrl;
  final FocusNode nomeFocus = FocusNode();
  final FocusNode giacenzaFocus = FocusNode();

  void dispose() {
    nomeCtrl.dispose();
    unitaCtrl.dispose();
    giacenzaCtrl.dispose();
    scortaCtrl.dispose();
    nomeFocus.dispose();
    giacenzaFocus.dispose();
  }
}

class LabTab extends StatefulWidget {
  const LabTab({
    super.key,
    this.tm,
    this.directorUserId,
    this.onReload,
    this.labService,
    this.courseTypes,
    this.courses,
  });

  final AppUser? tm;
  final String? directorUserId;
  final Future<void> Function()? onReload;
  final LabService? labService;
  final List<CourseTypeInfo>? courseTypes;
  final List<Course>? courses;

  @override
  State<LabTab> createState() => _LabTabState();
}

class _LabTabState extends State<LabTab>
    with SingleTickerProviderStateMixin {
  final _defaultLab = LabService();
  LabService get _lab => widget.labService ?? _defaultLab;
  final _ref = ReferenceService();
  final _courses = CourseService();

  late final TabController _tabCtrl = TabController(length: 3, vsync: this);
  bool _reloading = false;

  // Tab 1: Piani dei task
  String? _selectedTypeId;
  int? _selectedTaskId;
  final _planSearchCtrl = TextEditingController();
  _PlanStatusFilter _planStatus = _PlanStatusFilter.all;

  // Tab 2: Dotazioni
  final _itemSearchCtrl = TextEditingController();
  LabCategory? _itemCatFilter;
  bool _onlyLowStock = false;
  bool _onlyCalDue = false;
  final Map<LabCategory, bool> _dotExpanded = {};
  final Set<String> _expandedItemIds = {};
  bool _editingItems = false;
  bool _savingItems = false;
  int _newItemSeq = 0;
  final List<_ItemEditRow> _itemDrafts = [];
  final Set<String> _deletedItemIds = {};

  // Tab 3: Fabbisogno corso
  String? _selectedCourseId;
  final _needSearchCtrl = TextEditingController();
  bool _onlyMissing = false;
  final Map<String, Map<LabCategory, bool>> _needExpandedByCourse = {};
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
    _disposeItemDrafts();
    _tabCtrl.dispose();
    _planSearchCtrl.dispose();
    _itemSearchCtrl.dispose();
    _needSearchCtrl.dispose();
    super.dispose();
  }

  void _disposeItemDrafts() {
    for (final d in _itemDrafts) {
      d.dispose();
    }
    _itemDrafts.clear();
  }

  void _onDbChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _reload() async {
    if (_reloading) return;
    if (_editingItems && _editChangeCount() > 0) {
      final discard = await _confirmDiscardItemEdits();
      if (!discard || !mounted) return;
    }
    if (_editingItems) _exitItemEditMode();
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
  Future<void> _approveAll(
    CourseTypeInfo? selType,
    List<CourseTypeInfo> types,
  ) async {
    final piani = _lab.getPiani();
    List<int> drafts(Iterable<CourseTypeInfo> list) {
      final seen = <int>{};
      return [
        for (final t in list)
          for (final m in t.modules)
            for (final s in m.submodules)
              for (final k in s.practicalTasks)
                if ((piani['${k.id}']?.bozza ?? false) && seen.add(k.id)) k.id,
      ];
    }

    final all = drafts(types);
    final mine = selType != null ? drafts([selType]) : all;
    final ok = await askLabApproval(
      context,
      title: 'Approva le bozze',
      message: selType == null
          ? 'Approva tutte le bozze (${all.length}) così come sono. '
              'Il direttore e gli istruttori li vedranno come definitivi.'
          : 'Approva i piani in bozza così come sono. '
              'Il direttore e gli istruttori li vedranno come definitivi.',
      scopes: selType == null
          ? const []
          : [
              ('Solo ${selType.code}', mine.length),
              ('Tutti i tipi corso', all.length),
            ],
    );
    if (ok == null) return;
    try {
      final ids = selType != null && ok.$1 == 0 ? mine : all;
      final n = await _lab.approvePlans(ids, newRev: ok.$2);
      if (!mounted) return;
      setState(() {});
      showAppInfo('$n ${n == 1 ? 'piano approvato' : 'piani approvati'}');
    } catch (e) {
      showAppError('Approvazione non riuscita: $e');
    }
  }

  Future<CourseTypeInfo?> _pickCourseTypeForManual(
    List<CourseTypeInfo> types,
    Map<String, LabPlan> visiblePiani,
  ) {
    return showDialog<CourseTypeInfo>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: const Text(
          'Stampa manuale · Tipo corso',
          style: TextStyle(color: kText),
        ),
        content: SizedBox(
          width: wideDialogW(ctx, 460),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 380),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: types.length,
              separatorBuilder: (_, __) =>
                  const Divider(height: 1, color: kBorder),
              itemBuilder: (_, i) {
                final ct = types[i];
                final tasks = LabService.tasksForCourseType(ct);
                final planned = tasks
                    .where((r) => visiblePiani.containsKey('${r.task.id}'))
                    .length;
                return ListTile(
                  dense: true,
                  onTap: () => Navigator.pop(ctx, ct),
                  title: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: kPrimary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                              color: kPrimary.withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          ct.code,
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
                          ct.name,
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
                    '${tasks.length} task pratici · $planned con piano',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kTextDim, fontSize: 11),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: kTextDim,
                    size: 18,
                  ),
                );
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annulla'),
          ),
        ],
      ),
    );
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
    Map<String, LabPlan> visiblePiani,
    Map<String, LabItem> itemsMap,
  ) async {
    final includeDrafts = _canEdit
        ? await showLabManualPrintDialog(
            context,
            courseType: courseType,
            piani: visiblePiani,
          )
        : false;
    if (includeDrafts == null || !mounted) return;
    try {
      await PdfExportService.downloadLabManual(
        courseType: courseType,
        piani: visiblePiani,
        itemsMap: itemsMap,
        includeDrafts: includeDrafts,
      );
    } catch (e) {
      showAppError('Stampa manuale non riuscita: $e');
    }
  }

  Widget _buildPlansTab(double width) {
    final types = widget.courseTypes ?? _ref.getCourseTypes();
    if (types.isEmpty) {
      return const Center(
        child: Text(
          'Nessun tipo corso configurato',
          style: TextStyle(color: kTextDim),
        ),
      );
    }
    final selType = types.where((t) => t.id == _selectedTypeId).firstOrNull;
    final activeTypes = selType != null ? [selType] : types;
    final piani = _lab.getPiani();
    final visiblePiani = _canEdit
        ? piani
        : {
            for (final e in piani.entries)
              if (!e.value.bozza) e.key: e.value,
          };
    final itemsMap = _lab.getItemsMap();

    final q = _planSearchCtrl.text.trim().toLowerCase();
    final searching = q.isNotEmpty;

    bool matchesTask(LabTaskRef ref, LabPlan? p) {
      if (!_canEdit) {
        if (p == null || p.bozza) return false;
      } else {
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
      }
      if (q.isEmpty) return true;
      final t = ref.task;
      final s = ref.submodule;
      final m = ref.module;
      final hay = [
        'task ${t.programTaskId}',
        t.name,
        s.code,
        s.name,
        'm${m.displayCode}',
        m.name,
        ref.courseType?.code ?? '',
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }

    final groups = LabService.groupTasksByModule(
      activeTypes,
      visiblePiani,
      where: matchesTask,
    );

    LabTaskRef? findSelectedRef() {
      if (_selectedTaskId == null) return null;
      if (!_canEdit && !visiblePiani.containsKey('$_selectedTaskId')) {
        return null;
      }
      for (final ct in activeTypes) {
        for (final m in ct.modules) {
          for (final s in m.submodules) {
            for (final t in s.practicalTasks) {
              if (t.id == _selectedTaskId) {
                return LabTaskRef(
                  courseType: ct,
                  module: m,
                  submodule: s,
                  task: t,
                );
              }
            }
          }
        }
      }
      return null;
    }

    final selectedRef = findSelectedRef();
    final split = width >= 960;
    final wide = width >= 900;

    void openTask(LabTaskRef taskRef) {
      setState(() => _selectedTaskId = taskRef.task.id);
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
                visiblePiani['${taskRef.task.id}'],
                _lab.getItemsMap(),
                onClose: () => Navigator.pop(ctx),
              ),
            ),
          ),
        );
      }
    }

    final hasDrafts = _canEdit &&
        types.any((t) => t.modules.any((m) => m.submodules.any((s) =>
            s.practicalTasks.any((k) => piani['${k.id}']?.bozza ?? false))));
    final hasAnyTasksInActive = activeTypes.any(
      (ct) => ct.modules
          .any((m) => m.submodules.any((s) => s.practicalTasks.isNotEmpty)),
    );

    final actionButtons = <Widget>[
      if (hasDrafts)
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: kAccent),
          onPressed: () => _approveAll(selType, types),
          icon: const Icon(Icons.verified_outlined, size: 17),
          label: const Text('Approva bozze'),
        ),
      OutlinedButton.icon(
        onPressed: () async {
          final target = selType ??
              (types.length == 1
                  ? types.single
                  : await _pickCourseTypeForManual(types, visiblePiani));
          if (target != null && mounted) {
            await _printManual(target, visiblePiani, itemsMap);
          }
        },
        icon: const Icon(Icons.print_outlined, size: 17),
        label: const Text('Stampa manuale'),
      ),
    ];

    final listPane = groups.isEmpty
        ? Center(
            child: Text(
              !_canEdit
                  ? (searching
                      ? 'Nessun task trovato con questi filtri'
                      : 'Nessun piano di laboratorio disponibile')
                  : (!hasAnyTasksInActive &&
                          !searching &&
                          _planStatus == _PlanStatusFilter.all
                      ? 'Nessun task pratico definito per questo tipo corso'
                      : 'Nessun task trovato con questi filtri'),
              style: const TextStyle(color: kTextDim),
            ),
          )
        : LabModuleAccordionList(
            groups: groups,
            filterKey:
                '$searching/$_selectedTypeId/${_canEdit ? _planStatus : 'approved'}',
            searching: searching,
            ellipsis: true,
            showStatus: _canEdit,
            selectedTaskId: split ? _selectedTaskId : null,
            onOpenTask: openTask,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!wide && actionButtons.isNotEmpty) ...[
          Wrap(spacing: 8, runSpacing: 6, children: actionButtons),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _planSearchCtrl,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(color: kText, fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Cerca task, modulo o sottomodulo…',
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
            if (types.length > 1) ...[
              const SizedBox(width: 8),
              LabCourseMenuButton(
                types: types,
                selectedTypeId: _selectedTypeId,
                onSelected: (v) => setState(() => _selectedTypeId = v),
              ),
            ],
            if (wide)
              for (final b in actionButtons) ...[
                const SizedBox(width: 8),
                b,
              ],
          ],
        ),
        if (_canEdit) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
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
        ],
        const SizedBox(height: 10),
        Expanded(
          child: split
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 5, child: listPane),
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
                                visiblePiani['${selectedRef.task.id}'],
                                itemsMap,
                              ),
                      ),
                    ),
                  ],
                )
              : listPane,
        ),
      ],
    );
  }

  Widget _taskSheet(
    LabTaskRef taskRef,
    LabPlan? rawPlan,
    Map<String, LabItem> itemsMap, {
    VoidCallback? onClose,
  }) {
    final plan = (!_canEdit && (rawPlan?.bozza ?? false)) ? null : rawPlan;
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
                  if (_canEdit) ...[
                    const SizedBox(width: 8),
                    labStatusBadge(plan),
                  ],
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
                  if (taskRef.courseType != null) taskRef.courseType!.code,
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
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _canEdit
                          ? 'Nessun piano di laboratorio ancora inserito per questo task.'
                          : 'Piano non ancora disponibile',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: kTextDim),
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
                                    child: Text(
                                      item?.nome ??
                                          'Articolo non trovato (${mat.item})',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: kText,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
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
  // HELPER CONDIVISI TABELLE (DOTAZIONI / FABBISOGNO CORSO)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _tableHeaderLabel(
    String label, {
    TextAlign align = TextAlign.left,
  }) =>
      Text(
        label,
        textAlign: align,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: kTextDim,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      );

  Widget _ellipsisTooltipText(
    String text, {
    TextStyle? style,
  }) =>
      Row(
        children: [
          Flexible(
            child: Tooltip(
              message: text,
              child: Text(
                text,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
          ),
        ],
      );

  Widget _buildSearchField(TextEditingController ctrl, String hint) =>
      TextField(
        controller: ctrl,
        onChanged: (_) => setState(() {}),
        style: const TextStyle(color: kText, fontSize: 13),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          prefixIcon: const Icon(Icons.search, size: 18),
          suffixIcon: ctrl.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Cancella',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => setState(ctrl.clear),
                ),
        ),
      );

  List<(LabCategory, List<T>)> _groupByCategory<T>(
    Iterable<T> items,
    LabCategory Function(T) categoryOf,
  ) {
    final buckets = {for (final c in LabCategory.values) c: <T>[]};
    for (final it in items) {
      buckets[categoryOf(it)]!.add(it);
    }
    return [
      for (final c in LabCategory.values)
        if (buckets[c]!.isNotEmpty) (c, buckets[c]!),
    ];
  }

  Widget _expandAllButton({
    required bool allExpanded,
    required bool disabled,
    required VoidCallback onPressed,
  }) =>
      TextButton.icon(
        onPressed: disabled ? null : onPressed,
        icon: Icon(
          allExpanded ? Icons.unfold_less : Icons.unfold_more,
          size: 17,
        ),
        label: Text(allExpanded ? 'Comprimi tutto' : 'Espandi tutto'),
      );

  Widget _categoryAccordionList<T>({
    required List<(LabCategory, List<T>)> groups,
    required bool forceExpandAll,
    required bool Function(LabCategory cat, List<T> items) isExpanded,
    required void Function(LabCategory cat, bool nextExpanded) onToggle,
    required ({String label, Color color})? Function(
            LabCategory cat, List<T> items)
        alertFor,
    required List<Widget> Function(LabCategory cat) headerColumnsFor,
    required Widget Function(LabCategory cat, T item) buildRow,
    double Function(LabCategory cat)? minTableWidthFor,
  }) {
    return LayoutBuilder(
      builder: (_, box) => ListView.separated(
        itemCount: groups.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, gi) {
          final (cat, items) = groups[gi];
          final alert = alertFor(cat, items);
          final expanded = forceExpandAll || isExpanded(cat, items);
          final minW = minTableWidthFor?.call(cat) ?? 0.0;
          final tableContent = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: kSurface,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                child: Row(children: headerColumnsFor(cat)),
              ),
              const Divider(height: 1, color: kBorder),
              for (var ri = 0; ri < items.length; ri++) ...[
                if (ri > 0) const Divider(height: 1, color: kBorder),
                buildRow(cat, items[ri]),
              ],
            ],
          );

          return Container(
            decoration: _flatCard(),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: forceExpandAll
                      ? null
                      : () => onToggle(cat, !expanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 11),
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: labCategoryColor(cat),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            cat.groupLabel,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: kText,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (alert != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: alert.color.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                  color: alert.color.withValues(alpha: 0.4)),
                            ),
                            child: Text(
                              alert.label,
                              style: TextStyle(
                                color: alert.color,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 10),
                        Text(
                          '${items.length} ${items.length == 1 ? 'voce' : 'voci'}',
                          style: const TextStyle(
                            color: kTextDim,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          expanded ? Icons.expand_less : Icons.expand_more,
                          size: 19,
                          color: kTextDim,
                        ),
                      ],
                    ),
                  ),
                ),
                if (expanded) ...[
                  const Divider(height: 1, color: kBorder),
                  if (minW > 0 && box.maxWidth < minW)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(width: minW, child: tableContent),
                    )
                  else
                    tableContent,
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _categoryFilterButton() => PopupMenuButton<String>(
        tooltip: 'Categoria',
        initialValue: _itemCatFilter?.value ?? '',
        onSelected: (v) => setState(() {
          _itemCatFilter = v.isEmpty ? null : LabCategory.fromString(v);
        }),
        itemBuilder: (_) => [
          const PopupMenuItem(value: '', child: Text('Tutte le categorie')),
          for (final c in LabCategory.values)
            PopupMenuItem(value: c.value, child: Text(c.groupLabel)),
        ],
        child: Chip(
          avatar: Icon(
            Icons.filter_list,
            size: 18,
            color: _itemCatFilter == null ? kTextDim : Colors.white,
          ),
          label: Text(
            _itemCatFilter?.groupLabel ?? 'Categoria: Tutte',
            style: TextStyle(
              color: _itemCatFilter == null ? kText : Colors.white,
              fontSize: 12,
              fontWeight:
                  _itemCatFilter == null ? FontWeight.normal : FontWeight.w600,
            ),
          ),
          backgroundColor: _itemCatFilter == null ? null : kPrimary,
        ),
      );

  // ═══════════════════════════════════════════════════════════════════════════
  // SCHEDA 2: DOTAZIONI
  // ═══════════════════════════════════════════════════════════════════════════

  List<Course> _allCoursesForLookup() {
    if (widget.courses != null) return widget.courses!;
    return _courses.getAllCourses();
  }

  String _resolveCourseTitle(String courseId) {
    for (final c in _allCoursesForLookup()) {
      if (c.id == courseId) return c.title;
    }
    return courseId;
  }

  String _resolveUserName(String userId) {
    if (userId.isEmpty) return '—';
    if (widget.tm != null && widget.tm!.id == userId) {
      return widget.tm!.fullName;
    }
    return UserService().findById(userId)?.fullName ?? userId;
  }

  ({String label, Color color})? _dotAlertFor(
    LabCategory cat,
    List<LabItem> items,
  ) {
    var low = 0;
    var calExp = 0;
    var calSoon = 0;
    for (final it in items) {
      if (it.isLowStock) low++;
      if (cat == LabCategory.strumento) {
        switch (it.calibrationStatus()) {
          case LabCalibrationStatus.expired:
            calExp++;
          case LabCalibrationStatus.expiringSoon:
            calSoon++;
          case LabCalibrationStatus.none:
          case LabCalibrationStatus.ok:
            break;
        }
      }
    }
    final calDue = calExp + calSoon;
    if (low == 0 && calDue == 0) return null;
    if (calDue == 0) {
      return (label: '$low sotto scorta', color: kWarning);
    }
    final calText = calExp > 0 && calSoon == 0
        ? '$calExp ${calExp == 1 ? 'taratura scaduta' : 'tarature scadute'}'
        : (calExp == 0
            ? '$calSoon ${calSoon == 1 ? 'taratura in scadenza' : 'tarature in scadenza'}'
            : '$calDue tarature ($calExp scad.)');
    final color = calExp > 0 ? kError : kWarning;
    if (low == 0) return (label: calText, color: color);
    return (label: '$low sotto scorta · $calText', color: color);
  }

  ({String label, Color color})? _dotDraftAlertFor(
    LabCategory cat,
    List<_ItemEditRow> rows,
  ) =>
      _dotAlertFor(cat, [
        for (final r in rows)
          LabItem(
            id: r.keyId,
            nome: r.nomeCtrl.text.trim(),
            categoria: r.categoria,
            unita: r.unitaCtrl.text.trim(),
            giacenza: parseLabDecimal(r.giacenzaCtrl.text) ?? 0,
            scortaMin: r.scortaCtrl.text.trim().isEmpty
                ? null
                : parseLabDecimal(r.scortaCtrl.text),
            taratura:
                r.categoria == LabCategory.strumento ? r.taratura : null,
          ),
      ]);

  Future<void> _printInventory() async {
    try {
      await PdfExportService.downloadLabInventory(_lab.getItems());
    } catch (e) {
      showAppError('Stampa inventario non riuscita: $e');
    }
  }

  Future<void> _openMovementDialog({required bool isUnload}) async {
    final mov = await showLabMovementDialog(
      context,
      isUnload: isUnload,
      labService: _lab,
      by: widget.tm?.id ?? '',
      courses: _openCourses(),
    );
    if (mov == null || !mounted) return;
    setState(() {});
    final item = _lab.getItemsMap()[mov.item];
    final unit = item?.unita ?? '';
    final sign = mov.qta > 0 ? '+' : '';
    showAppInfo(
      '${isUnload ? 'Scarico' : 'Carico'} registrato: $sign${fmtLabNum(mov.qta)} $unit',
    );
  }

  void _enterItemEditMode() {
    _disposeItemDrafts();
    _deletedItemIds.clear();
    _expandedItemIds.clear();
    for (final it in _lab.getItems()) {
      _itemDrafts.add(_ItemEditRow(
        keyId: it.id,
        original: it,
        isNew: false,
        categoria: it.categoria,
        nome: it.nome,
        unita: it.unita,
        giacenzaText: fmtLabNum(it.giacenza),
        scortaText: it.scortaMin != null ? fmtLabNum(it.scortaMin!) : '',
        taratura: it.categoria == LabCategory.strumento ? it.taratura : null,
      ));
    }
    setState(() => _editingItems = true);
  }

  void _exitItemEditMode() {
    _disposeItemDrafts();
    _deletedItemIds.clear();
    _editingItems = false;
  }

  void _addNewItemRow(LabCategory cat) {
    final row = _ItemEditRow(
      keyId: 'new-${_newItemSeq++}',
      original: null,
      isNew: true,
      categoria: cat,
      nome: '',
      unita: 'pz',
      giacenzaText: '0',
      scortaText: '',
    );
    setState(() {
      _itemDrafts.insert(0, row);
      _dotExpanded[cat] = true;
      if (_itemCatFilter != null && _itemCatFilter != cat) {
        _itemCatFilter = cat;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) row.nomeFocus.requestFocus();
    });
  }

  void _deleteEditRow(_ItemEditRow r) {
    setState(() {
      _itemDrafts.remove(r);
      if (!r.isNew && r.original != null) {
        _deletedItemIds.add(r.original!.id);
      }
      r.dispose();
    });
  }

  String? _nomeError(_ItemEditRow r) =>
      r.nomeCtrl.text.trim().isEmpty ? 'Nome obbligatorio' : null;

  String? _unitaError(_ItemEditRow r) =>
      r.unitaCtrl.text.trim().isEmpty ? 'Unità obbligatoria' : null;

  String? _giacError(_ItemEditRow r) {
    final v = parseLabDecimal(r.giacenzaCtrl.text);
    if (v == null || !v.isFinite || v < 0) return 'Numero ≥ 0';
    return null;
  }

  String? _scortaError(_ItemEditRow r) {
    final raw = r.scortaCtrl.text.trim();
    if (raw.isEmpty) return null;
    final v = parseLabDecimal(raw);
    if (v == null || !v.isFinite || v < 0) return 'Numero ≥ 0';
    return null;
  }

  bool _isNomeChanged(_ItemEditRow r) {
    if (r.isNew) return true;
    return r.nomeCtrl.text.trim() != r.original!.nome;
  }

  bool _isCatChanged(_ItemEditRow r) {
    if (r.isNew) return true;
    return r.categoria != r.original!.categoria;
  }

  bool _isUnitaChanged(_ItemEditRow r) {
    if (r.isNew) return true;
    return r.unitaCtrl.text.trim() != r.original!.unita;
  }

  bool _isGiacChanged(_ItemEditRow r) {
    if (r.isNew) return true;
    final parsed = parseLabDecimal(r.giacenzaCtrl.text);
    if (parsed == null) return true;
    return parsed != r.original!.giacenza;
  }

  bool _isScortaChanged(_ItemEditRow r) {
    if (r.isNew) return true;
    final raw = r.scortaCtrl.text.trim();
    if (raw.isEmpty) return r.original!.scortaMin != null;
    final parsed = parseLabDecimal(raw);
    if (parsed == null) return true;
    return parsed != r.original!.scortaMin;
  }

  bool _isTaraturaChanged(_ItemEditRow r) {
    if (r.isNew) return true;
    final eff = r.categoria == LabCategory.strumento ? r.taratura : null;
    return eff != r.original!.taratura;
  }

  bool _isRowChanged(_ItemEditRow r) =>
      r.isNew ||
      _isNomeChanged(r) ||
      _isCatChanged(r) ||
      _isUnitaChanged(r) ||
      _isGiacChanged(r) ||
      _isScortaChanged(r) ||
      _isTaraturaChanged(r);

  int _editChangeCount() {
    var n = _deletedItemIds.length;
    for (final r in _itemDrafts) {
      if (_isRowChanged(r)) n++;
    }
    return n;
  }

  bool _hasEditValidationErrors() => _itemDrafts.any(
        (r) =>
            _nomeError(r) != null ||
            _unitaError(r) != null ||
            _giacError(r) != null ||
            _scortaError(r) != null,
      );

  Future<bool> _confirmDiscardItemEdits() async {
    final n = _editChangeCount();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Annullare le modifiche?',
            style: TextStyle(color: kText)),
        content: Text(
          'Ci sono $n ${n == 1 ? 'modifica non salvata' : 'modifiche non salvate'}. Vuoi uscire senza salvare?',
          style: const TextStyle(color: kTextDim),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Resta'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kError),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Scarta modifiche'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _requestCancelItemEditMode() async {
    if (_editChangeCount() > 0) {
      final discard = await _confirmDiscardItemEdits();
      if (!discard || !mounted) return;
    }
    setState(_exitItemEditMode);
  }

  Future<void> _saveItemEdits() async {
    if (_savingItems || _hasEditValidationErrors()) return;
    final toSave = <LabItem>[
      for (final r in _itemDrafts)
        if (_isRowChanged(r))
          () {
            final giac = parseLabDecimal(r.giacenzaCtrl.text)!;
            final scortaRaw = r.scortaCtrl.text.trim();
            final scorta =
                scortaRaw.isEmpty ? null : parseLabDecimal(scortaRaw);
            final nome = r.nomeCtrl.text.trim();
            final unita = r.unitaCtrl.text.trim();
            final tar =
                r.categoria == LabCategory.strumento ? r.taratura : null;
            return r.isNew || r.original == null
                ? LabItem(
                    id: '',
                    nome: nome,
                    categoria: r.categoria,
                    unita: unita,
                    giacenza: giac,
                    scortaMin: scorta,
                    taratura: tar,
                  )
                : r.original!.copyWith(
                    nome: nome,
                    categoria: r.categoria,
                    unita: unita,
                    giacenza: giac,
                    scortaMin: scorta,
                    taratura: tar,
                  );
          }(),
    ];
    final delIds = Set<String>.from(_deletedItemIds);
    final totalChanges = toSave.length + delIds.length;
    if (totalChanges == 0) {
      setState(_exitItemEditMode);
      return;
    }

    setState(() => _savingItems = true);
    try {
      await _lab.saveItems(
        toSave,
        deleteIds: delIds,
        by: widget.tm?.id ?? '',
      );
      if (!mounted) return;
      setState(() {
        _savingItems = false;
        _exitItemEditMode();
      });
      showAppInfo(
        'Dotazioni salvate ($totalChanges ${totalChanges == 1 ? 'modifica' : 'modifiche'})',
      );
    } catch (e) {
      showAppError('Salvataggio dotazioni non riuscito: $e');
      if (mounted) setState(() => _savingItems = false);
    }
  }

  void _focusNextGiacenza(_ItemEditRow current, List<_ItemEditRow> order) {
    final idx = order.indexOf(current);
    if (idx < 0 || idx + 1 >= order.length) return;
    final next = order[idx + 1];
    next.giacenzaFocus.requestFocus();
    next.giacenzaCtrl.selection = TextSelection(
      baseOffset: 0,
      extentOffset: next.giacenzaCtrl.text.length,
    );
    final ctx = next.giacenzaFocus.context;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.3,
        duration: const Duration(milliseconds: 120),
      );
    }
  }

  InputDecoration _editCellDecoration({
    required String hint,
    required bool changed,
    required String? error,
  }) {
    final borderColor = error != null ? kError : (changed ? kWarning : kBorder);
    final borderWidth = error != null || changed ? 1.4 : 1.0;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: borderColor, width: borderWidth),
    );
    return InputDecoration(
      isDense: true,
      hintText: hint,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
          color: error != null ? kError : (changed ? kWarning : kPrimary),
          width: 1.6,
        ),
      ),
    );
  }

  Widget _buildItemsTab(double width) {
    final usageCounts = _lab.itemUsageCounts(includeDrafts: _canEdit);
    final usagesByItem = _lab.itemUsagesByItem(includeDrafts: _canEdit);
    final q = _itemSearchCtrl.text.trim().toLowerCase();

    if (!_editingItems) {
      final allItems = _lab.getItems();
      final filtered = [
        for (final it in allItems)
          if ((_itemCatFilter == null || it.categoria == _itemCatFilter) &&
              (!_onlyLowStock || it.isLowStock) &&
              (!_onlyCalDue ||
                  (it.categoria == LabCategory.strumento &&
                      it.calibrationDue())) &&
              (q.isEmpty ||
                  it.nome.toLowerCase().contains(q) ||
                  it.note.toLowerCase().contains(q)))
            it,
      ];
      final grouped = _groupByCategory(filtered, (it) => it.categoria);
      final forceExpand = q.isNotEmpty ||
          _onlyLowStock ||
          _onlyCalDue ||
          _itemCatFilter != null;

      bool isCatExpanded(LabCategory cat, List<LabItem> items) =>
          _dotExpanded[cat] ?? _dotAlertFor(cat, items) != null;

      final allExpanded = grouped.isNotEmpty &&
          grouped.every((g) => forceExpand || isCatExpanded(g.$1, g.$2));

      final printMenu = PopupMenuButton<String>(
        tooltip: 'Stampa dotazioni',
        onSelected: (choice) {
          if (choice == 'inventory') _printInventory();
        },
        itemBuilder: (_) => const [
          PopupMenuItem(
            value: 'inventory',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.fact_check_outlined,
                color: kPrimary,
                size: 20,
              ),
              title: Text(
                'Stampa inventario fisico (PDF)',
                style: TextStyle(color: kText, fontSize: 13),
              ),
            ),
          ),
        ],
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: kCard,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: kBorder),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.print_outlined, size: 17, color: kText),
              SizedBox(width: 6),
              Text(
                'Stampa',
                style: TextStyle(
                  color: kText,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(width: 2),
              Icon(Icons.arrow_drop_down, size: 18, color: kTextDim),
            ],
          ),
        ),
      );

      final actionWidgets = <Widget>[
        _categoryFilterButton(),
        printMenu,
        if (_canEdit) ...[
          OutlinedButton.icon(
            onPressed: () => _openMovementDialog(isUnload: false),
            icon: const Icon(Icons.add_box_outlined, size: 17),
            label: const Text('Carico'),
          ),
          OutlinedButton.icon(
            onPressed: () => _openMovementDialog(isUnload: true),
            icon: const Icon(Icons.indeterminate_check_box_outlined, size: 17),
            label: const Text('Scarico'),
          ),
          FilledButton.icon(
            onPressed: _enterItemEditMode,
            icon: const Icon(Icons.edit_outlined, size: 17),
            label: const Text('Modifica'),
          ),
        ],
      ];

      final wideBar = width >= 980;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (wideBar)
            Row(
              children: [
                Expanded(
                  child: _buildSearchField(
                      _itemSearchCtrl, 'Cerca per nome o note…'),
                ),
                for (final w in actionWidgets) ...[
                  const SizedBox(width: 8),
                  w,
                ],
              ],
            )
          else ...[
            _buildSearchField(_itemSearchCtrl, 'Cerca per nome o note…'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: actionWidgets,
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilterChip(
                      label: const Text('Sotto scorta'),
                      selected: _onlyLowStock,
                      onSelected: (v) => setState(() => _onlyLowStock = v),
                    ),
                    FilterChip(
                      label: const Text('Tarature da fare'),
                      selected: _onlyCalDue,
                      onSelected: (v) => setState(() => _onlyCalDue = v),
                    ),
                  ],
                ),
              ),
              if (grouped.isNotEmpty)
                _expandAllButton(
                  allExpanded: allExpanded,
                  disabled: forceExpand,
                  onPressed: () => setState(() {
                    final next = !allExpanded;
                    for (final g in grouped) {
                      _dotExpanded[g.$1] = next;
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: grouped.isEmpty
                ? Center(
                    child: Text(
                      allItems.isEmpty
                          ? 'Nessuna dotazione inserita.'
                          : 'Nessuna dotazione trovata.',
                      style: const TextStyle(color: kTextDim),
                    ),
                  )
                : _categoryAccordionList<LabItem>(
                    groups: grouped,
                    forceExpandAll: forceExpand,
                    isExpanded: isCatExpanded,
                    onToggle: (cat, next) =>
                        setState(() => _dotExpanded[cat] = next),
                    alertFor: _dotAlertFor,
                    minTableWidthFor: (cat) =>
                        cat == LabCategory.strumento ? 740 : 620,
                    headerColumnsFor: (cat) => [
                      Expanded(flex: 5, child: _tableHeaderLabel('Nome')),
                      SizedBox(
                        width: 72,
                        child:
                            _tableHeaderLabel('Unità', align: TextAlign.center),
                      ),
                      SizedBox(
                        width: 92,
                        child: _tableHeaderLabel('Giacenza',
                            align: TextAlign.right),
                      ),
                      SizedBox(
                        width: 92,
                        child: _tableHeaderLabel('Scorta min.',
                            align: TextAlign.right),
                      ),
                      if (cat == LabCategory.strumento)
                        SizedBox(
                          width: 108,
                          child: _tableHeaderLabel('Taratura',
                              align: TextAlign.center),
                        ),
                      SizedBox(
                        width: 112,
                        child: _tableHeaderLabel('Usata in',
                            align: TextAlign.right),
                      ),
                      const SizedBox(width: 42),
                    ],
                    buildRow: (cat, it) {
                      final used = usageCounts[it.id] ?? 0;
                      final usages = usagesByItem[it.id] ?? const [];
                      final expanded =
                          used > 0 && _expandedItemIds.contains(it.id);
                      final tooltipMsg = usages.isEmpty
                          ? '$used ${used == 1 ? 'piano' : 'piani'}'
                          : usages
                              .map((u) =>
                                  'Task ${u.ref.task.programTaskId} · ${u.ref.task.name}')
                              .join('\n');
                      final lowStock = it.isLowStock;
                      final calStatus = cat == LabCategory.strumento
                          ? it.calibrationStatus()
                          : LabCalibrationStatus.none;
                      final calColor = switch (calStatus) {
                        LabCalibrationStatus.expired => kError,
                        LabCalibrationStatus.expiringSoon => kWarning,
                        LabCalibrationStatus.none ||
                        LabCalibrationStatus.ok =>
                          kTextDim,
                      };
                      final calText = it.taratura != null
                          ? fmtLabAggDate(it.taratura!)
                          : '—';
                      final calTooltip = switch (calStatus) {
                        LabCalibrationStatus.expired =>
                          'Taratura scaduta ($calText)',
                        LabCalibrationStatus.expiringSoon =>
                          'Taratura in scadenza ($calText)',
                        LabCalibrationStatus.ok => 'Taratura valida ($calText)',
                        LabCalibrationStatus.none => '',
                      };

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InkWell(
                            onTap: used == 0
                                ? null
                                : () => setState(() {
                                      if (!expanded) {
                                        _expandedItemIds.add(it.id);
                                      } else {
                                        _expandedItemIds.remove(it.id);
                                      }
                                    }),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 5,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _ellipsisTooltipText(
                                          it.nome,
                                          style: const TextStyle(
                                            color: kText,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        if (it.note.isNotEmpty)
                                          _ellipsisTooltipText(
                                            it.note,
                                            style: const TextStyle(
                                              color: kTextDim,
                                              fontSize: 11,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  SizedBox(
                                    width: 72,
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
                                  SizedBox(
                                    width: 92,
                                    child: Text(
                                      fmtLabNum(it.giacenza),
                                      textAlign: TextAlign.right,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: lowStock
                                            ? kWarning
                                            : (it.giacenza > 0
                                                ? kText
                                                : kTextDim),
                                        fontSize: 13,
                                        fontWeight: lowStock
                                            ? FontWeight.w700
                                            : FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 92,
                                    child: Text(
                                      it.scortaMin != null
                                          ? fmtLabNum(it.scortaMin!)
                                          : '—',
                                      textAlign: TextAlign.right,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color:
                                            lowStock ? kWarning : kTextDim,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  if (cat == LabCategory.strumento)
                                    SizedBox(
                                      width: 108,
                                      child: calTooltip.isEmpty
                                          ? const Text(
                                              '—',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: kTextDim,
                                                fontSize: 12,
                                              ),
                                            )
                                          : Tooltip(
                                              message: calTooltip,
                                              child: Text(
                                                calText,
                                                textAlign: TextAlign.center,
                                                overflow:
                                                    TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: calColor,
                                                  fontSize: 12,
                                                  fontWeight: calStatus ==
                                                              LabCalibrationStatus
                                                                  .expired ||
                                                          calStatus ==
                                                              LabCalibrationStatus
                                                                  .expiringSoon
                                                      ? FontWeight.w700
                                                      : FontWeight.normal,
                                                ),
                                              ),
                                            ),
                                    ),
                                  SizedBox(
                                    width: 112,
                                    child: used == 0
                                        ? const Text(
                                            '—',
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                              color: kTextDim,
                                              fontSize: 12,
                                            ),
                                          )
                                        : Tooltip(
                                            message: tooltipMsg,
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.end,
                                              children: [
                                                Text(
                                                  '$used ${used == 1 ? 'piano' : 'piani'}',
                                                  style: const TextStyle(
                                                    color: kPrimary,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                Icon(
                                                  expanded
                                                      ? Icons.expand_less
                                                      : Icons.expand_more,
                                                  size: 17,
                                                  color: kTextDim,
                                                ),
                                              ],
                                            ),
                                          ),
                                  ),
                                  SizedBox(
                                    width: 42,
                                    child: IconButton(
                                      tooltip: 'Storico movimenti',
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 32,
                                        minHeight: 32,
                                      ),
                                      icon: const Icon(
                                        Icons.history,
                                        size: 18,
                                        color: kTextDim,
                                      ),
                                      onPressed: () =>
                                          showLabItemHistoryDialog(
                                        context,
                                        item: it,
                                        labService: _lab,
                                        resolveUserName: _resolveUserName,
                                        resolveCourseTitle: _resolveCourseTitle,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (expanded)
                            Container(
                              color: kSurface,
                              padding:
                                  const EdgeInsets.fromLTRB(24, 8, 14, 10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (usages.isEmpty)
                                    Text(
                                      'Usata in $used ${used == 1 ? 'piano' : 'piani'}.',
                                      style: const TextStyle(
                                          color: kTextDim, fontSize: 12),
                                    )
                                  else
                                    for (final u in usages)
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 4),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: _ellipsisTooltipText(
                                                'Task ${u.ref.task.programTaskId} · ${u.ref.task.name}',
                                                style: const TextStyle(
                                                  color: kText,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Text(
                                              'M${u.ref.module.displayCode} · ${u.ref.submodule.code}'
                                              '${_canEdit && u.plan.bozza ? ' · Bozza' : ''}',
                                              style: const TextStyle(
                                                color: kTextDim,
                                                fontSize: 12,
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
      );
    }

    // Modalità modifica (solo TM)
    final visibleDrafts = [
      for (final d in _itemDrafts)
        if ((_itemCatFilter == null || d.categoria == _itemCatFilter) &&
            (!_onlyLowStock ||
                (() {
                  final g = parseLabDecimal(d.giacenzaCtrl.text) ?? 0;
                  final s = d.scortaCtrl.text.trim().isEmpty
                      ? null
                      : parseLabDecimal(d.scortaCtrl.text);
                  return s != null && g < s;
                })()) &&
            (!_onlyCalDue ||
                (d.categoria == LabCategory.strumento &&
                    LabItem(
                      id: d.keyId,
                      nome: '',
                      categoria: LabCategory.strumento,
                      taratura: d.taratura,
                    ).calibrationDue())) &&
            (q.isEmpty ||
                d.isNew ||
                _isRowChanged(d) ||
                d.nomeCtrl.text.toLowerCase().contains(q) ||
                (d.original?.note.toLowerCase().contains(q) ?? false)))
          d,
    ];
    final groupedEdit = _groupByCategory(visibleDrafts, (d) => d.categoria);
    final forceExpandEdit = q.isNotEmpty ||
        _onlyLowStock ||
        _onlyCalDue ||
        _itemCatFilter != null;

    bool isEditCatExpanded(LabCategory cat, List<_ItemEditRow> rows) =>
        _dotExpanded[cat] ?? _dotDraftAlertFor(cat, rows) != null;

    final allEditExpanded = groupedEdit.isNotEmpty &&
        groupedEdit
            .every((g) => forceExpandEdit || isEditCatExpanded(g.$1, g.$2));

    final visibleEditOrder = [
      for (final (cat, list) in groupedEdit)
        if (forceExpandEdit || isEditCatExpanded(cat, list)) ...list,
    ];

    final changeCount = _editChangeCount();
    final hasErrors = _hasEditValidationErrors();
    final wideCols = width >= 1120;
    final catW = wideCols ? 185.0 : 150.0;
    final unitW = wideCols ? 74.0 : 64.0;
    final giacW = wideCols ? 94.0 : 82.0;
    final scortaW = wideCols ? 94.0 : 82.0;
    final tarW = wideCols ? 148.0 : 134.0;
    final usedW = wideCols ? 88.0 : 74.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child:
                  _buildSearchField(_itemSearchCtrl, 'Cerca per nome o note…'),
            ),
            const SizedBox(width: 8),
            _categoryFilterButton(),
            const SizedBox(width: 8),
            PopupMenuButton<LabCategory>(
              tooltip: 'Aggiungi voce in cima al gruppo',
              enabled: !_savingItems,
              onSelected: _addNewItemRow,
              itemBuilder: (_) => [
                for (final c in LabCategory.values)
                  PopupMenuItem(
                    value: c,
                    child: Text(c.groupLabel),
                  ),
              ],
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: kCard,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kPrimary),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add, size: 17, color: kPrimary),
                    SizedBox(width: 6),
                    Text(
                      'Aggiungi voce',
                      style: TextStyle(
                        color: kPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(width: 4),
                    Icon(Icons.arrow_drop_down, size: 18, color: kPrimary),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: _flatCard(
            fillColor: kSurface,
            borderColor:
                changeCount > 0 ? kWarning.withValues(alpha: 0.6) : kBorder,
          ),
          child: Row(
            children: [
              Text(
                '$changeCount ${changeCount == 1 ? 'modifica' : 'modifiche'}',
                style: TextStyle(
                  color: changeCount > 0 ? kWarning : kTextDim,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (hasErrors) ...[
                const SizedBox(width: 12),
                const Flexible(
                  child: Text(
                    'Correggi gli errori evidenziati prima di salvare',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: kError, fontSize: 12),
                  ),
                ),
              ],
              const Spacer(),
              if (groupedEdit.isNotEmpty) ...[
                _expandAllButton(
                  allExpanded: allEditExpanded,
                  disabled: forceExpandEdit,
                  onPressed: () => setState(() {
                    final next = !allEditExpanded;
                    for (final g in groupedEdit) {
                      _dotExpanded[g.$1] = next;
                    }
                  }),
                ),
                const SizedBox(width: 6),
              ],
              TextButton(
                onPressed: _savingItems ? null : _requestCancelItemEditMode,
                child: const Text('Annulla'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: (_savingItems || hasErrors || changeCount == 0)
                    ? null
                    : _saveItemEdits,
                icon: _savingItems
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.save_outlined, size: 17),
                label: Text(_savingItems ? 'Salvataggio…' : 'Salva'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: groupedEdit.isEmpty
              ? Center(
                  child: Text(
                    _itemDrafts.isEmpty
                        ? 'Nessuna dotazione inserita. Usa "Aggiungi voce" per iniziare.'
                        : 'Nessuna dotazione trovata.',
                    style: const TextStyle(color: kTextDim),
                  ),
                )
              : _categoryAccordionList<_ItemEditRow>(
                  groups: groupedEdit,
                  forceExpandAll: forceExpandEdit,
                  isExpanded: isEditCatExpanded,
                  onToggle: (cat, next) =>
                      setState(() => _dotExpanded[cat] = next),
                  alertFor: _dotDraftAlertFor,
                  minTableWidthFor: (cat) =>
                      cat == LabCategory.strumento ? 960 : 810,
                  headerColumnsFor: (cat) => [
                    Expanded(flex: 4, child: _tableHeaderLabel('Nome')),
                    const SizedBox(width: 8),
                    SizedBox(
                        width: catW, child: _tableHeaderLabel('Categoria')),
                    const SizedBox(width: 8),
                    SizedBox(width: unitW, child: _tableHeaderLabel('Unità')),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: giacW,
                      child:
                          _tableHeaderLabel('Giacenza', align: TextAlign.right),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: scortaW,
                      child: _tableHeaderLabel('Scorta min.',
                          align: TextAlign.right),
                    ),
                    if (cat == LabCategory.strumento) ...[
                      const SizedBox(width: 8),
                      SizedBox(
                        width: tarW,
                        child: _tableHeaderLabel('Taratura'),
                      ),
                    ],
                    const SizedBox(width: 8),
                    SizedBox(
                      width: usedW,
                      child:
                          _tableHeaderLabel('Usata in', align: TextAlign.right),
                    ),
                    const SizedBox(width: 40),
                  ],
                  buildRow: (cat, r) {
                    final used = r.isNew ? 0 : (usageCounts[r.keyId] ?? 0);
                    final usages = r.isNew
                        ? const <({LabTaskRef ref, LabPlan plan})>[]
                        : (usagesByItem[r.keyId] ?? const []);
                    final nomeErr = _nomeError(r);
                    final unitaErr = _unitaError(r);
                    final giacErr = _giacError(r);
                    final scortaErr = _scortaError(r);
                    final tooltipMsg = usages.isEmpty
                        ? '$used ${used == 1 ? 'piano' : 'piani'}'
                        : usages
                            .map((u) =>
                                'Task ${u.ref.task.programTaskId} · ${u.ref.task.name}')
                            .join('\n');
                    final tarChanged = _isTaraturaChanged(r);
                    return KeyedSubtree(
                      key: ValueKey(r.keyId),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 4,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  TextField(
                                    controller: r.nomeCtrl,
                                    focusNode: r.nomeFocus,
                                    enabled: !_savingItems,
                                    onChanged: (_) => setState(() {}),
                                    style: const TextStyle(
                                        color: kText, fontSize: 13),
                                    decoration: _editCellDecoration(
                                      hint: 'Nome…',
                                      changed: _isNomeChanged(r),
                                      error: nomeErr,
                                    ),
                                  ),
                                  if (nomeErr != null)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                          top: 3, left: 2),
                                      child: Text(
                                        nomeErr,
                                        style: const TextStyle(
                                            color: kError, fontSize: 11),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: catW,
                              child: DropdownButtonFormField<LabCategory>(
                                key:
                                    ValueKey('${r.keyId}-${r.categoria.value}'),
                                initialValue: r.categoria,
                                isExpanded: true,
                                dropdownColor: kSurface,
                                style:
                                    const TextStyle(color: kText, fontSize: 12),
                                decoration: _editCellDecoration(
                                  hint: '',
                                  changed: _isCatChanged(r),
                                  error: null,
                                ),
                                items: [
                                  for (final c in LabCategory.values)
                                    DropdownMenuItem(
                                      value: c,
                                      child: Text(
                                        c.groupLabel,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: _savingItems
                                    ? null
                                    : (v) {
                                        if (v != null) {
                                          setState(() {
                                            r.categoria = v;
                                            _dotExpanded[v] = true;
                                          });
                                        }
                                      },
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: unitW,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  TextField(
                                    controller: r.unitaCtrl,
                                    enabled: !_savingItems,
                                    onChanged: (_) => setState(() {}),
                                    style: const TextStyle(
                                        color: kText, fontSize: 13),
                                    decoration: _editCellDecoration(
                                      hint: 'pz',
                                      changed: _isUnitaChanged(r),
                                      error: unitaErr,
                                    ),
                                  ),
                                  if (unitaErr != null)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                          top: 3, left: 2),
                                      child: Text(
                                        unitaErr,
                                        style: const TextStyle(
                                            color: kError, fontSize: 11),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: giacW,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  TextField(
                                    controller: r.giacenzaCtrl,
                                    focusNode: r.giacenzaFocus,
                                    enabled: !_savingItems,
                                    textAlign: TextAlign.right,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(
                                          RegExp(r'[0-9.,]')),
                                    ],
                                    textInputAction: TextInputAction.done,
                                    onEditingComplete: () {},
                                    onSubmitted: (_) => _focusNextGiacenza(
                                        r, visibleEditOrder),
                                    onChanged: (_) => setState(() {}),
                                    style: const TextStyle(
                                        color: kText, fontSize: 13),
                                    decoration: _editCellDecoration(
                                      hint: '0',
                                      changed: _isGiacChanged(r),
                                      error: giacErr,
                                    ),
                                  ),
                                  if (giacErr != null)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                          top: 3, right: 2),
                                      child: Text(
                                        giacErr,
                                        style: const TextStyle(
                                            color: kError, fontSize: 11),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: scortaW,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  TextField(
                                    controller: r.scortaCtrl,
                                    enabled: !_savingItems,
                                    textAlign: TextAlign.right,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(
                                          RegExp(r'[0-9.,]')),
                                    ],
                                    onChanged: (_) => setState(() {}),
                                    style: const TextStyle(
                                        color: kText, fontSize: 13),
                                    decoration: _editCellDecoration(
                                      hint: '—',
                                      changed: _isScortaChanged(r),
                                      error: scortaErr,
                                    ),
                                  ),
                                  if (scortaErr != null)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                          top: 3, right: 2),
                                      child: Text(
                                        scortaErr,
                                        style: const TextStyle(
                                            color: kError, fontSize: 11),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (cat == LabCategory.strumento) ...[
                              const SizedBox(width: 8),
                              SizedBox(
                                width: tarW,
                                height: 36,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: _savingItems
                                      ? null
                                      : () async {
                                          final init =
                                              DateTime.tryParse(r.taratura ?? '') ??
                                                  DateTime.now();
                                          final picked = await showDatePicker(
                                            context: context,
                                            initialDate: init,
                                            firstDate: DateTime(2000),
                                            lastDate: DateTime(2100),
                                          );
                                          if (picked != null && mounted) {
                                            setState(() => r.taratura =
                                                fmtLabIsoDate(picked));
                                          }
                                        },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF183148),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color:
                                            tarChanged ? kWarning : kBorder,
                                        width: tarChanged ? 1.4 : 1.0,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.calendar_today_outlined,
                                          size: 14,
                                          color: kTextDim,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            r.taratura != null
                                                ? fmtLabAggDate(r.taratura!)
                                                : '—',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: r.taratura != null
                                                  ? kText
                                                  : kTextDim,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                        if (r.taratura != null)
                                          InkWell(
                                            onTap: _savingItems
                                                ? null
                                                : () => setState(
                                                    () => r.taratura = null),
                                            child: const Padding(
                                              padding: EdgeInsets.all(2),
                                              child: Icon(
                                                Icons.close,
                                                size: 14,
                                                color: kTextDim,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(width: 8),
                            SizedBox(
                              width: usedW,
                              height: 36,
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: used == 0
                                    ? const Text(
                                        '—',
                                        style: TextStyle(
                                          color: kTextDim,
                                          fontSize: 12,
                                        ),
                                      )
                                    : Tooltip(
                                        message: tooltipMsg,
                                        child: Text(
                                          '$used ${used == 1 ? 'piano' : 'piani'}',
                                          style: const TextStyle(
                                            color: kPrimary,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                              ),
                            ),
                            SizedBox(
                              width: 40,
                              height: 36,
                              child: Tooltip(
                                message: used > 0
                                    ? 'Non eliminabile: usata in $used ${used == 1 ? 'piano' : 'piani'}'
                                    : 'Elimina voce',
                                child: IconButton(
                                  padding: EdgeInsets.zero,
                                  onPressed: (used > 0 || _savingItems)
                                      ? null
                                      : () => _deleteEditRow(r),
                                  icon: Icon(
                                    Icons.delete_outline,
                                    size: 18,
                                    color: used > 0
                                        ? kTextDim.withValues(alpha: 0.35)
                                        : kError,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // SCHEDA 3: FABBISOGNO CORSO
  // ═══════════════════════════════════════════════════════════════════════════

  List<Course> _openCourses() {
    if (widget.courses != null) return widget.courses!;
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

  CourseTypeInfo? _effectiveCourseTypeFor(Course course) {
    if (widget.courseTypes == null) {
      return _ref.getEffectiveCourseType(
        course.courseTypeId,
        course.extensionTypeId,
        course.mamlCombinationId,
      );
    }
    final base = widget.courseTypes!
        .where((c) => c.id == course.courseTypeId)
        .firstOrNull;
    if (base == null) return null;
    if (course.extensionTypeId == null) return base;
    final ext = widget.courseTypes!
        .where((c) => c.id == course.extensionTypeId)
        .firstOrNull;
    if (ext == null) return base;
    return CourseTypeInfo(
      id: '${base.id}+${ext.id}',
      code: base.code,
      name: base.name,
      category: base.category,
      maxAttendees: base.maxAttendees,
      schedule: base.schedule,
      modules: [...base.modules, ...ext.modules],
      vfiCombinations: base.vfiCombinations,
    );
  }

  Widget _summaryToken(String label, String value, {Color? valueColor}) =>
      Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label ',
              style: const TextStyle(color: kTextDim, fontSize: 13),
            ),
            TextSpan(
              text: value,
              style: TextStyle(
                color: valueColor ?? kText,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );

  Future<void> _openArrivalsDialog(LabCourseNeed need) async {
    final catalogMissing = [
      for (final r in need.missingItems)
        if (!r.missingFromCatalog) r,
    ];
    if (catalogMissing.isEmpty) {
      showAppInfo(
        'Nessuna voce da approvvigionare: le giacenze coprono tutto il fabbisogno.',
      );
      return;
    }
    final created = await showLabArrivalsDialog(
      context,
      need: need,
      labService: _lab,
      by: widget.tm?.id ?? '',
    );
    if (created == null || created.isEmpty || !mounted) return;
    setState(() {});
    showAppInfo(
      'Registrati ${created.length} ${created.length == 1 ? 'carico' : 'carichi'} in magazzino',
    );
  }

  Future<void> _openCourseConsumablesUnload(
    LabCourseNeed need,
    String? lastUnloadDate,
  ) async {
    final consumables = [
      for (final r in need.items)
        if (r.item.categoria.isConsumable &&
            !r.missingFromCatalog &&
            r.fabbisogno > 0)
          r,
    ];
    if (consumables.isEmpty) {
      showAppInfo('Nessun consumabile previsto nei piani di questo corso.');
      return;
    }
    if (lastUnloadDate != null) {
      final confirmAgain = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: kCard,
          title: const Text(
            'Consumi già scaricati',
            style: TextStyle(color: kText),
          ),
          content: Text(
            'I consumabili di questo corso risultano già scaricati il ${fmtLabAggDate(lastUnloadDate)}. '
            'Vuoi procedere comunque con un nuovo scarico?',
            style: const TextStyle(color: kTextDim, fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: kWarning),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Continua'),
            ),
          ],
        ),
      );
      if (confirmAgain != true || !mounted) return;
    }

    final created = await showLabCourseConsumablesDialog(
      context,
      need: need,
      labService: _lab,
      by: widget.tm?.id ?? '',
    );
    if (created == null || created.isEmpty || !mounted) return;
    setState(() {});
    showAppInfo(
      'Scaricati ${created.length} ${created.length == 1 ? 'consumabile' : 'consumabili'} per il corso',
    );
  }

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
    final need = LabService.computeCourseNeed(
      course: course,
      courseType: _effectiveCourseTypeFor(course),
      items: _lab.getItems(),
      piani: _lab.getPiani(),
      includeDrafts: _canEdit,
    );
    final q = _needSearchCtrl.text.trim().toLowerCase();
    final rows = [
      for (final r in need.items)
        if ((!_onlyMissing || r.isMissing) &&
            (q.isEmpty ||
                r.item.nome.toLowerCase().contains(q) ||
                r.item.note.toLowerCase().contains(q)))
          r,
    ];
    final grouped = _groupByCategory(rows, (r) => r.item.categoria);
    final forceExpand = q.isNotEmpty || _onlyMissing;
    final courseExpandedMap = _needExpandedByCourse.putIfAbsent(
      course.id,
      () => {},
    );

    ({String label, Color color})? needAlertFor(
      LabCategory _,
      List<LabItemNeed> catItems,
    ) {
      final missingCount = catItems.where((i) => i.isMissing).length;
      if (missingCount == 0) return null;
      return (label: '$missingCount da approvvigionare', color: kError);
    }

    bool isNeedCatExpanded(LabCategory cat, List<LabItemNeed> catItems) =>
        courseExpandedMap[cat] ?? catItems.any((i) => i.isMissing);

    final allExpanded = grouped.isNotEmpty &&
        grouped.every((g) => forceExpand || isNeedCatExpanded(g.$1, g.$2));

    final stationsDetail = need.minStations != need.maxStations
        ? '${need.typicalStations} (${need.minStations}–${need.maxStations})'
        : '${need.typicalStations} (${need.typicalPerPostazione}/post.)';

    final lastUnloadDate =
        _canEdit ? _lab.lastCourseConsumablesUnloadDate(course.id) : null;

    final courseDropdown = Column(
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
    );

    final printMenu = PopupMenuButton<String>(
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
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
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
    );

    final tmActions = <Widget>[
      if (_canEdit) ...[
        OutlinedButton.icon(
          onPressed: () => _openArrivalsDialog(need),
          icon: const Icon(Icons.local_shipping_outlined, size: 17),
          label: const Text('Registra arrivi'),
        ),
        OutlinedButton.icon(
          onPressed: () => _openCourseConsumablesUnload(need, lastUnloadDate),
          icon: Icon(
            lastUnloadDate != null
                ? Icons.check_circle_outline
                : Icons.outbox_outlined,
            size: 17,
            color: lastUnloadDate != null ? kAccent : null,
          ),
          label: Text(
            lastUnloadDate != null
                ? 'Consumi scaricati il ${fmtLabAggDate(lastUnloadDate)}'
                : 'Scarica consumi del corso',
          ),
        ),
      ],
      printMenu,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (width >= 1120 || (!_canEdit && width >= 760))
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: courseDropdown),
              for (final w in tmActions) ...[
                const SizedBox(width: 10),
                w,
              ],
            ],
          )
        else ...[
          courseDropdown,
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: tmActions,
          ),
        ],
        const SizedBox(height: 10),
        Container(
          decoration: _flatCard(fillColor: kSurface),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _summaryToken('Frequentatori:', '${need.attendeeCount}'),
                    _summaryToken('Postazioni:', stationsDetail),
                    _summaryToken(
                      'Task con piano:',
                      '${need.plannedTasksCount}/${need.totalTasksCount}'
                      '${_canEdit && need.draftPlansCount > 0 ? ' (${need.draftPlansCount} bozze)' : ''}',
                    ),
                    if (need.missingPlanTasks.isNotEmpty)
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => setState(
                            () => _showMissingPlanTasks = !_showMissingPlanTasks),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${need.missingPlanTasks.length} senza piano',
                              style: const TextStyle(
                                color: kWarning,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              _showMissingPlanTasks
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              color: kWarning,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    _summaryToken(
                      'Da approvvigionare:',
                      '${need.missingItemsCount}',
                      valueColor:
                          need.missingItemsCount > 0 ? kError : kTextDim,
                    ),
                  ],
                ),
              ),
              if (_showMissingPlanTasks &&
                  need.missingPlanTasks.isNotEmpty) ...[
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
                            horizontal: 14, vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: _ellipsisTooltipText(
                                'M${r.module.displayCode} · ${r.submodule.code} · Task ${r.task.programTaskId}: ${r.task.name}',
                                style: const TextStyle(
                                    color: kText, fontSize: 12),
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
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _buildSearchField(
                  _needSearchCtrl, 'Cerca articolo nel fabbisogno…'),
            ),
            const SizedBox(width: 10),
            FilterChip(
              label: const Text('Solo da approvvigionare'),
              selected: _onlyMissing,
              onSelected: (v) => setState(() => _onlyMissing = v),
            ),
            if (grouped.isNotEmpty) ...[
              const SizedBox(width: 8),
              _expandAllButton(
                allExpanded: allExpanded,
                disabled: forceExpand,
                onPressed: () => setState(() {
                  final next = !allExpanded;
                  for (final g in grouped) {
                    courseExpandedMap[g.$1] = next;
                  }
                }),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: grouped.isEmpty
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
              : _categoryAccordionList<LabItemNeed>(
                  groups: grouped,
                  forceExpandAll: forceExpand,
                  isExpanded: isNeedCatExpanded,
                  onToggle: (cat, next) =>
                      setState(() => courseExpandedMap[cat] = next),
                  alertFor: needAlertFor,
                  minTableWidthFor: (_) => 640,
                  headerColumnsFor: (_) => [
                    Expanded(flex: 5, child: _tableHeaderLabel('Articolo')),
                    SizedBox(
                      width: 76,
                      child:
                          _tableHeaderLabel('Unità', align: TextAlign.center),
                    ),
                    SizedBox(
                      width: 96,
                      child: _tableHeaderLabel('Fabbisogno',
                          align: TextAlign.right),
                    ),
                    SizedBox(
                      width: 96,
                      child:
                          _tableHeaderLabel('Giacenza', align: TextAlign.right),
                    ),
                    SizedBox(
                      width: 96,
                      child:
                          _tableHeaderLabel('Mancanza', align: TextAlign.right),
                    ),
                    SizedBox(
                      width: 84,
                      child: _tableHeaderLabel('Task', align: TextAlign.right),
                    ),
                  ],
                  buildRow: (_, r) {
                    final expanded = _expandedNeedItems.contains(r.item.id);
                    final missing = r.isMissing;
                    final u = r.item.unita;
                    final taskTooltip = r.usages
                        .map((us) =>
                            'Task ${us.taskRef.task.programTaskId} · ${us.taskRef.task.name}')
                        .join('\n');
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
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            child: Row(
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: _ellipsisTooltipText(
                                    r.item.nome,
                                    style: const TextStyle(
                                      color: kText,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 76,
                                  child: Text(
                                    u,
                                    textAlign: TextAlign.center,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: kTextDim,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 96,
                                  child: Text(
                                    fmtLabNum(r.fabbisogno),
                                    textAlign: TextAlign.right,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: kText,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 96,
                                  child: Text(
                                    fmtLabNum(r.giacenza),
                                    textAlign: TextAlign.right,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: kTextDim,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 96,
                                  child: Text(
                                    missing ? fmtLabNum(r.mancanza) : '—',
                                    textAlign: TextAlign.right,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: missing ? kError : kTextDim,
                                      fontSize: 13,
                                      fontWeight: missing
                                          ? FontWeight.w700
                                          : FontWeight.normal,
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 84,
                                  child: Tooltip(
                                    message: taskTooltip,
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        Text(
                                          '${r.usages.length}',
                                          style: const TextStyle(
                                            color: kPrimary,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Icon(
                                          expanded
                                              ? Icons.expand_less
                                              : Icons.expand_more,
                                          color: kTextDim,
                                          size: 17,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (expanded)
                          Container(
                            color: kSurface,
                            padding: const EdgeInsets.fromLTRB(24, 8, 16, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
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
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: _ellipsisTooltipText(
                                            'Task ${us.taskRef.task.programTaskId} · ${us.taskRef.task.name}',
                                            style: const TextStyle(
                                              color: kText,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Text(
                                          'M${us.taskRef.module.displayCode} · ${fmtLabNum(us.qtyForTask)} $u '
                                          '(${us.per == LabMaterial.perFrequentatore ? '${need.attendeeCount} freq.' : '${us.stations} post.'})',
                                          style: const TextStyle(
                                            color: kTextDim,
                                            fontSize: 12,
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
    );
  }
}
