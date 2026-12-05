import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../models/lab_models.dart';
import '../../models/reference_models.dart';
import '../../services/gh_db_service.dart';
import '../../services/lab_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/reference_service.dart';
import '../../services/schedule_service.dart';
import '../../theme.dart';
import '../../utils/snackbar.dart';
import '../../widgets/status_card.dart';
import '../shared/lab_widgets.dart';

/// Elenco dei task pratici e piani di laboratorio per l'istruttore (mobile, 360 px).
class InstructorLabScreen extends StatefulWidget {
  const InstructorLabScreen({
    super.key,
    required this.instructorId,
    this.onReload,
  });

  final String instructorId;
  final Future<void> Function()? onReload;

  @override
  State<InstructorLabScreen> createState() => _InstructorLabScreenState();
}

class _InstructorLabScreenState extends State<InstructorLabScreen> {
  final _lab = LabService();
  final _ref = ReferenceService();
  final _schedule = ScheduleService();

  final _searchCtrl = TextEditingController();
  // Come «Le mie» del Materiale: di default solo i task che l'istruttore è
  // abilitato AMC a insegnare in pratica.
  late bool _onlyMine = _hasMine();
  String? _selectedTypeId;
  bool _onlyWithPlan = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _mine(String code) => _schedule
      .qualifiedInstructorIds(code, 'pratica')
      .contains(widget.instructorId);

  bool _typeHasTasks(CourseTypeInfo t) => t.modules.any((m) => m.submodules
      .any((s) => s.practicalTasks.isNotEmpty && (!_onlyMine || _mine(s.code))));

  bool _hasMine() => _ref.getCourseTypes().any((t) => t.modules.any(
      (m) => m.submodules.any((s) => s.practicalTasks.isNotEmpty && _mine(s.code))));

  Future<void> _reload() async {
    if (widget.onReload != null) {
      await widget.onReload!();
    } else {
      await GhDbService().refresh();
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final types = _ref.getCourseTypes().where(_typeHasTasks).toList();
    final piani = _lab.getPiani();
    final selType = types.where((t) => t.id == _selectedTypeId).firstOrNull;
    final activeTypes = selType != null ? [selType] : types;

    final q = _searchCtrl.text.trim().toLowerCase();
    final seenTaskIds = <int>{};
    final entries = <({LabTaskRef ref, LabPlan? plan})>[];

    for (final ct in activeTypes) {
      for (final m in ct.modules) {
        for (final s in m.submodules) {
          for (final t in s.practicalTasks) {
            if (_onlyMine && !_mine(s.code)) continue;
            if (!seenTaskIds.add(t.id)) continue;
            final plan = piani['${t.id}'];
            if (_onlyWithPlan && plan == null) continue;
            if (q.isNotEmpty) {
              final hay = [
                '${t.programTaskId}',
                t.name,
                s.code,
                s.name,
                'M${m.displayCode}',
                m.name,
                ct.code,
              ].join(' ').toLowerCase();
              if (!hay.contains(q)) continue;
            }
            entries.add((
              ref: LabTaskRef(
                courseType: ct,
                module: m,
                submodule: s,
                task: t,
              ),
              plan: plan,
            ));
          }
        }
      }
    }

    return RefreshIndicator(
      onRefresh: _reload,
      color: kPrimary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(14),
        children: [
          labFieldLabel('Cerca task o modulo'),
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(color: kText, fontSize: 14),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Numero task, nome, modulo…',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _searchCtrl.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Cancella',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(_searchCtrl.clear),
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              FilterChip(
                  label: const Text('Le mie'),
                  selected: _onlyMine,
                  onSelected: (v) => setState(() {
                    _onlyMine = v;
                    _selectedTypeId = null;
                  }),
                ),
              FilterChip(
                label: const Text('Solo con piano'),
                selected: _onlyWithPlan,
                onSelected: (v) => setState(() => _onlyWithPlan = v),
              ),
            ],
          ),
          if (types.length > 1) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: const Text('Tutti i corsi'),
                      selected: selType == null,
                      onSelected: (_) => setState(() => _selectedTypeId = null),
                    ),
                  ),
                  for (final ct in types)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(ct.code),
                        selected: selType?.id == ct.id,
                        onSelected: (_) =>
                            setState(() => _selectedTypeId = ct.id),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (entries.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Text(
                'Nessun task trovato.',
                textAlign: TextAlign.center,
                style: TextStyle(color: kTextDim),
              ),
            )
          else
            for (final e in entries) ...[
              _taskCard(e.ref, e.plan, showCourseType: activeTypes.length > 1),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }

  Widget _taskCard(
    LabTaskRef taskRef,
    LabPlan? plan, {
    required bool showCourseType,
  }) {
    final t = taskRef.task;
    final m = taskRef.module;
    final s = taskRef.submodule;
    final hasWarning = plan != null && plan.sicurezza.trim().isNotEmpty;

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
        onTap: () => context.go('/instructor/laboratorio/task/${t.id}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        moduleDot(m.number),
                        Text(
                          'M${m.displayCode} · ${s.code}',
                          style: TextStyle(
                            color: moduleColor(m.number),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (showCourseType && taskRef.courseType != null)
                          Text(
                            '· ${taskRef.courseType!.code}',
                            style: const TextStyle(
                              color: kTextDim,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  labStatusBadge(plan),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Task ${t.programTaskId}: ${t.name.isNotEmpty ? t.name : 'Attività pratica'}',
                style: const TextStyle(
                  color: kText,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${fmtLabNum(t.plannedHours)} h',
                    style: const TextStyle(color: kTextDim, fontSize: 12),
                  ),
                  if (plan != null) ...[
                    Text(
                      '${plan.passi.length} passi',
                      style: const TextStyle(color: kTextDim, fontSize: 12),
                    ),
                    Text(
                      '${plan.materiali.length} materiali',
                      style: const TextStyle(color: kTextDim, fontSize: 12),
                    ),
                  ],
                  if (hasWarning)
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.warning_amber_rounded,
                            color: kWarning, size: 14),
                        SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            'Sicurezza',
                            style: TextStyle(
                              color: kWarning,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Scheda a schermo intero di un task pratico con sicurezza in alto, checklist
/// materiali e passi grandi spuntabili in locale (non salvati).
class InstructorLabTaskScreen extends StatefulWidget {
  const InstructorLabTaskScreen({super.key, required this.taskId});

  final int taskId;

  @override
  State<InstructorLabTaskScreen> createState() =>
      _InstructorLabTaskScreenState();
}

class _InstructorLabTaskScreenState extends State<InstructorLabTaskScreen> {
  final _lab = LabService();
  final Set<int> _checkedMaterials = {};
  final Set<int> _checkedSteps = {};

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

  @override
  Widget build(BuildContext context) {
    final taskRef = _lab.findTaskById(widget.taskId);
    if (taskRef == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Task pratico non trovato.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kTextDim),
          ),
        ),
      );
    }

    final plan = _lab.getPlan(widget.taskId);
    final itemsMap = _lab.getItemsMap();
    final t = taskRef.task;
    final m = taskRef.module;
    final s = taskRef.submodule;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        // Testata task
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: kCard,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: kBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        moduleDot(m.number),
                        Text(
                          'M${m.displayCode} · ${s.code} ${s.name}',
                          style: TextStyle(
                            color: moduleColor(m.number),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  labStatusBadge(plan),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Task ${t.programTaskId}: ${t.name.isNotEmpty ? t.name : 'Attività pratica'}',
                style: const TextStyle(
                  color: kText,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  if (taskRef.courseType != null)
                    Text(
                      taskRef.courseType!.code,
                      style: const TextStyle(color: kTextDim, fontSize: 12),
                    ),
                  Text(
                    'Durata: ${fmtLabNum(t.plannedHours)} h',
                    style: const TextStyle(color: kTextDim, fontSize: 12),
                  ),
                  if (plan != null) ...[
                    Text(
                      '${plan.perPostazione} freq./postazione',
                      style: const TextStyle(color: kTextDim, fontSize: 12),
                    ),
                    if (plan.agg.isNotEmpty)
                      Text(
                        'Rev. ${plan.rev} · ${fmtLabAggDate(plan.agg)}',
                        style: const TextStyle(color: kTextDim, fontSize: 12),
                      ),
                  ],
                ],
              ),
              if (plan != null) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () =>
                        _printDataModule(taskRef, plan, itemsMap),
                    icon: const Icon(Icons.print_outlined, size: 17),
                    label: const Text('Stampa data module'),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (plan == null)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: kCard,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: kBorder),
            ),
            child: const Text(
              'Nessun piano di laboratorio ancora inserito per questo task.',
              style: TextStyle(color: kTextDim, fontSize: 14),
            ),
          )
        else ...[
          // Sicurezza in alto
          if (plan.sicurezza.trim().isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: kWarning.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kWarning, width: 1.4),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.warning_amber_rounded,
                          color: kWarning, size: 20),
                      SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'SICUREZZA',
                          style: TextStyle(
                            color: kWarning,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    plan.sicurezza,
                    style: const TextStyle(
                      color: kText,
                      fontSize: 15,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Obiettivo
          if (plan.obiettivo.trim().isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: kCard,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Obiettivo',
                    style: TextStyle(
                      color: kTextDim,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    plan.obiettivo,
                    style: const TextStyle(
                      color: kText,
                      fontSize: 15,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Materiali come checklist
          Row(
            children: [
              Expanded(
                child: Text(
                  'Materiali (${_checkedMaterials.length}/${plan.materiali.length})',
                  style: sectionTitleStyle.copyWith(fontSize: 17),
                ),
              ),
              if (_checkedMaterials.isNotEmpty)
                TextButton(
                  onPressed: () => setState(_checkedMaterials.clear),
                  child: const Text('Azzera'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (plan.materiali.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: kCard,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kBorder),
              ),
              child: const Text(
                'Nessun materiale previsto.',
                style: TextStyle(color: kTextDim, fontSize: 13),
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: kCard,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kBorder),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < plan.materiali.length; i++) ...[
                    if (i > 0) rowDivider,
                    () {
                      final mat = plan.materiali[i];
                      final item = itemsMap[mat.item];
                      final done = _checkedMaterials.contains(i);
                      return InkWell(
                        onTap: () => setState(() {
                          if (!done) {
                            _checkedMaterials.add(i);
                          } else {
                            _checkedMaterials.remove(i);
                          }
                        }),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Checkbox(
                                value: done,
                                activeColor: kAccent,
                                onChanged: (_) => setState(() {
                                  if (!done) {
                                    _checkedMaterials.add(i);
                                  } else {
                                    _checkedMaterials.remove(i);
                                  }
                                }),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item?.nome ??
                                          'Articolo non trovato (${mat.item})',
                                      style: TextStyle(
                                        color: done ? kTextDim : kText,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        decoration: done
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 3,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          '${fmtLabNum(mat.qta)} ${item?.unita ?? 'pz'} / '
                                          '${mat.isPerFrequentatore ? 'frequentatore' : 'postazione'}',
                                          style: const TextStyle(
                                            color: kPrimary,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        if (item != null)
                                          Text(
                                            item.categoria.label,
                                            style: const TextStyle(
                                              color: kTextDim,
                                              fontSize: 12,
                                            ),
                                          ),
                                        if (item != null &&
                                            item.ubicazione.isNotEmpty)
                                          Text(
                                            item.ubicazione,
                                            style: const TextStyle(
                                              color: kTextDim,
                                              fontSize: 12,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }(),
                  ],
                ],
              ),
            ),

          const SizedBox(height: 18),

          // Passi grandi spuntabili (spunte locali, non salvate)
          Row(
            children: [
              Expanded(
                child: Text(
                  'Procedura (${_checkedSteps.length}/${plan.passi.length})',
                  style: sectionTitleStyle.copyWith(fontSize: 17),
                ),
              ),
              if (_checkedSteps.isNotEmpty)
                TextButton(
                  onPressed: () => setState(_checkedSteps.clear),
                  child: const Text('Azzera'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (plan.passi.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: kCard,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kBorder),
              ),
              child: const Text(
                'Nessun passo definito.',
                style: TextStyle(color: kTextDim, fontSize: 13),
              ),
            )
          else
            for (var i = 0; i < plan.passi.length; i++) ...[
              () {
                final done = _checkedSteps.contains(i);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: done
                        ? Color.lerp(kCard, kAccent, 0.08)
                        : kCard,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: BorderSide(
                        color: done ? kAccent : kBorder,
                        width: done ? 1.3 : 1,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => setState(() {
                        if (!done) {
                          _checkedSteps.add(i);
                        } else {
                          _checkedSteps.remove(i);
                        }
                      }),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: done
                                    ? kAccent
                                    : kPrimary.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: done
                                      ? kAccent
                                      : kPrimary.withValues(alpha: 0.4),
                                ),
                              ),
                              child: done
                                  ? const Icon(Icons.check,
                                      color: Colors.white, size: 20)
                                  : Text(
                                      '${i + 1}',
                                      style: const TextStyle(
                                        color: kPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                plan.passi[i],
                                style: TextStyle(
                                  color: done ? kTextDim : kText,
                                  fontSize: 16,
                                  height: 1.45,
                                  decoration: done
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }(),
            ],
        ],
      ],
    );
  }
}
