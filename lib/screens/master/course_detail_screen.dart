import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/course_models.dart';
import '../../models/grade_models.dart';
import '../../models/reference_models.dart';
import '../../models/schedule_models.dart';
import '../../models/user_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/attendance_service.dart';
import '../../services/grade_service.dart';
import '../../services/reference_service.dart';
import '../../services/schedule_service.dart';
import '../../services/user_service.dart';
import '../../theme.dart';
import '../../widgets/grade_filters_bar.dart';
import '../director/lessons_log_tab.dart';
import 'certificates_tab.dart';

/// Ore confermate e ore del programma. Le confermate sono cappate al monte ore
/// di ogni modulo: le eccedenze sono recuperi.
(int done, int planned) courseHours(
    List<ModuleInfo> modules, Iterable<ScheduledLesson> confirmed) {
  final byMod = <int, int>{};
  for (final l in confirmed) {
    byMod[l.moduleNumber] = (byMod[l.moduleNumber] ?? 0) + 1;
  }
  var done = 0, planned = 0;
  for (final m in modules) {
    final t = m.totalHours, raw = byMod[m.number] ?? 0;
    planned += t;
    done += t > 0 && raw > t ? t : raw;
  }
  return (done, planned);
}

/// Istruttori che hanno tenuto almeno una lezione fra [lessons].
int instructorsIn(Iterable<ScheduledLesson> lessons) => {
      for (final l in lessons) ...[l.instructorId, l.instructorId2]
    }.where((id) => id != null && id.isNotEmpty).length;

class MasterCourseDetailScreen extends ConsumerStatefulWidget {
  final Course course;
  const MasterCourseDetailScreen({super.key, required this.course});

  @override
  ConsumerState<MasterCourseDetailScreen> createState() => _State();
}

class _State extends ConsumerState<MasterCourseDetailScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _scheduleService = ScheduleService();
  final _attendanceService = AttendanceService();
  final _gradeService = GradeService();
  final _refService = ReferenceService();
  final _userService = UserService();
  final _gradeFilters = GradeFilters();
  final _gradesHCtrl = ScrollController();

  late Course _course;
  late List<ScheduledLesson> _lessons;
  late List<AppUser> _attendees;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _gradesHCtrl.dispose();
    super.dispose();
  }

  void _load() {
    _course = widget.course;
    _lessons = _scheduleService.getLessonsForCourse(_course.id);
    final allUsers = _userService.getAllUsers();
    _attendees = allUsers.where((u) => _course.attendeeIds.contains(u.id)).toList()
      ..sort((a, b) => a.cognome.compareTo(b.cognome));
  }

  Future<void> _reload() async {
    await ref.read(authProvider).reloadDb();
    setState(_load);
  }

  @override
  Widget build(BuildContext context) {
    final typeInfo = _refService.getEffectiveCourseType(_course.courseTypeId, _course.extensionTypeId, _course.mamlCombinationId);
    final confirmedLessons = _lessons.where((l) => l.confirmed && l.timeSlot > 0).toList();

    return Dialog(
      backgroundColor: kBg,
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        // Desktop 16:9: quasi tutta la finestra (tabella voti con molti moduli).
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width - 24,
          maxHeight: MediaQuery.of(context).size.height * 0.92,
        ),
        child: Column(children: [
          // Header
          Container(
            color: kSurface,
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
            child: Row(children: [
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_course.title,
                      style: const TextStyle(color: kText, fontSize: 18, fontWeight: FontWeight.bold)),
                  Text(
                    '${typeInfo?.name ?? ''} · ${_attendees.length} freq. · ${instructorsIn(confirmedLessons)} istr. ·${confirmedLessons.length} lezioni svolte',
                    style: const TextStyle(color: kTextDim, fontSize: 12),
                  ),
                ],
              )),
              IconButton(icon: const Icon(Icons.refresh, color: kTextDim), onPressed: _reload),
              IconButton(icon: const Icon(Icons.close, color: kTextDim),
                  onPressed: () => Navigator.pop(context)),
            ]),
          ),
          TabBar(
            controller: _tabController,
            indicatorColor: kPrimary,
            labelColor: kPrimary,
            unselectedLabelColor: kTextDim,
            tabs: const [
              Tab(text: 'Riepilogo'),
              Tab(text: 'Storico'),
              Tab(text: 'Presenze'),
              Tab(text: 'Voti'),
              Tab(text: 'Certificati'),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildOverview(typeInfo, confirmedLessons),
                DirectorLessonsLogTab(
                  userId: ref.read(authProvider).currentUser?.id ?? '',
                  coursesOverride: [_course],
                  fixedCourseId: _course.id,
                ),
                _buildAttendance(typeInfo),
                _buildGrades(typeInfo),
                CertificatesTab(
                  course: _course,
                  modules: typeInfo?.modules ?? const <ModuleInfo>[],
                  attendees: _attendees,
                  issuedBy: ref.read(authProvider).currentUser?.id ?? '',
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  // ── Overview tab ──────────────────────────────────────────────────────────
  Widget _buildOverview(dynamic typeInfo, List<ScheduledLesson> confirmed) {
    final modules = typeInfo?.modules ?? [];
    final confirmedByMod = <int, int>{};
    final confirmedTByMod = <int, int>{};
    final confirmedPByMod = <int, int>{};
    final confirmedSubT = <String, int>{};
    final confirmedSubP = <String, int>{};
    for (final l in confirmed) {
      confirmedByMod[l.moduleNumber] = (confirmedByMod[l.moduleNumber] ?? 0) + 1;
      if (l.isTheory) {
        confirmedTByMod[l.moduleNumber] = (confirmedTByMod[l.moduleNumber] ?? 0) + 1;
        final nc = ScheduleService.normalizeSubCode(l.submoduleCode);
        if (nc.isNotEmpty) confirmedSubT[nc] = (confirmedSubT[nc] ?? 0) + 1;
      } else {
        confirmedPByMod[l.moduleNumber] = (confirmedPByMod[l.moduleNumber] ?? 0) + 1;
        final nc = ScheduleService.normalizeSubCode(l.submoduleCode);
        if (nc.isNotEmpty) confirmedSubP[nc] = (confirmedSubP[nc] ?? 0) + 1;
      }
    }

    final (totalDone, totalPlanned) =
        courseHours(List<ModuleInfo>.from(modules), confirmed);
    final overallPct = totalPlanned > 0 ? totalDone / totalPlanned : 0.0;

    return ListView(padding: const EdgeInsets.all(20), children: [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: kCard,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: kPrimary.withOpacity(0.3)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(
              child: Text('Completamento corso',
                  style: TextStyle(color: kText, fontSize: 14, fontWeight: FontWeight.bold)),
            ),
            Text('${(overallPct * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                    color: overallPct >= 1 ? kAccent : kPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: overallPct.clamp(0.0, 1.0),
            color: overallPct >= 1 ? kAccent : kPrimary,
            backgroundColor: kSurface,
            minHeight: 7,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 6),
          Text('$totalDone / $totalPlanned ore confermate',
              style: const TextStyle(color: kTextDim, fontSize: 11)),
        ]),
      ),
      const SizedBox(height: 20),
      Text('Avanzamento per modulo', style: const TextStyle(color: kText, fontSize: 14, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      ...modules.map((m) {
        final rawDone = confirmedByMod[m.number] ?? 0;
        final rawDoneT = confirmedTByMod[m.number] ?? 0;
        final rawDoneP = confirmedPByMod[m.number] ?? 0;
        final total = m.totalHours;
        final done = total > 0 && rawDone > total ? total : rawDone;
        final doneT = m.theoryHours > 0 && rawDoneT > m.theoryHours ? m.theoryHours : rawDoneT;
        final doneP = m.practicalHours > 0 && rawDoneP > m.practicalHours ? m.practicalHours : rawDoneP;
        final pT = total > 0 ? doneT / total : 0.0;
        final pP = total > 0 ? doneP / total : 0.0;
        final col = moduleColor(m.number);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _showModuleDetail(context, m, doneT.toDouble(), doneP.toDouble(), confirmedSubT, confirmedSubP),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  decoration: BoxDecoration(
                    color: col.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text('M${m.displayCode}',
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: TextStyle(color: col, fontSize: 10, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(m.name, style: const TextStyle(color: kText, fontSize: 12), overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 8),
                Text('$done / $total', style: TextStyle(color: done >= total ? kAccent : kTextDim, fontSize: 11)),
              ]),
              const SizedBox(height: 4),
              splitBar(pT, pP, height: 5),
            ]),
          ),
        );
      }),
    ]);
  }

  // ── Attendance tab ────────────────────────────────────────────────────────
  Widget _buildAttendance(dynamic typeInfo) {
    if (_attendees.isEmpty) {
      return const Center(child: Text('Nessun frequentatore', style: TextStyle(color: kTextDim)));
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      itemCount: _attendees.length,
      itemBuilder: (_, i) {
        final a = _attendees[i];
        final modStats = _attendanceService.computePerModuleStats(
            _course.id, a.id, _lessons, modules: typeInfo?.modules);
        final totalAbsent = modStats.values.fold(0, (s, m) => s + (m['absent'] ?? 0));
        final totalUnrec = modStats.values.fold(0, (s, m) => s + (m['unrecovered'] ?? 0));
        final totalPlanned = typeInfo?.modules.fold<int>(0, (s, m) => s + (m.totalHours as int)) ?? 0;
        final presPct = totalPlanned > 0
            ? ((totalPlanned - totalAbsent) / totalPlanned * 100).toStringAsFixed(0)
            : '100';
        final absPct = totalPlanned > 0
            ? (totalAbsent / totalPlanned * 100).toStringAsFixed(0)
            : '0';
        final anyWarn = modStats.values.any((m) => (m['toRecover'] ?? 0) > 0);

        return Card(
          color: kCard,
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: anyWarn ? kError.withOpacity(0.35) : kBorder),
          ),
          child: ExpansionTile(
            leading: CircleAvatar(
              backgroundColor: anyWarn ? kError.withOpacity(0.15) : kPrimary.withOpacity(0.15),
              child: Text(a.cognome.isNotEmpty ? a.cognome[0].toUpperCase() : '?',
                  style: TextStyle(color: anyWarn ? kError : kPrimary, fontWeight: FontWeight.bold, fontSize: 13)),
            ),
            title: Text(a.fullName, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kText, fontSize: 13)),
            subtitle: Text(
              'Pres. $presPct% · Ass. $absPct% — $totalAbsent ore ass. · $totalUnrec non rec. su $totalPlanned ore prev.',
              style: TextStyle(color: anyWarn ? kError : kTextDim, fontSize: 11),
            ),
            children: typeInfo == null ? [] : typeInfo.modules
                .where((mod) => modStats.containsKey(mod.number) && (modStats[mod.number]!['confirmed'] ?? 0) > 0)
                .map((mod) {
              final stats = modStats[mod.number]!;
              final absent = stats['absent'] ?? 0;
              final unrecovered  = stats['unrecovered'] ?? 0;
              final toRecoverT   = stats['toRecoverT'] ?? 0;
              final toRecoverP   = stats['toRecoverP'] ?? 0;
              final toRecover    = stats['toRecover'] ?? 0;
              final warn = toRecover > 0;
              final modPlan = mod.totalHours;
              final mPresPct = modPlan > 0
                  ? ((modPlan - absent) / modPlan * 100).toStringAsFixed(0)
                  : '100';
              final mAbsPct =
                  modPlan > 0 ? (absent / modPlan * 100).toStringAsFixed(0) : '0';
              final details = absent > 0
                  ? _attendanceService.absenceDetailsForModule(
                      _course.id, a.id, _lessons, mod.number, modules: [mod])
                  : const <AbsenceDetail>[];
              String submoduleName(String? code) {
                if (code == null) return '';
                final nc = ScheduleService.normalizeSubCode(code);
                for (final s in mod.submodules) {
                  if (ScheduleService.normalizeSubCode(s.code) == nc) return s.name;
                }
                return code;
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.fromLTRB(24, 0, 8, 0),
                    leading: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: (warn ? kError : kPrimary).withOpacity(0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('M${mod.displayCode}',
                          style: TextStyle(color: warn ? kError : kPrimary, fontSize: 11, fontWeight: FontWeight.bold)),
                    ),
                    title: Text(mod.name, style: const TextStyle(color: kText, fontSize: 12), overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      absent == 0
                          ? 'Pres. 100% · Ass. 0% — nessuna assenza su $modPlan ore prev.'
                          : [
                              'Pres. $mPresPct% · Ass. $mAbsPct% — $unrecovered non rec.',
                              if (toRecoverP > 0) 'P: ${toRecoverP}h (100%)',
                              if (toRecoverT > 0) 'T: ${toRecoverT}h (oltre 10%)',
                            ].join(' — '),
                      style: TextStyle(color: warn ? kError : kTextDim, fontSize: 11),
                    ),
                  ),
                  if (details.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(56, 0, 12, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: details.map((d) {
                          final color = d.isRecovered
                              ? kPrimary
                              : d.isTolerated
                                  ? kTextDim
                                  : kError;
                          final statusText = d.isRecovered
                              ? 'Recuperata il ${DateFormat('dd/MM/yyyy').format(d.recoveryDate!)}'
                                  '${d.recoveredSubmodule != null ? ' · ${d.recoveredSubmodule} – ${submoduleName(d.recoveredSubmodule)}' : ''}'
                              : d.isTolerated
                                  ? 'Tollerata (entro 10%)'
                                  : 'Da recuperare';
                          final taskLabel = d.type == 'pratica'
                              ? _refService.taskLabelFor(typeInfo, d.lesson.taskId)
                              : null;
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: kSurface,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    d.type == 'pratica' ? 'P' : 'T',
                                    style: const TextStyle(
                                        color: kTextDim, fontSize: 9, fontWeight: FontWeight.bold),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  DateFormat('dd/MM/yyyy').format(d.lesson.date),
                                  style: const TextStyle(color: kTextDim, fontSize: 11),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '${d.lesson.submoduleCode}'
                                    '${taskLabel != null ? ' · $taskLabel' : ''}'
                                    ' · $statusText',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: color,
                                        fontSize: 11,
                                        fontWeight: d.needsRecovery ? FontWeight.w600 : FontWeight.normal),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                ],
              );
            }).toList(),
          ),
        );
      },
    );
  }

  // ── Grades tab ────────────────────────────────────────────────────────────
  Widget _buildGrades(dynamic typeInfo) {
    if (_attendees.isEmpty || typeInfo == null) {
      return const Center(child: Text('Nessun dato', style: TextStyle(color: kTextDim)));
    }
    final allMods = typeInfo.modules as List;
    final mods = _gradeFilters.modules.isEmpty
        ? allMods
        : allMods.where((m) => _gradeFilters.modules.contains(m.number)).toList();

    AttendeeGradeSummary? filteredSummary(AppUser a, dynamic m) {
      final grades = _gradeFilters.apply(
        _gradeService
            .getGradesForAttendee(_course.id, a.id)
            .where((g) => g.moduleNumber == m.number),
      );
      if (grades.isEmpty) return null;
      return AttendeeGradeSummary(
        attendeeId: a.id,
        moduleNumber: m.number as int,
        grades: grades,
        assessmentCount: m.assessmentCount as int,
      );
    }

    final visibleAttendees = _attendees.where((a) {
      if (!_gradeFilters.isActive) {
        return mods.any((m) {
          final s = _gradeService.getAttendeeSummary(_course.id, a.id)[m.number];
          return s != null && s.hasGrades;
        });
      }
      return mods.any((m) {
        final s = filteredSummary(a, m);
        return s != null && s.hasGrades;
      });
    }).toList();

    if (mods.isEmpty || (visibleAttendees.isEmpty && !_gradeFilters.isActive)) {
      return const Center(child: Text('Nessun voto inserito', style: TextStyle(color: kTextDim)));
    }

    return Column(children: [
      GradeFiltersBar(
        filters: _gradeFilters,
        modules: allMods,
        onChanged: () => setState(() {}),
      ),
      Expanded(
        child: visibleAttendees.isEmpty
            ? const Center(
                child: Text('Nessun voto corrisponde ai filtri',
                    style: TextStyle(color: kTextDim)))
            : Scrollbar(
                controller: _gradesHCtrl,
                thumbVisibility: true,
                child: SingleChildScrollView(
                controller: _gradesHCtrl,
                scrollDirection: Axis.horizontal,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Table(
                    border: TableBorder.all(color: kBorder, width: 0.5),
                    defaultColumnWidth: const FixedColumnWidth(70),
                    columnWidths: const {0: FixedColumnWidth(160)},
                    children: [
                      TableRow(
                        decoration: const BoxDecoration(color: kSurface),
                        children: [
                          _tCell('Frequentatore', bold: true),
                          ...mods.map((m) => Tooltip(
                                message: 'M${m.displayCode} - ${m.name}',
                                child: _tCell('M${m.displayCode}', bold: true),
                              )),
                          _tCell('Media', bold: true),
                        ],
                      ),
                      ...visibleAttendees.map((a) {
                        final summary =
                            _gradeService.getAttendeeSummary(_course.id, a.id);
                        final grad =
                            _gradeService.getGraduationScore(_course.id, a.id);
                        return TableRow(children: [
                          _tCell(a.fullName),
                          ...mods.map((m) {
                            final ms = _gradeFilters.isActive
                                ? filteredSummary(a, m)
                                : summary[m.number];
                            if (ms == null || !ms.hasGrades) return _tCell('—');
                            final avg = ms.weightedAverage;
                            return InkWell(
                              onTap: () => _moduleGradesDialog(a, m),
                              child: _tCell(avg.toStringAsFixed(1),
                                  color: avg >= 22.5 ? kAccent : kError),
                            );
                          }),
                          _tCell(
                            grad > 0 ? grad.toStringAsFixed(1) : '—',
                            color: grad >= 22.5
                                ? kAccent
                                : (grad > 0 ? kError : kTextDim),
                            bold: grad > 0,
                          ),
                        ]);
                      }),
                    ],
                  ),
                ),
              ),
              ),
      ),
    ]);
  }

  // Dettaglio voti del modulo (sola lettura): stessa vista del direttore.
  void _moduleGradesDialog(AppUser a, dynamic module) {
    final grades = _gradeService
        .getGradesForAttendee(_course.id, a.id)
        .where((g) => g.moduleNumber == module.number)
        .toList()
      ..sort((g1, g2) => g1.date.compareTo(g2.date));
    final summary = AttendeeGradeSummary(
        attendeeId: a.id,
        moduleNumber: module.number,
        grades: grades,
        assessmentCount: module.assessmentCount);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('M${module.displayCode} — ${a.fullName}',
                style: const TextStyle(color: kText, fontSize: 16, fontWeight: FontWeight.bold)),
            Text('${module.name}',
                style: const TextStyle(color: kTextDim, fontSize: 12)),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: grades.isEmpty
              ? const Text('Nessun voto', style: TextStyle(color: kTextDim))
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: grades.map((g) {
                    final isEsame = g.assessmentType == AssessmentType.esame;
                    final typeColor = isEsame ? kWarning : kPrimary;
                    final attemptLabel = summary.attemptLabel(g);
                    final recoveryNote = summary.recoveryNote(g);
                    final capNote = summary.recoveryCapNote(g);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(children: [
                        Container(
                          width: 92,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          decoration: BoxDecoration(
                            color: typeColor.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(summary.chipLabel(g),
                                maxLines: 1,
                                style: TextStyle(color: typeColor, fontSize: 10)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 44,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                g.score.toStringAsFixed(1),
                                style: TextStyle(
                                  color: g.isPassing ? kAccent : kError,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (recoveryNote != null)
                                Text(recoveryNote,
                                    style: TextStyle(
                                        color: recoveryNote == 'tentativo superato' ? kTextDim : kError,
                                        fontSize: 8)),
                              if (capNote != null)
                                Text(capNote,
                                    style: const TextStyle(color: kWarning, fontSize: 8)),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(DateFormat('dd/MM/yyyy').format(g.date),
                                  style: const TextStyle(color: kTextDim, fontSize: 11)),
                              if (attemptLabel != null)
                                Text(attemptLabel,
                                    style: const TextStyle(color: kTextDim, fontSize: 9)),
                              if (g.notes != null && g.notes!.isNotEmpty)
                                Text(g.notes!,
                                    style: const TextStyle(color: kTextDim, fontSize: 10),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                      ]),
                    );
                  }).toList(),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Chiudi', style: TextStyle(color: kTextDim)),
          ),
        ],
      ),
    );
  }

  void _showModuleDetail(BuildContext context, dynamic m, double doneT, double doneP,
      Map<String, int> confirmedSubT, Map<String, int> confirmedSubP) {
    final planT = (m.theoryHours as num).toDouble();
    final planP = (m.practicalHours as num).toDouble();
    final planTotal = planT + planP;
    final doneTotal = doneT + doneP;
    final subs = m.submodules as List;
    Widget row(String label, double done, double plan, Color color) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        SizedBox(width: 56, child: Text(label, style: const TextStyle(color: kTextDim, fontSize: 13))),
        Expanded(child: Text('${done.toInt()} / ${plan.toInt()} ore',
            style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.bold))),
        Text(plan > 0 ? '${(done / plan * 100).round()}%' : '—',
            style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.bold)),
      ]),
    );
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('M${m.displayCode}',
              style: const TextStyle(color: kPrimary, fontSize: 15, fontWeight: FontWeight.bold)),
          Text(m.name as String, style: const TextStyle(color: kTextDim, fontSize: 12)),
        ]),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              row('Totale', doneTotal, planTotal, kText),
              const Divider(color: kBorder, height: 16),
              row('Teoria', doneT, planT, kPrimary),
              if (planP > 0) row('Pratica', doneP, planP, kAccent),
              if (subs.isNotEmpty) ...[
                const Divider(color: kBorder, height: 16),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Per sottomodulo',
                      style: TextStyle(color: kTextDim, fontSize: 11)),
                ),
                const SizedBox(height: 4),
                ...subs.map((s) {
                  final sPlanT = (s.theoryHours as num).toDouble();
                  final sPlanP = (s.practicalHours as num).toDouble();
                  final rawST = (confirmedSubT[s.code as String] ?? 0).toDouble();
                  final rawSP = (confirmedSubP[s.code as String] ?? 0).toDouble();
                  final sDoneT = rawST > sPlanT ? sPlanT : rawST;
                  final sDoneP = rawSP > sPlanP ? sPlanP : rawSP;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${s.code}  ${s.name}',
                            style: const TextStyle(color: kText, fontSize: 11, fontWeight: FontWeight.w500)),
                        const SizedBox(height: 2),
                        Row(children: [
                          const SizedBox(width: 8),
                          const SizedBox(width: 12, child: Text('T', style: TextStyle(color: kTextDim, fontSize: 11))),
                          Text('${sDoneT.toInt()} / ${sPlanT.toInt()}h',
                              style: const TextStyle(color: kPrimary, fontSize: 11)),
                          const Spacer(),
                          Text(sPlanT > 0 ? '${(sDoneT / sPlanT * 100).round()}%' : '—',
                              style: const TextStyle(color: kPrimary, fontSize: 11)),
                        ]),
                        if (sPlanP > 0) Row(children: [
                          const SizedBox(width: 8),
                          const SizedBox(width: 12, child: Text('P', style: TextStyle(color: kTextDim, fontSize: 11))),
                          Text('${sDoneP.toInt()} / ${sPlanP.toInt()}h',
                              style: const TextStyle(color: kAccent, fontSize: 11)),
                          const Spacer(),
                          Text('${(sDoneP / sPlanP * 100).round()}%',
                              style: const TextStyle(color: kAccent, fontSize: 11)),
                        ]),
                      ],
                    ),
                  );
                }),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Chiudi', style: TextStyle(color: kPrimary)),
          ),
        ],
      ),
    );
  }

  Widget _tCell(String text, {bool bold = false, Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    child: Text(
      text,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color ?? kText,
        fontSize: 11,
        fontWeight: bold ? FontWeight.bold : FontWeight.normal,
      ),
    ),
  );
}
