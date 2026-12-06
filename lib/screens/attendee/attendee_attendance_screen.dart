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
import '../../widgets/home_status.dart';
import '../../widgets/status_card.dart';

class AttendeeAttendanceScreen extends ConsumerStatefulWidget {
  final String userId;
  final String courseId;

  /// Solo le ore da recuperare, con i moduli interessati (card in home).
  final bool recoveryOnly;
  const AttendeeAttendanceScreen({
    super.key,
    required this.userId,
    required this.courseId,
    this.recoveryOnly = false,
  });

  @override
  ConsumerState<AttendeeAttendanceScreen> createState() =>
      _AttendeeAttendanceScreenState();
}

class _AttendeeAttendanceScreenState
    extends ConsumerState<AttendeeAttendanceScreen> {
  final _courseService = CourseService();
  final _scheduleService = ScheduleService();
  final _attendanceService = AttendanceService();
  final _refService = ReferenceService();

  List<Course> _courses = [];
  Course? _selected;
  String? _filterMode =
      'to_recover'; // null=tutti, 'present','absent','recovery','to_recover'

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
      return const Center(
        child: Text('Nessun corso attivo', style: TextStyle(color: kTextDim)),
      );
    }

    final course = _selected;
    if (course == null) return const SizedBox();

    final lessons = _scheduleService.getLessonsForCourse(course.id);
    final records =
        _attendanceService.getRecordsForAttendee(course.id, widget.userId);
    final recordMap = {for (final r in records) r.scheduleId: r};
    final typeInfo = _refService.getEffectiveCourseType(
      course.courseTypeId,
      course.extensionTypeId,
      course.mamlCombinationId,
    );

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
      lessons,
      (l) => '${l.type != 'pratica' ? 'T' : 'P'}|${normCode(l.submoduleCode)}',
    );
    final subPlanT = <String, int>{
      for (final m in typeInfo?.modules ?? [])
        for (final s in m.submodules)
          s.code: s.theoryHours > 0 ? s.theoryHours : (subSchedT[s.code] ?? 0),
    };
    final subPlanP = <String, int>{
      for (final m in typeInfo?.modules ?? [])
        for (final s in m.submodules)
          s.code: s.practicalHours > 0
              ? s.practicalHours
              : (subSchedP[s.code] ?? 0),
    };

    final modStats = _attendanceService.computePerModuleStats(
      course.id,
      widget.userId,
      lessons,
      modules: typeInfo?.modules,
    );

    // Global totals
    final totalConfirmed =
        modStats.values.fold(0, (s, m) => s + (m['confirmed'] ?? 0));
    final totalAbsent =
        modStats.values.fold(0, (s, m) => s + (m['absent'] ?? 0));
    final totalRecovered =
        modStats.values.fold(0, (s, m) => s + (m['recovered'] ?? 0));
    final totalPlanned =
        typeInfo?.modules.fold<int>(0, (s, m) => s + m.totalHours) ??
            totalConfirmed;
    // Ore totali ancora da recuperare: pratica 100% + teoria oltre il 10%.
    final totalToRecover =
        modStats.values.fold(0, (s, m) => s + (m['toRecover'] ?? 0));
    final totalToRecoverT =
        modStats.values.fold(0, (s, m) => s + (m['toRecoverT'] ?? 0));
    final anyWarn = totalToRecover > 0;
    final completionPct = totalPlanned > 0
        ? (totalConfirmed.clamp(0, totalPlanned) / totalPlanned)
        : 0.0;

    final modNames = <int, String>{
      for (final m in typeInfo?.modules ?? <ModuleInfo>[]) m.number: m.name,
    };
    final modTheory = <int, int>{
      for (final m in typeInfo?.modules ?? <ModuleInfo>[])
        m.number: m.theoryHours,
    };

    // Recovery window: ore ancora da recuperare per modulo (solo quelle >0).
    final recoveryWindow = <int, int>{};
    for (final e in modStats.entries) {
      final toRec = e.value['toRecover'] ?? 0;
      if (toRec > 0) recoveryWindow[e.key] = toRec;
    }

    // Recovery records (synthetic schedule IDs)
    final recoveryRecords =
        records.where((r) => r.justification == 'recupero').toList()
          ..sort((a, b) {
            final da = a.recoveryDate;
            final db = b.recoveryDate;
            if (da == null || db == null) return 0;
            return db.compareTo(da);
          });
    final recoveryLessonByRec =
        _attendanceService.pairRecoveriesToAbsenceLessons(
      course.id,
      widget.userId,
      lessons,
    );

    // Per ogni assenza, la data del recupero che la "copre" (pool FIFO per modulo+tipo).
    final recoveryPairing = _attendanceService.pairAbsenceRecoveries(
      course.id,
      widget.userId,
      lessons,
    );

    // Assenze che richiedono ancora un recupero ora (pratica 100%, teoria solo
    // oltre la soglia 10% del modulo) — stessa logica per-riga del riepilogo
    // per modulo, così il filtro "Da recuperare" non mostra assenze già
    // tollerate entro soglia.
    final needsRecoveryNow = <String>{};
    for (final modNum in {for (final l in lessons) l.moduleNumber}) {
      final details = _attendanceService.absenceDetailsForModule(
        course.id,
        widget.userId,
        lessons,
        modNum,
        modules: typeInfo?.modules,
      );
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
      if (widget.recoveryOnly) return needsRecoveryNow.contains(l.id);
      if (_filterMode == 'present') return isPresent(l);
      if (_filterMode == 'absent') return isAbsent(l);
      if (_filterMode == 'to_recover') return needsRecoveryNow.contains(l.id);
      return true;
    }).toList();

    String pctStr(double p) => '${(p * 100).toStringAsFixed(0)}%';
    final filters = <String, String>{
      'to_recover': 'Da recuperare ($toRecoverCount)',
      'all': 'Tutte ($allCount)',
      'present': 'Presenze ($presentCount)',
      'absent': 'Assenze ($absentCount)',
      if (recoveryCount > 0) 'recovery': 'Recuperi ($recoveryCount)',
    };

    return RefreshIndicator(
      onRefresh: _reload,
      color: kPrimary,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.recoveryOnly && !anyWarn)
                    const PlainCard(
                      child: Text(
                        'Nessuna ora da recuperare: le assenze rientrano nei limiti o sono già recuperate.',
                        style: mainTextStyle,
                      ),
                    ),
                  if (anyWarn && widget.recoveryOnly)
                    _recoveryCard(modStats, modNames, modTheory,
                        totalToRecover, totalToRecoverT),
                  if (!widget.recoveryOnly)
                  PlainCard(
                    accent: kAccent,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Avanzamento corso',
                                      style: mainTextStyle),
                                  Text(
                                    'Su $totalPlanned ore previste',
                                    style: dimTextStyle,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              pctStr(completionPct),
                              style: const TextStyle(
                                color: kAccent,
                                fontSize: 32,
                                fontWeight: FontWeight.w700,
                                height: 1.0,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        thinBar(completionPct, kAccent),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: kSurface.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: kBorder),
                          ),
                          child: IntrinsicHeight(
                            child: Row(
                              children: [
                                _statCell('$totalConfirmed', 'Svolte', kText),
                                const VerticalDivider(
                                    width: 1, thickness: 1, color: kBorder),
                                _statCell(
                                  '$totalAbsent',
                                  'Assenze',
                                  totalAbsent > 0 ? kError : kText,
                                ),
                                const VerticalDivider(
                                    width: 1, thickness: 1, color: kBorder),
                                _statCell(
                                  '$totalRecovered',
                                  'Recuperate',
                                  totalRecovered > 0 ? kPrimary : kText,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (anyWarn && !widget.recoveryOnly) ...[
                    const SizedBox(height: 12),
                    _recoveryCard(modStats, modNames, modTheory,
                        totalToRecover, totalToRecoverT),
                  ],
                  if (modStats.isNotEmpty && !widget.recoveryOnly) ...[
                    const SizedBox(height: 24),
                    const Text('Per modulo', style: sectionTitleStyle),
                    const SizedBox(height: 10),
                    PlainCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _buildModuleRows(modStats, modNames, {
                          for (final m in typeInfo?.modules ?? [])
                            m.number: m.totalHours,
                        }),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text(
                      widget.recoveryOnly
                          ? 'Ore da recuperare nel registro'
                          : 'Registro lezioni',
                      style: sectionTitleStyle),
                  const SizedBox(height: 10),
                  if (!widget.recoveryOnly)
                  PlainCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: DropdownButton<String>(
                      value: _filterMode ?? 'all',
                      isExpanded: true,
                      underline: const SizedBox(),
                      dropdownColor: kSurface,
                      style: mainTextStyle,
                      items: [
                        for (final e in filters.entries)
                          DropdownMenuItem(value: e.key, child: Text(e.value)),
                      ],
                      onChanged: (v) =>
                          setState(() => _filterMode = v == 'all' ? null : v),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ),
            ),
          ),

          // Registro: una card, una riga per ora (o per recupero).
          if (_filterMode == 'recovery' && recoveryRecords.isNotEmpty)
            _listSliver(recoveryRecords.length, (i) {
              final r = recoveryRecords[i];
              final date = r.recoveryDate;
              final modNum = r.recoveredModule;
              final isPratica = (r.recoveredType ?? 'pratica') == 'pratica';
              final taskLabel = isPratica
                  ? _refService.taskLabelFor(
                      typeInfo,
                      recoveryLessonByRec[r.id]?.taskId,
                    )
                  : null;
              return Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      date != null
                          ? 'Recupero · ${DateFormat('dd/MM/yyyy').format(date)}'
                          : 'Recupero',
                      style: mainTextStyle,
                    ),
                    if (modNum != null)
                      Text.rich(
                        TextSpan(children: [
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: moduleDot(modNum),
                          ),
                          TextSpan(
                            text: [
                              'M${_refService.moduleLabel(modNum)}',
                              if (r.recoveredSubmodule != null)
                                r.recoveredSubmodule!,
                              if (r.recoveredType == 'pratica') 'Pratica',
                              if (r.recoveredType == 'teoria') 'Teoria',
                              if (taskLabel != null) taskLabel,
                              if ((modNames[modNum] ?? '').isNotEmpty)
                                modNames[modNum]!,
                            ].join(' · '),
                          ),
                        ]),
                        style: dimTextStyle,
                      ),
                  ],
                ),
              );
            })
          else if (_filterMode == 'recovery' || visibleLessons.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              sliver: SliverToBoxAdapter(
                child: _emptyState(totalAbsent: totalAbsent),
              ),
            )
          else
            _listSliver(visibleLessons.length, (i) {
              final l = visibleLessons[i];
              final r = recordMap[l.id];
              final isRecovery = r?.justification == 'recupero';
              final isPresent = r?.present ?? false;
              final isJustified = r != null &&
                  r.justification != null &&
                  r.justification != 'recupero';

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
                displayTopic =
                    subNames[normCode(l.topic)] ?? subNames[nc] ?? l.topic;
              }
              final taskLabel = !isTheory
                  ? _refService.taskLabelFor(typeInfo, l.taskId)
                  : null;

              final recoveredOn = recoveryPairing[l.id];
              // Colore solo per lo stato che chiede attenzione.
              final (String statusText, Color statusColor) = switch (true) {
                _ when r == null && l.confirmed => ('Presente', kTextDim),
                _ when r == null => ('Non registrata', kTextDim),
                _ when isRecovery => (
                    'Recuperata (M${_refService.moduleLabel(r.recoveredModule ?? l.moduleNumber)})',
                    kAccent
                  ),
                _ when isPresent => ('Presente', kTextDim),
                _ when recoveredOn != null => (
                    'Recuperata il ${DateFormat('dd/MM/yyyy').format(recoveredOn)}',
                    kAccent
                  ),
                _ when isJustified => ('Giustificata', kWarning),
                _ => ('Assente', kError),
              };

              return Material(
                type: MaterialType.transparency,
                child: ExpansionTile(
                  key: ValueKey(l.id),
                  shape: const Border(),
                  collapsedShape: const Border(),
                  iconColor: kTextDim,
                  collapsedIconColor: kTextDim,
                  tilePadding: const EdgeInsets.fromLTRB(14, 2, 10, 2),
                  childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  title: Text(
                    '${DateFormat('dd/MM/yyyy').format(l.date)} · ${l.timeSlot}ª ora',
                    style: mainTextStyle,
                  ),
                  subtitle: Text.rich(
                    TextSpan(children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: moduleDot(l.moduleNumber),
                      ),
                      TextSpan(
                        text: [
                          'M${_refService.moduleLabel(l.moduleNumber)}',
                          if (l.submoduleCode.isNotEmpty) l.submoduleCode,
                          '',
                        ].join(' · '),
                      ),
                      TextSpan(
                        text: statusText,
                        style: TextStyle(color: statusColor),
                      ),
                    ]),
                    style: dimTextStyle,
                  ),
                  children: [
                    Text(displayTopic,
                        style: const TextStyle(color: kText, fontSize: 14)),
                    if (taskLabel != null) Text(taskLabel, style: dimTextStyle),
                    Text(
                      [
                        isTheory ? 'Teoria' : 'Pratica',
                        if (slot != null) '${slot.start}–${slot.end}',
                        hoursStr,
                      ].join(' · '),
                      style: dimTextStyle,
                    ),
                  ],
                ),
              );
            }),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }

  Widget _statCell(String value, String label, Color color) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  style: TextStyle(
                    color: color,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label, style: dimTextStyle),
              ),
            ],
          ),
        ),
      );

  /// Elenco lungo in una card sola, righe separate da un Divider.
  Widget _listSliver(int count, Widget Function(int) row) => SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: DecoratedSliver(
          decoration: BoxDecoration(
            color: kCard,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kBorder),
          ),
          sliver: SliverList.separated(
            itemCount: count,
            itemBuilder: (_, i) => row(i),
            separatorBuilder: (_, __) => rowDivider,
          ),
        ),
      );

  Widget _emptyState({required int totalAbsent}) {
    final (String title, String? sub) = switch (_filterMode) {
      'to_recover' => (
          'Nessuna ora da recuperare',
          totalAbsent == 0
              ? 'Tutte le lezioni risultano frequentate.'
              : 'Le assenze rientrano nei limiti o sono già recuperate.'
        ),
      'absent' => ('Nessuna assenza registrata', null),
      'present' => ('Nessuna presenza registrata', null),
      'recovery' => ('Nessun recupero registrato', null),
      _ => ('Nessuna lezione in programma', null),
    };
    return PlainCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: mainTextStyle),
          if (sub != null) Text(sub, style: dimTextStyle),
        ],
      ),
    );
  }

  /// Ore da recuperare, solo i moduli interessati, con il perché: la pratica
  /// persa si recupera tutta, la teoria solo oltre il 10% delle ore di teoria
  /// del modulo. La presenza sul totale del modulo (es. 91%) non dice niente.
  Widget _recoveryCard(
    Map<int, Map<String, int>> modStats,
    Map<int, String> modNames,
    Map<int, int> modTheory,
    int total,
    int totalT,
  ) {
    final color = AttendeeRecoveryCard.colorFor(
        toRecover: total, toRecoverT: totalT);
    final mods = modStats.entries
        .where((e) => (e.value['toRecover'] ?? 0) > 0)
        .toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    Widget line(String t) => Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(t, style: dimTextStyle.copyWith(fontSize: 12.5)),
        );
    return NoticeCard(
      icon: Icons.event_busy_outlined,
      color: color,
      title: 'Da recuperare: $total h',
      text: 'Pratica: tutte le ore perse. Teoria: le ore oltre il 10% di '
          'teoria del modulo.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final e in mods) ...[
            const Divider(height: 14, color: kBorder),
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      moduleDot(e.key),
                      Expanded(
                        child: Text(
                          'M${_refService.moduleLabel(e.key)} ${modNames[e.key] ?? ''}',
                          style: mainTextStyle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('${e.value['toRecover']} h',
                          style: mainTextStyle.copyWith(
                              color: color, fontWeight: FontWeight.w700)),
                    ],
                  ),
                  if ((e.value['toRecoverT'] ?? 0) > 0)
                    line('Teoria: ${e.value['toRecoverT']} h. Assenze '
                        '${e.value['absentT'] ?? 0} h su ${modTheory[e.key] ?? 0} h, '
                        'ammesse ${e.value['threshold'] ?? 0} h (10%)'
                        '${(e.value['recoveredT'] ?? 0) > 0 ? ', già recuperate ${e.value['recoveredT']} h' : ''}.'),
                  if ((e.value['toRecoverP'] ?? 0) > 0)
                    line('Pratica: ${e.value['toRecoverP']} h, va recuperata tutta'
                        '${(e.value['recoveredP'] ?? 0) > 0 ? ' (già recuperate ${e.value['recoveredP']} h)' : ''}.'),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Un modulo per riga: percentuale di presenza, al tap il dettaglio.
  List<Widget> _buildModuleRows(
    Map<int, Map<String, int>> modStats,
    Map<int, String> modNames,
    Map<int, int> modPlanHours,
  ) {
    final entries = modStats.entries
        .where((e) => (e.value['confirmed'] ?? 0) > 0)
        .toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    Widget moduleRow(MapEntry<int, Map<String, int>> e) {
      final mod = e.key;
      final st = e.value;
      final conf = st['confirmed'] ?? 0;
      final absent = st['absent'] ?? 0;
      final rec = st['recovered'] ?? 0;
      final unrec = st['unrecovered'] ?? 0;
      final plan = modPlanHours[mod] ?? conf;
      final pct = plan > 0 ? (plan - unrec) / plan : 1.0;
      final toRec = st['toRecover'] ?? 0;
      final toRecT = st['toRecoverT'] ?? 0;
      final toRecP = st['toRecoverP'] ?? 0;
      final warn = toRec > 0;
      final absPct = plan > 0 ? (absent / plan * 100).toStringAsFixed(0) : '0';
      // Dettaglio teoria/pratica: assenze, recuperate, ancora da recuperare.
      String typeDetail(String lbl, int a, int r, int u) {
        if (a == 0 && r == 0) return '';
        final buf = StringBuffer('$lbl: $a assenze');
        if (r > 0) buf.write(' · $r recuperate');
        if (u > 0) buf.write(' · $u da recuperare');
        return buf.toString();
      }

      final breakdown = [
        typeDetail('Teoria', st['absentT'] ?? 0, st['recoveredT'] ?? 0, toRecT),
        typeDetail(
            'Pratica', st['absentP'] ?? 0, st['recoveredP'] ?? 0, toRecP),
      ].where((s) => s.isNotEmpty);

      return ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: kTextDim,
        collapsedIconColor: kTextDim,
        tilePadding: const EdgeInsets.fromLTRB(14, 2, 10, 2),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: moduleDot(mod),
                  ),
                  TextSpan(
                    text:
                        'M${_refService.moduleLabel(mod)} ${modNames[mod] ?? ''}',
                  ),
                ]),
                style: mainTextStyle,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              warn ? 'Recupera $toRec h' : '${(pct * 100).toStringAsFixed(0)}%',
              style: mainTextStyle.copyWith(
                color: warn ? kError : kAccent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              thinBar(pct, warn ? kError : moduleColor(mod), height: 3),
              if (warn) ...[
                const SizedBox(height: 4),
                Text(
                  [
                    'Da recuperare: $toRec h',
                    if (toRecP > 0) '$toRecP h pratica',
                    if (toRecT > 0) '$toRecT h teoria',
                  ].join(' · '),
                  style: dimTextStyle.copyWith(color: kError),
                ),
              ],
            ],
          ),
        ),
        children: [
          Text(
            absent == 0 && rec == 0
                ? 'Nessuna assenza su $plan ore previste'
                : '$absent assenze su $plan ore previste ($absPct%)'
                    '${rec > 0 ? ' · $rec recuperate' : ''}',
            style: dimTextStyle,
          ),
          for (final b in breakdown) Text(b, style: dimTextStyle),
        ],
      );
    }

    return [
      for (final e in entries) ...[
        if (e != entries.first) rowDivider,
        moduleRow(e),
      ],
    ];
  }
}
