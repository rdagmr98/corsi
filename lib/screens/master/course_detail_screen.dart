import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../models/course_models.dart';
import '../../models/grade_models.dart';
import '../../models/reference_models.dart';
import '../../models/schedule_models.dart';
import '../../models/user_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/attendance_service.dart';
import '../../services/course_service.dart';
import '../../services/grade_service.dart';
import '../../services/reference_service.dart';
import '../../services/schedule_service.dart';
import '../../services/user_service.dart';
import '../../theme.dart';
import '../../widgets/course_attendance_panels.dart';
import '../../widgets/grade_filters_bar.dart';
import '../director/lessons_log_tab.dart';
import 'certificates_tab.dart';
import 'courses_tab.dart';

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
  final Future<void> Function()? onOpenPlanner;
  const MasterCourseDetailScreen({
    super.key,
    required this.course,
    this.onOpenPlanner,
  });

  @override
  ConsumerState<MasterCourseDetailScreen> createState() => _State();
}

class _State extends ConsumerState<MasterCourseDetailScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _courseService = CourseService();
  final _scheduleService = ScheduleService();
  final _attendanceService = AttendanceService();
  final _gradeService = GradeService();
  final _refService = ReferenceService();
  final _userService = UserService();
  final _gradeFilters = GradeFilters();
  final _gradesHCtrl = ScrollController();

  late Course _course;
  late List<ScheduledLesson> _lessons;
  late List<AppUser> _directors;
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
    _course = _courseService.findById(widget.course.id) ?? widget.course;
    _lessons = _scheduleService.getLessonsForCourse(_course.id);
    final allUsers = _userService.getAllUsers();
    _directors = allUsers.where((u) => _course.directorIds.contains(u.id)).toList()
      ..sort((a, b) => a.cognome.compareTo(b.cognome));
    _attendees = allUsers.where((u) => _course.attendeeIds.contains(u.id)).toList()
      ..sort((a, b) => a.cognome.compareTo(b.cognome));
  }

  Future<void> _reload() async {
    await ref.read(authProvider).reloadDb();
    if (mounted) setState(_load);
  }

  Future<void> _openPlanner() async {
    if (widget.onOpenPlanner != null) {
      await widget.onOpenPlanner!();
      if (mounted) setState(_load);
      return;
    }
    await openCoursePlanner(
      context,
      ref.read(authProvider).currentUser?.id ?? '',
      _course,
    );
    if (mounted) await _reload();
  }

  Color _statusColor(CourseStatus s) => switch (s) {
    CourseStatus.planning => kWarning,
    CourseStatus.active => kAccent,
    CourseStatus.completed => kPrimary,
    CourseStatus.archived => kTextDim,
  };

  Widget _badge(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600),
    ),
  );

  Widget _buildHeader(CourseTypeInfo? typeInfo, List<ScheduledLesson> confirmedLessons) {
    final instrCount = instructorsIn(confirmedLessons);
    final metaLine = [
      if (typeInfo != null && typeInfo.name.isNotEmpty) typeInfo.name,
      '${_attendees.length} ${_attendees.length == 1 ? 'frequentatore' : 'frequentatori'}',
      '$instrCount ${instrCount == 1 ? 'istruttore' : 'istruttori'}',
      '${confirmedLessons.length} ${confirmedLessons.length == 1 ? 'lezione svolta' : 'lezioni svolte'}',
    ].join(' · ');

    final statusColor = _statusColor(_course.courseStatus);
    final badges = <Widget>[
      if (typeInfo != null) _badge(typeInfo.code, kPrimary),
      if (_course.extensionTypeId != null) _badge('+MIL', kWarning),
      _badge(_course.courseStatus.label, statusColor),
    ];

    final plannerBtn = FilledButton.icon(
      onPressed: _openPlanner,
      icon: const Icon(Icons.calendar_month, size: 17),
      label: const Text('Apri Planner'),
      style: FilledButton.styleFrom(
        backgroundColor: kPrimary,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      ),
    );

    return Container(
      decoration: const BoxDecoration(
        color: kSurface,
        border: Border(bottom: BorderSide(color: kBorder)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 760) {
            return Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              _course.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: kText,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          for (var i = 0; i < badges.length; i++) ...[
                            if (i > 0) const SizedBox(width: 4),
                            badges[i],
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        metaLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kTextDim, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                plannerBtn,
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Aggiorna dati',
                  icon: const Icon(Icons.refresh, color: kTextDim),
                  onPressed: _reload,
                ),
                IconButton(
                  tooltip: 'Chiudi',
                  icon: const Icon(Icons.close, color: kTextDim),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _course.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Aggiorna dati',
                    icon: const Icon(Icons.refresh, color: kTextDim),
                    onPressed: _reload,
                  ),
                  IconButton(
                    tooltip: 'Chiudi',
                    icon: const Icon(Icons.close, color: kTextDim),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              Text(
                metaLine,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: kTextDim, fontSize: 12),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  plannerBtn,
                  ...badges,
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final typeInfo = _refService.getEffectiveCourseType(_course.courseTypeId, _course.extensionTypeId, _course.mamlCombinationId);
    final confirmedLessons = _lessons.where((l) => l.confirmed && l.timeSlot > 0).toList();

    return Dialog(
      backgroundColor: kBg,
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        // Desktop 16:9: quasi tutta la finestra (tabella voti con molti moduli).
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width - 24,
          maxHeight: MediaQuery.of(context).size.height * 0.92,
        ),
        child: Column(children: [
          _buildHeader(typeInfo, confirmedLessons),
          Container(
            color: kSurface,
            child: TabBar(
              controller: _tabController,
              indicatorColor: kPrimary,
              labelColor: kPrimary,
              unselectedLabelColor: kTextDim,
              dividerColor: kBorder,
              tabs: const [
                Tab(text: 'Riepilogo'),
                Tab(text: 'Storico'),
                Tab(text: 'Presenze'),
                Tab(text: 'Voti'),
                Tab(text: 'Certificati'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _SummaryTab(
                  course: _course,
                  typeInfo: typeInfo,
                  allLessons: _lessons,
                  confirmedLessons: confirmedLessons,
                  directors: _directors,
                  attendees: _attendees,
                  attendanceService: _attendanceService,
                  statusColor: _statusColor(_course.courseStatus),
                  onOpenAttendance: () => _tabController.animateTo(2),
                  onSelectModule: (m, doneT, doneP, subT, subP) =>
                      _showModuleDetail(context, m, doneT, doneP, subT, subP),
                ),
                DirectorLessonsLogTab(
                  userId: ref.read(authProvider).currentUser?.id ?? '',
                  coursesOverride: [_course],
                  fixedCourseId: _course.id,
                ),
                _AttendanceTab(
                  course: _course,
                  attendees: _attendees,
                  lessons: _lessons,
                  typeInfo: typeInfo,
                  attendanceService: _attendanceService,
                  refService: _refService,
                ),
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
          width: wideDialogW(context, 420),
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
          width: wideDialogW(context, 360),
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
                  final nc = ScheduleService.normalizeSubCode(s.code as String);
                  final rawST = (confirmedSubT[nc] ?? 0).toDouble();
                  final rawSP = (confirmedSubP[nc] ?? 0).toDouble();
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

// ── Riepilogo a 2 colonne su desktop ────────────────────────────────────────

class _SummaryTab extends StatelessWidget {
  final Course course;
  final CourseTypeInfo? typeInfo;
  final List<ScheduledLesson> allLessons;
  final List<ScheduledLesson> confirmedLessons;
  final List<AppUser> directors;
  final List<AppUser> attendees;
  final AttendanceService attendanceService;
  final Color statusColor;
  final VoidCallback onOpenAttendance;
  final void Function(
    ModuleInfo mod,
    double doneT,
    double doneP,
    Map<String, int> confirmedSubT,
    Map<String, int> confirmedSubP,
  ) onSelectModule;

  const _SummaryTab({
    required this.course,
    required this.typeInfo,
    required this.allLessons,
    required this.confirmedLessons,
    required this.directors,
    required this.attendees,
    required this.attendanceService,
    required this.statusColor,
    required this.onOpenAttendance,
    required this.onSelectModule,
  });

  @override
  Widget build(BuildContext context) {
    final modules = typeInfo?.modules ?? const <ModuleInfo>[];
    final confirmedByMod = <int, int>{};
    final confirmedTByMod = <int, int>{};
    final confirmedPByMod = <int, int>{};
    final confirmedSubT = <String, int>{};
    final confirmedSubP = <String, int>{};

    for (final l in confirmedLessons) {
      confirmedByMod[l.moduleNumber] = (confirmedByMod[l.moduleNumber] ?? 0) + 1;
      final nc = ScheduleService.normalizeSubCode(l.submoduleCode);
      if (l.isTheory) {
        confirmedTByMod[l.moduleNumber] = (confirmedTByMod[l.moduleNumber] ?? 0) + 1;
        if (nc.isNotEmpty) confirmedSubT[nc] = (confirmedSubT[nc] ?? 0) + 1;
      } else {
        confirmedPByMod[l.moduleNumber] = (confirmedPByMod[l.moduleNumber] ?? 0) + 1;
        if (nc.isNotEmpty) confirmedSubP[nc] = (confirmedSubP[nc] ?? 0) + 1;
      }
    }

    final (totalDone, totalPlanned) = courseHours(modules, confirmedLessons);
    var totalDoneT = 0, totalPlannedT = 0;
    var totalDoneP = 0, totalPlannedP = 0;
    var completedMods = 0;
    final moduleCards = <_ModuleProgressData>[];

    for (final m in modules) {
      final rawDone = confirmedByMod[m.number] ?? 0;
      final rawDoneT = confirmedTByMod[m.number] ?? 0;
      final rawDoneP = confirmedPByMod[m.number] ?? 0;
      final total = m.totalHours;
      final done = total > 0 && rawDone > total ? total : rawDone;
      final doneT = m.theoryHours > 0 ? rawDoneT.clamp(0, m.theoryHours) : 0;
      final doneP = m.practicalHours > 0 ? rawDoneP.clamp(0, m.practicalHours) : 0;
      totalPlannedT += m.theoryHours;
      totalPlannedP += m.practicalHours;
      totalDoneT += doneT;
      totalDoneP += doneP;
      if (total > 0 && done >= total) completedMods++;
      moduleCards.add(_ModuleProgressData(
        module: m,
        done: done,
        total: total,
        doneT: doneT,
        doneP: doneP,
        pT: total > 0 ? doneT / total : 0.0,
        pP: total > 0 ? doneP / total : 0.0,
      ));
    }

    final overallPct = totalPlanned > 0 ? totalDone / totalPlanned : 0.0;
    final overallPT = totalPlanned > 0 ? totalDoneT / totalPlanned : 0.0;
    final overallPP = totalPlanned > 0 ? totalDoneP / totalPlanned : 0.0;

    final attendance = computeCourseAttendanceBreakdown(
      courseId: course.id,
      attendees: attendees,
      allLessons: allLessons,
      typeInfo: typeInfo,
      attendanceService: attendanceService,
    );
    final pendingByAttendee = {
      for (final s in attendance.toRecover) s.attendee.id: s.totalToRecover,
    };

    final leftCards = <Widget>[
      _buildStatusKpiCard(
        overallPct: overallPct,
        overallPT: overallPT,
        overallPP: overallPP,
        totalDone: totalDone,
        totalPlanned: totalPlanned,
        totalDoneT: totalDoneT,
        totalPlannedT: totalPlannedT,
        totalDoneP: totalDoneP,
        totalPlannedP: totalPlannedP,
        completedMods: completedMods,
        totalMods: modules.length,
        toRecoverCount: attendance.toRecover.length,
        totalPendingHours: attendance.totalPendingHours,
      ),
      const SizedBox(height: 12),
      _buildDirectorsCard(),
      const SizedBox(height: 12),
      _buildAttendeesCard(pendingByAttendee),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 920) {
          final leftWidth = (constraints.maxWidth * 0.34).clamp(360.0, 470.0);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: leftWidth,
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: leftCards,
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: _buildModulesPanel(
                    moduleCards: moduleCards,
                    completedMods: completedMods,
                    confirmedSubT: confirmedSubT,
                    confirmedSubP: confirmedSubP,
                    scrollable: true,
                  ),
                ),
              ],
            ),
          );
        }

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ...leftCards,
            const SizedBox(height: 14),
            _buildModulesPanel(
              moduleCards: moduleCards,
              completedMods: completedMods,
              confirmedSubT: confirmedSubT,
              confirmedSubP: confirmedSubP,
              scrollable: false,
            ),
          ],
        );
      },
    );
  }

  Widget _buildStatusKpiCard({
    required double overallPct,
    required double overallPT,
    required double overallPP,
    required int totalDone,
    required int totalPlanned,
    required int totalDoneT,
    required int totalPlannedT,
    required int totalDoneP,
    required int totalPlannedP,
    required int completedMods,
    required int totalMods,
    required int toRecoverCount,
    required int totalPendingHours,
  }) {
    final df = DateFormat('dd/MM/yyyy');
    final instrCount = instructorsIn(confirmedLessons);
    final hasPending = toRecoverCount > 0;
    final pctColor = overallPct >= 1 ? kAccent : kPrimary;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Completamento corso',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: kText,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${(overallPct * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                  color: pctColor,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          splitBar(overallPT, overallPP, height: 8),
          const SizedBox(height: 6),
          Text(
            '$totalDone / $totalPlanned ore confermate · $completedMods/$totalMods moduli completati',
            style: const TextStyle(color: kTextDim, fontSize: 11),
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _kpiTile(
                    icon: Icons.menu_book_outlined,
                    label: 'Teoria',
                    value: '$totalDoneT/$totalPlannedT h',
                    accent: kPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _kpiTile(
                    icon: Icons.handyman_outlined,
                    label: 'Pratica',
                    value: '$totalDoneP/$totalPlannedP h',
                    accent: kAccent,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _kpiTile(
                    icon: Icons.school_outlined,
                    label: 'Istruttori impiegati',
                    value: '$instrCount',
                    accent: kPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _kpiTile(
                    icon: hasPending
                        ? Icons.warning_amber_rounded
                        : Icons.check_circle_outline,
                    label: hasPending ? 'Da recuperare' : 'Presenze',
                    value: hasPending
                        ? '$toRecoverCount freq. (${totalPendingHours}h)'
                        : 'Tutti in regola',
                    accent: hasPending ? kError : kAccent,
                    onTap: onOpenAttendance,
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: kBorder, height: 22),
          _metaRow('Stato', course.courseStatus.label, valueColor: statusColor),
          _metaRow(
            'Data inizio',
            course.startDate != null ? df.format(course.startDate!) : 'Da definire',
          ),
          if (course.endDate != null)
            _metaRow('Fine pianificata', df.format(course.endDate!)),
          if (course.durationWeeks != null)
            _metaRow('Durata', '${course.durationWeeks} settimane'),
          if (course.delayWeeks != null && course.delayWeeks! > 0)
            _metaRow(
              'Ritardo',
              '${course.delayWeeks} ${course.delayWeeks == 1 ? 'settimana' : 'settimane'}',
              valueColor: kWarning,
            ),
          if (course.resolvedDefaultAula != null)
            _metaRow('Aula predefinita', 'Aula ${course.resolvedDefaultAula}'),
          if (course.extensionTypeId != null)
            _metaRow(
              'Estensione',
              course.extensionTypeId!.toUpperCase(),
              valueColor: kWarning,
            ),
        ],
      ),
    );
  }

  Widget _kpiTile({
    required IconData icon,
    required String label,
    required String value,
    required Color accent,
    VoidCallback? onTap,
  }) {
    final inner = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: onTap != null ? accent.withValues(alpha: 0.35) : kBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(icon, color: accent, size: 14),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kTextDim, fontSize: 10.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: accent,
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return inner;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: inner),
    );
  }

  Widget _metaRow(String label, String value, {Color? valueColor}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2.5),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: kTextDim, fontSize: 11.5),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: valueColor ?? kText,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildDirectorsCard() {
    final title =
        directors.length > 1 ? 'Direttori del corso' : 'Direttore del corso';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.manage_accounts_outlined,
                  color: kPrimary, size: 17),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: kText,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (directors.isEmpty)
            const Text(
              'Nessun direttore assegnato',
              style: TextStyle(color: kTextDim, fontSize: 12),
            )
          else
            for (var i = 0; i < directors.length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              _personRow(directors[i], accent: kPrimary),
            ],
        ],
      ),
    );
  }

  Widget _buildAttendeesCard(Map<String, int> pendingByAttendee) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.people_outline, color: kPrimary, size: 17),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Frequentatori (${attendees.length})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: kText,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (attendees.isNotEmpty)
                TextButton(
                  onPressed: onOpenAttendance,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Presenze', style: TextStyle(fontSize: 11.5)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (attendees.isEmpty)
            const Text(
              'Nessun frequentatore iscritto',
              style: TextStyle(color: kTextDim, fontSize: 12),
            )
          else
            for (var i = 0; i < attendees.length; i++) ...[
              if (i > 0) const Divider(color: kBorder, height: 10),
              _attendeeRow(attendees[i], pendingByAttendee[attendees[i].id] ?? 0),
            ],
        ],
      ),
    );
  }

  Widget _personRow(AppUser u, {required Color accent}) => Row(
    children: [
      Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.16),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Text(
          u.cognome.isNotEmpty ? u.cognome[0].toUpperCase() : '?',
          style: TextStyle(
            color: accent,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          u.fullName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: kText, fontSize: 12.5),
        ),
      ),
    ],
  );

  Widget _attendeeRow(AppUser u, int pendingHours) {
    final warn = pendingHours > 0;
    final accent = warn ? kError : kAccent;
    return Row(
      children: [
        Expanded(child: _personRow(u, accent: warn ? kError : kPrimary)),
        if (confirmedLessons.isNotEmpty || warn) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              warn ? '${pendingHours}h da rec.' : 'In regola',
              style: TextStyle(
                color: accent,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildModulesPanel({
    required List<_ModuleProgressData> moduleCards,
    required int completedMods,
    required Map<String, int> confirmedSubT,
    required Map<String, int> confirmedSubP,
    required bool scrollable,
  }) {
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Wrap(
        spacing: 14,
        runSpacing: 6,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Avanzamento per modulo ($completedMods/${moduleCards.length})',
                style: const TextStyle(
                  color: kText,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Text(
                'Clicca un modulo per il dettaglio dei sottomoduli',
                style: TextStyle(color: kTextDim, fontSize: 11),
              ),
            ],
          ),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _legendItem(kPrimary, 'Teoria'),
              _legendItem(kAccent, 'Pratica'),
              _legendItem(kSurface, 'Residuo', border: kBorder),
            ],
          ),
        ],
      ),
    );

    Widget buildGrid(double width) {
      if (moduleCards.isEmpty) {
        return const Padding(
          padding: EdgeInsets.all(24),
          child: Center(
            child: Text(
              'Nessun modulo definito per questo tipo corso',
              style: TextStyle(color: kTextDim, fontSize: 13),
            ),
          ),
        );
      }
      final cols = width >= 980 ? 3 : (width >= 540 ? 2 : 1);
      final rows = <Widget>[];
      for (var i = 0; i < moduleCards.length; i += cols) {
        if (rows.isNotEmpty) rows.add(const SizedBox(height: 10));
        rows.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var c = 0; c < cols; c++) ...[
                if (c > 0) const SizedBox(width: 10),
                Expanded(
                  child: i + c < moduleCards.length
                      ? _moduleTile(
                          moduleCards[i + c],
                          confirmedSubT,
                          confirmedSubP,
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rows,
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: scrollable ? MainAxisSize.max : MainAxisSize.min,
        children: [
          header,
          const Divider(height: 1, color: kBorder),
          if (scrollable)
            Expanded(
              child: LayoutBuilder(
                builder: (_, c) => SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: buildGrid(c.maxWidth - 28),
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (_, c) => Padding(
                padding: const EdgeInsets.all(14),
                child: buildGrid(c.maxWidth - 28),
              ),
            ),
        ],
      ),
    );
  }

  Widget _legendItem(Color color, String label, {Color? border}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
          border: border != null ? Border.all(color: border) : null,
        ),
      ),
      const SizedBox(width: 5),
      Text(label, style: const TextStyle(color: kTextDim, fontSize: 11)),
    ],
  );

  Widget _moduleTile(
    _ModuleProgressData data,
    Map<String, int> confirmedSubT,
    Map<String, int> confirmedSubP,
  ) {
    final m = data.module;
    final col = moduleColor(m.number);
    final completed = data.total > 0 && data.done >= data.total;
    final pct = data.total > 0 ? (data.done / data.total * 100).round() : 0;

    return Material(
      color: kCard,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onSelectModule(
          m,
          data.doneT.toDouble(),
          data.doneP.toDouble(),
          confirmedSubT,
          confirmedSubP,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: completed ? kAccent.withValues(alpha: 0.45) : kBorder,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: col.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      'M${m.displayCode}',
                      softWrap: false,
                      maxLines: 1,
                      style: TextStyle(
                        color: col,
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      m.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (completed)
                    const Icon(Icons.check_circle, color: kAccent, size: 15)
                  else
                    Text(
                      '$pct%',
                      style: const TextStyle(
                        color: kTextDim,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              splitBar(data.pT, data.pP, height: 6),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        style: const TextStyle(fontSize: 10.5, color: kTextDim),
                        children: [
                          if (m.theoryHours > 0) ...[
                            const TextSpan(
                              text: 'T ',
                              style: TextStyle(
                                color: kPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            TextSpan(text: '${data.doneT}/${m.theoryHours}h'),
                          ],
                          if (m.theoryHours > 0 && m.practicalHours > 0)
                            const TextSpan(text: ' · '),
                          if (m.practicalHours > 0) ...[
                            const TextSpan(
                              text: 'P ',
                              style: TextStyle(
                                color: kAccent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            TextSpan(text: '${data.doneP}/${m.practicalHours}h'),
                          ],
                          if (m.theoryHours == 0 && m.practicalHours == 0)
                            const TextSpan(text: '—'),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${data.done}/${data.total} h',
                    style: TextStyle(
                      color: completed ? kAccent : kText,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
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

class _ModuleProgressData {
  final ModuleInfo module;
  final int done;
  final int total;
  final int doneT;
  final int doneP;
  final double pT;
  final double pP;

  const _ModuleProgressData({
    required this.module,
    required this.done,
    required this.total,
    required this.doneT,
    required this.doneP,
    required this.pT,
    required this.pP,
  });
}

// ── Presenze TM a 2 pannelli («Da recuperare» a sinistra, «In regola» a destra)

class _AttendanceTab extends StatelessWidget {
  final Course course;
  final List<AppUser> attendees;
  final List<ScheduledLesson> lessons;
  final CourseTypeInfo? typeInfo;
  final AttendanceService attendanceService;
  final ReferenceService refService;

  const _AttendanceTab({
    required this.course,
    required this.attendees,
    required this.lessons,
    required this.typeInfo,
    required this.attendanceService,
    required this.refService,
  });

  @override
  Widget build(BuildContext context) => CourseAttendancePanels(
    course: course,
    attendees: attendees,
    allLessons: lessons,
    typeInfo: typeInfo,
    attendanceService: attendanceService,
    refService: refService,
    toRecoverFirst: true,
  );
}
