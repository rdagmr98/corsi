import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/course_models.dart';
import '../../models/reference_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/attendance_service.dart';
import '../../services/course_service.dart';
import '../../services/reference_service.dart';
import '../../services/schedule_service.dart';
import '../../theme.dart';

class AttendeeAttendanceScreen extends ConsumerStatefulWidget {
  final String userId;
  final String courseId;
  const AttendeeAttendanceScreen({super.key, required this.userId, required this.courseId});

  @override
  ConsumerState<AttendeeAttendanceScreen> createState() => _AttendeeAttendanceScreenState();
}

class _AttendeeAttendanceScreenState extends ConsumerState<AttendeeAttendanceScreen> {
  final _courseService     = CourseService();
  final _scheduleService   = ScheduleService();
  final _attendanceService = AttendanceService();
  final _refService        = ReferenceService();

  List<Course> _courses = [];
  Course? _selected;
  String? _filterMode = 'to_recover'; // null=tutti, 'present','absent','recovery','to_recover'

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    setState(() {
      _courses = _courseService.getCoursesForAttendee(widget.userId);
      _selected = _courses.where((c) => c.id == widget.courseId).firstOrNull;
    });
  }

  Future<void> _reload() async {
    await ref.read(authProvider).reloadDb();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_courses.isEmpty) {
      return const Center(child: Text('Nessun corso attivo', style: TextStyle(color: kTextDim)));
    }

    final course = _selected;
    if (course == null) return const SizedBox();

    final lessons   = _scheduleService.getLessonsForCourse(course.id);
    final records   = _attendanceService.getRecordsForAttendee(course.id, widget.userId);
    final recordMap = {for (final r in records) r.scheduleId: r};
    final typeInfo  = _refService.getEffectiveCourseType(course.courseTypeId, course.extensionTypeId, course.mamlCombinationId);

    String normCode(String code) => ScheduleService.normalizeSubCode(code);

    final subNames = <String, String>{
      for (final m in typeInfo?.modules ?? [])
        for (final s in m.submodules) s.code: s.name,
    };
    final subSchedT = <String, int>{};
    final subSchedP = <String, int>{};
    for (final l in lessons) {
      if (l.timeSlot == 0) continue;
      final nc = normCode(l.submoduleCode);
      if (l.type != 'pratica') {
        subSchedT[nc] = (subSchedT[nc] ?? 0) + 1;
      } else {
        subSchedP[nc] = (subSchedP[nc] ?? 0) + 1;
      }
    }
    // n-esima ora della lezione (per tipo e sottomodulo, in ordine cronologico), non il totale.
    final ordinals = ScheduleService.ordinals(
        lessons, (l) => '${l.type != 'pratica' ? 'T' : 'P'}|${normCode(l.submoduleCode)}');
    final subPlanT = <String, int>{
      for (final m in typeInfo?.modules ?? [])
        for (final s in m.submodules)
          s.code: s.theoryHours > 0 ? s.theoryHours : (subSchedT[s.code] ?? 0),
    };
    final subPlanP = <String, int>{
      for (final m in typeInfo?.modules ?? [])
        for (final s in m.submodules)
          s.code: s.practicalHours > 0 ? s.practicalHours : (subSchedP[s.code] ?? 0),
    };

    final modStats = _attendanceService.computePerModuleStats(
      course.id, widget.userId, lessons, modules: typeInfo?.modules);

    // Global totals
    final totalConfirmed = modStats.values.fold(0, (s, m) => s + (m['confirmed'] ?? 0));
    final totalAbsent    = modStats.values.fold(0, (s, m) => s + (m['absent'] ?? 0));
    final totalRecovered = modStats.values.fold(0, (s, m) => s + (m['recovered'] ?? 0));
    final totalPlanned   = typeInfo?.modules.fold<int>(0, (s, m) => s + m.totalHours) ?? totalConfirmed;
    // Ore totali ancora da recuperare: pratica 100% + teoria oltre il 10%.
    final totalToRecover  = modStats.values.fold(0, (s, m) => s + (m['toRecover'] ?? 0));
    final totalToRecoverT = modStats.values.fold(0, (s, m) => s + (m['toRecoverT'] ?? 0));
    final totalToRecoverP = modStats.values.fold(0, (s, m) => s + (m['toRecoverP'] ?? 0));
    final anyWarn         = totalToRecover > 0;
    final completionPct   = totalPlanned > 0
        ? (totalConfirmed.clamp(0, totalPlanned) / totalPlanned)
        : 0.0;

    final modNames = <int, String>{
      for (final m in typeInfo?.modules ?? <ModuleInfo>[]) m.number: m.name,
    };

    // Recovery window: ore ancora da recuperare per modulo (solo quelle >0).
    final recoveryWindow = <int, int>{};
    for (final e in modStats.entries) {
      final toRec = e.value['toRecover'] ?? 0;
      if (toRec > 0) recoveryWindow[e.key] = toRec;
    }

    // Recovery records (synthetic schedule IDs)
    final recoveryRecords = records.where((r) => r.justification == 'recupero').toList()
      ..sort((a, b) {
        final da = a.recoveryDate;
        final db = b.recoveryDate;
        if (da == null || db == null) return 0;
        return db.compareTo(da);
      });
    final recoveryLessonByRec = _attendanceService.pairRecoveriesToAbsenceLessons(
        course.id, widget.userId, lessons);

    // Per ogni assenza, la data del recupero che la "copre" (pool FIFO per modulo+tipo).
    final recoveryPairing =
        _attendanceService.pairAbsenceRecoveries(course.id, widget.userId, lessons);

    // Assenze che richiedono ancora un recupero ora (pratica 100%, teoria solo
    // oltre la soglia 10% del modulo) — stessa logica per-riga del riepilogo
    // per modulo, così il filtro "Da recuperare" non mostra assenze già
    // tollerate entro soglia.
    final needsRecoveryNow = <String>{};
    for (final modNum in {for (final l in lessons) l.moduleNumber}) {
      final details = _attendanceService.absenceDetailsForModule(
          course.id, widget.userId, lessons, modNum, modules: typeInfo?.modules);
      for (final d in details) {
        if (d.needsRecovery) needsRecoveryNow.add(d.lesson.id);
      }
    }

    // Filtered lesson list for tabs (exclude timeSlot==0 and recovery schedule IDs)
    bool isPresent(l) {
      final r = recordMap[l.id];
      if (r == null) return l.confirmed;
      return r.present && r.justification != 'recupero';
    }
    bool isAbsent(l) {
      final r = recordMap[l.id];
      return r != null && !r.present;
    }

    final validLessons = lessons.where((l) => l.timeSlot != 0).toList();
    final toRecoverCount =
        validLessons.where((l) => needsRecoveryNow.contains(l.id)).length;
    final allCount = validLessons.length;
    final presentCount = validLessons.where(isPresent).length;
    final absentCount = validLessons.where(isAbsent).length;
    final recoveryCount = recoveryRecords.length;

    final visibleLessons = validLessons.where((l) {
      if (_filterMode == 'present')    return isPresent(l);
      if (_filterMode == 'absent')     return isAbsent(l);
      if (_filterMode == 'to_recover') return needsRecoveryNow.contains(l.id);
      return true;
    }).toList();

    return RefreshIndicator(
      onRefresh: _reload,
      color: kWarning,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 12),

                  // Global summary card
                  Card(
                    color: kCard,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: anyWarn
                            ? kError.withValues(alpha: 0.4)
                            : kAccent.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          // Su due righe: in quattro colonne le etichette non ci stanno.
                          Row(
                            children: [
                              Expanded(child: _stat('$totalConfirmed', 'Lezioni', kTextDim)),
                              Expanded(child: _stat('$totalAbsent', 'Assenze', totalAbsent > 0 ? kError : kAccent)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: _stat('$totalRecovered', 'Recuperate', kPrimary)),
                              Expanded(
                                child: _stat(
                                  '${(completionPct * 100).toStringAsFixed(0)}%',
                                  'Completamento',
                                  completionPct >= 0.75 ? kAccent : kWarning,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          LinearProgressIndicator(
                            value: completionPct,
                            backgroundColor: kSurface,
                            color: completionPct >= 0.75 ? kAccent : kWarning,
                            minHeight: 6,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Recovery window alert
                  if (recoveryWindow.isNotEmpty) ...[
                    // Titolo sempre visibile; regola e dettaglio per modulo al tocco.
                    Container(
                      decoration: BoxDecoration(
                        color: kError.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: kError.withValues(alpha: 0.35)),
                      ),
                      child: ExpansionTile(
                        shape: const Border(),
                        collapsedShape: const Border(),
                        iconColor: kError,
                        collapsedIconColor: kError,
                        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        title: Row(children: [
                          const Icon(Icons.warning_amber, color: kError, size: 16),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                                'Ore da recuperare: ${totalToRecover}h'
                                '${totalToRecoverP > 0 ? ' · ${totalToRecoverP}h pratica' : ''}'
                                '${totalToRecoverT > 0 ? ' · ${totalToRecoverT}h teoria' : ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: kError, fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                        ]),
                        children: [
                          const Text(
                              'Pratica: 100% delle assenze · Teoria: solo le ore oltre il 10%',
                              style: TextStyle(color: kError, fontSize: 10)),
                          const SizedBox(height: 2),
                          ...recoveryWindow.entries.map((e) {
                            final tT = modStats[e.key]?['toRecoverT'] ?? 0;
                            final tP = modStats[e.key]?['toRecoverP'] ?? 0;
                            final parts = [
                              if (tP > 0) '${tP}h pratica',
                              if (tT > 0) '${tT}h teoria',
                            ].join(' + ');
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '• M${_refService.moduleLabel(e.key)}: ${e.value}h da recuperare ($parts)',
                                style: const TextStyle(color: kError, fontSize: 11),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Per-module stats
                  if (modStats.isNotEmpty) ...[
                    const Text('Dettaglio per modulo',
                        style: TextStyle(color: kTextDim, fontSize: 12, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    ..._buildModuleRows(modStats, modNames, {
                      for (final m in typeInfo?.modules ?? []) m.number: m.totalHours,
                    }),
                    const SizedBox(height: 12),
                  ],

                  // Filter chips
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _filterChip('Da recuperare', 'to_recover', toRecoverCount),
                      _filterChip('Tutte', null, allCount),
                      _filterChip('Presenze', 'present', presentCount),
                      _filterChip('Assenze', 'absent', absentCount),
                      if (recoveryCount > 0)
                        _filterChip('Recuperi', 'recovery', recoveryCount),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),

          // Lesson / recovery list
          if (_filterMode == 'recovery')
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              sliver: recoveryRecords.isEmpty
                  ? SliverToBoxAdapter(
                      child: _emptyStateCard(
                        icon: Icons.replay,
                        color: kTextDim,
                        title: 'Nessun recupero registrato',
                      ),
                    )
                  : SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (_, i) {
                          final r = recoveryRecords[i];
                          final date = r.recoveryDate;
                          final modNum = r.recoveredModule;
                          final sub = r.recoveredSubmodule;
                          final typLabel = r.recoveredType == 'pratica'
                              ? 'Pratica'
                              : (r.recoveredType == 'teoria' ? 'Teoria' : '');
                          final isPratica = (r.recoveredType ?? 'pratica') == 'pratica';
                          final taskLabel = isPratica
                              ? _refService.taskLabelFor(
                                  typeInfo, recoveryLessonByRec[r.id]?.taskId)
                              : null;
                          return Card(
                            color: kCard,
                            margin: const EdgeInsets.only(bottom: 6),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            child: ListTile(
                              dense: true,
                              leading: const Icon(Icons.replay, color: kPrimary, size: 20),
                              title: Text(
                                modNum != null
                                    ? 'Recupero M${_refService.moduleLabel(modNum)}'
                                        '${sub != null ? ' $sub' : ''}'
                                        '${typLabel.isNotEmpty ? ' ($typLabel)' : ''}'
                                        '${taskLabel != null ? ' · $taskLabel' : ''}'
                                        ' – ${modNames[modNum] ?? ''}'
                                    : 'Recupero',
                                style: const TextStyle(color: kText, fontSize: 12),
                              ),
                              subtitle: date != null
                                  ? Text(DateFormat('dd/MM/yyyy').format(date),
                                      style: const TextStyle(color: kTextDim, fontSize: 11))
                                  : null,
                              trailing: const Text('Recuperata',
                                  style: TextStyle(color: kPrimary, fontSize: 11)),
                            ),
                          );
                        },
                        childCount: recoveryRecords.length,
                      ),
                    ),
            )
          else if (visibleLessons.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              sliver: SliverToBoxAdapter(
                child: _emptyLessonsState(totalAbsent: totalAbsent),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (_, i) {
                    final l = visibleLessons[i];
                    final r         = recordMap[l.id];
                    final isRecovery  = r?.justification == 'recupero';
                    final isPresent   = r?.present ?? false;
                    final isJustified = r != null && r.justification != null && r.justification != 'recupero';

                    final isTheory = l.type != 'pratica';
                    final nc = normCode(l.submoduleCode);
                    final ord = ordinals[l.id] ?? 0;
                    final plan = isTheory ? (subPlanT[nc] ?? 0) : (subPlanP[nc] ?? 0);
                    // Ore oltre il piano = recuperi: il contatore non supera il piano.
                    final over = plan > 0 && ord > plan;
                    final typeLabel = isTheory ? 'T' : 'P';
                    final hoursStr = plan > 0
                        ? '$typeLabel ${over ? plan : ord}/$plan h${over ? ' (rec.)' : ''}'
                        : '$typeLabel ${ord}h';
                    final slot = typeInfo?.schedule
                        .slotsForWeekday(l.date.weekday)
                        .where((t) => t.slot == l.timeSlot)
                        .firstOrNull;

                    String displayTopic = l.topic;
                    if (RegExp(r'^\d').hasMatch(l.topic) && l.topic.contains('.')) {
                      displayTopic = subNames[normCode(l.topic)] ?? subNames[nc] ?? l.topic;
                    }
                    final taskLabel = !isTheory
                        ? _refService.taskLabelFor(typeInfo, l.taskId)
                        : null;

                    final recoveredOn = recoveryPairing[l.id];
                    Color statusColor;
                    IconData statusIcon;
                    String statusText;
                    if (r == null && l.confirmed) {
                      statusColor = kAccent;
                      statusIcon  = Icons.check_circle;
                      statusText  = 'Presente';
                    } else if (r == null) {
                      statusColor = kTextDim;
                      statusIcon  = Icons.schedule;
                      statusText  = 'Non registrata';
                    } else if (isRecovery) {
                      statusColor = kPrimary;
                      statusIcon  = Icons.replay;
                      statusText  = 'Recuperata (M${_refService.moduleLabel(r.recoveredModule ?? l.moduleNumber)})';
                    } else if (isPresent) {
                      statusColor = kAccent;
                      statusIcon  = Icons.check_circle;
                      statusText  = 'Presente';
                    } else if (recoveredOn != null) {
                      statusColor = kPrimary;
                      statusIcon  = Icons.replay;
                      statusText  = 'Recuperata il ${DateFormat('dd/MM/yyyy').format(recoveredOn)}';
                    } else if (isJustified) {
                      statusColor = kWarning;
                      statusIcon  = Icons.warning_amber;
                      statusText  = 'Giustificata';
                    } else {
                      statusColor = kError;
                      statusIcon  = Icons.cancel;
                      statusText  = 'Assente';
                    }

                    return Card(
                      color: kCard,
                      margin: const EdgeInsets.only(bottom: 6),
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      // Riga compatta (data, ora, modulo, stato); argomento e ore al tap.
                      child: ExpansionTile(
                        key: ValueKey(l.id),
                        dense: true,
                        shape: const Border(),
                        collapsedShape: const Border(),
                        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        leading: Icon(statusIcon, color: statusColor, size: 20),
                        title: Text(
                            '${DateFormat('dd/MM/yyyy').format(l.date)} · ${l.timeSlot}ª ora · '
                            'M${_refService.moduleLabel(l.moduleNumber)}',
                            style: const TextStyle(color: kText, fontSize: 12, fontWeight: FontWeight.w600)),
                        subtitle: Text(statusText, style: TextStyle(color: statusColor, fontSize: 11)),
                        children: [
                          Text(displayTopic, style: const TextStyle(color: kText, fontSize: 12)),
                          if (taskLabel != null)
                            Text(taskLabel, style: const TextStyle(color: kTextDim, fontSize: 11)),
                          Text(
                              '${slot != null ? '${slot.start}–${slot.end} · ' : ''}'
                              '${isTheory ? 'Teoria' : 'Pratica'} · $hoursStr',
                              style: const TextStyle(color: kTextDim, fontSize: 11)),
                        ],
                      ),
                    );
                  },
                  childCount: visibleLessons.length,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, String? mode, int count) {
    final active = _filterMode == mode;
    return FilterChip(
      label: Text('$label ($count)'),
      selected: active,
      onSelected: (_) => setState(() => _filterMode = mode),
      selectedColor: kPrimary.withValues(alpha: 0.25),
      checkmarkColor: kPrimary,
      labelStyle: TextStyle(
        color: active ? kPrimary : kTextDim,
        fontSize: 12,
        fontWeight: active ? FontWeight.w600 : FontWeight.normal,
      ),
      backgroundColor: kSurface,
      side: BorderSide(color: active ? kPrimary : kBorder),
      padding: const EdgeInsets.symmetric(horizontal: 4),
    );
  }

  Widget _emptyLessonsState({required int totalAbsent}) {
    if (_filterMode == 'to_recover') {
      return _emptyStateCard(
        icon: Icons.check_circle_outline,
        color: kAccent,
        positive: true,
        title: 'Nessuna ora da recuperare — sei in regola',
        subtitle: totalAbsent == 0
            ? 'Tutte le lezioni risultano frequentate regolarmente.'
            : 'Le assenze rientrano nei limiti o risultano già recuperate.',
      );
    }
    if (_filterMode == 'absent') {
      return _emptyStateCard(
        icon: Icons.check_circle_outline,
        color: kAccent,
        positive: true,
        title: 'Nessuna assenza registrata',
      );
    }
    if (_filterMode == 'present') {
      return _emptyStateCard(
        icon: Icons.event_note_outlined,
        color: kTextDim,
        title: 'Nessuna presenza registrata',
      );
    }
    return _emptyStateCard(
      icon: Icons.calendar_today_outlined,
      color: kTextDim,
      title: 'Nessuna lezione in programma',
    );
  }

  Widget _emptyStateCard({
    required IconData icon,
    required Color color,
    required String title,
    String? subtitle,
    bool positive = false,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      decoration: BoxDecoration(
        color: positive ? color.withValues(alpha: 0.08) : kSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: positive ? color.withValues(alpha: 0.35) : kBorder,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 30),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: positive ? color : kText,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(color: kTextDim, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildModuleRows(
    Map<int, Map<String, int>> modStats,
    Map<int, String> modNames,
    Map<int, int> modPlanHours,
  ) {
    final entries = modStats.entries
        .where((e) => (e.value['confirmed'] ?? 0) > 0)
        .toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    return entries.map((e) {
      final mod   = e.key;
      final st    = e.value;
      final conf  = st['confirmed'] ?? 0;
      final absent = st['absent'] ?? 0;
      final rec   = st['recovered'] ?? 0;
      final unrec = st['unrecovered'] ?? 0;
      final plan  = modPlanHours[mod] ?? conf;
      final pct   = plan > 0 ? (plan - unrec) / plan : 1.0;
      final toRec  = st['toRecover'] ?? 0;
      final toRecT = st['toRecoverT'] ?? 0;
      final toRecP = st['toRecoverP'] ?? 0;
      final warn  = toRec > 0;
      final color = warn ? kError : (pct >= 0.90 ? kAccent : kWarning);
      final presPct = plan > 0
          ? ((plan - absent) / plan * 100).toStringAsFixed(0)
          : '100';
      final absPct =
          plan > 0 ? (absent / plan * 100).toStringAsFixed(0) : '0';
      // Dettaglio teoria/pratica: assenze, quante recuperate, quante ancora da recuperare
      final absentT = st['absentT'] ?? 0;
      final absentP = st['absentP'] ?? 0;
      final recT    = st['recoveredT'] ?? 0;
      final recP    = st['recoveredP'] ?? 0;
      String typeDetail(String lbl, int a, int r, int u) {
        if (a == 0 && r == 0) return '';
        final buf = StringBuffer('$lbl: $a ass.');
        if (r > 0) buf.write(' · $r recuperate');
        if (u > 0) buf.write(' · $u da recuperare');
        return buf.toString();
      }
      final breakdown = [
        typeDetail('Teoria', absentT, recT, toRecT),
        typeDetail('Pratica', absentP, recP, toRecP),
      ].where((s) => s.isNotEmpty).join('\n');
      final hasActivity = absent > 0 || rec > 0;

      return Card(
        color: kSurface,
        margin: const EdgeInsets.only(bottom: 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: warn ? kError.withValues(alpha: 0.4) : kBorder),
        ),
        // Riga pulita (modulo + nome + %); statistiche dettagliate al tocco.
        child: ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text('M${_refService.moduleLabel(mod)}',
                    style: TextStyle(
                        color: color, fontSize: 11, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(modNames[mod] ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kText, fontSize: 11)),
              ),
              const SizedBox(width: 8),
              Text(
                '${(pct * 100).toStringAsFixed(0)}%',
                style: TextStyle(
                    color: color, fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          children: [
            Text(
              !hasActivity
                  ? 'Pres. 100% · Ass. 0% — nessuna assenza su $plan ore prev.'
                  : 'Pres. $presPct% · Ass. $absPct% — $absent ass. · $rec rec. · $unrec non rec. / $plan ore prev.',
              style: TextStyle(color: warn ? kError : kTextDim, fontSize: 10),
            ),
            if (breakdown.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  breakdown,
                  style: TextStyle(color: warn ? kError : kTextDim, fontSize: 10),
                ),
              ),
            if (warn)
              Text(
                  'DA RECUPERARE: ${toRec}h'
                  '${toRecP > 0 ? ' · ${toRecP}h pratica' : ''}'
                  '${toRecT > 0 ? ' · ${toRecT}h teoria' : ''}',
                  style: const TextStyle(
                      color: kError, fontSize: 10, fontWeight: FontWeight.bold)),
          ],
        ),
      );
    }).toList();
  }

  Widget _stat(String value, String label, Color color) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(value,
          textAlign: TextAlign.center,
          style: TextStyle(color: color, fontSize: 22, fontWeight: FontWeight.bold)),
      Text(label,
          textAlign: TextAlign.center,
          style: const TextStyle(color: kTextDim, fontSize: 11)),
    ],
  );
}
