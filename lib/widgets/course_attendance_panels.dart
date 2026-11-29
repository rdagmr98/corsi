import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../models/course_models.dart';
import '../models/reference_models.dart';
import '../models/schedule_models.dart';
import '../models/user_models.dart';
import '../services/attendance_service.dart';
import '../services/reference_service.dart';
import '../services/schedule_service.dart';
import '../theme.dart';

/// Riepilogo precomputato delle presenze e dei recuperi di un frequentatore.
class StudentAttendanceSummary {
  final AppUser attendee;
  final Map<int, Map<String, int>> modStats;
  final int totalAbsent;
  final int totalUnrecovered;
  final int totalPlannedHours;
  final int totalToRecover;
  final int totalToRecoverT;
  final int totalToRecoverP;
  final List<({ModuleInfo mod, int total, int theory, int practical})>
      modulesToRecover;

  const StudentAttendanceSummary({
    required this.attendee,
    required this.modStats,
    required this.totalAbsent,
    required this.totalUnrecovered,
    required this.totalPlannedHours,
    required this.totalToRecover,
    required this.totalToRecoverT,
    required this.totalToRecoverP,
    required this.modulesToRecover,
  });
}

/// Risultato aggregato delle presenze di un corso suddiviso fra chi ha recuperi
/// pendenti (ordinati per ore mancanti) e chi è in regola.
class CourseAttendanceBreakdown {
  final List<StudentAttendanceSummary> toRecover;
  final List<StudentAttendanceSummary> regular;
  final int totalPendingHours;

  const CourseAttendanceBreakdown({
    required this.toRecover,
    required this.regular,
    required this.totalPendingHours,
  });
}

/// Calcola il riepilogo presenze per ciascun frequentatore del corso e lo
/// suddivide in «Da recuperare» (ore mancanti decrescenti) e «In regola».
CourseAttendanceBreakdown computeCourseAttendanceBreakdown({
  required String courseId,
  required List<AppUser> attendees,
  required List<ScheduledLesson> allLessons,
  required CourseTypeInfo? typeInfo,
  AttendanceService? attendanceService,
}) {
  final att = attendanceService ?? AttendanceService();
  final totalPlannedHours =
      typeInfo?.modules.fold<int>(0, (s, m) => s + m.totalHours) ?? 0;

  final summaries = attendees.map((a) {
    final modStats = att.computePerModuleStats(
      courseId,
      a.id,
      allLessons,
      modules: typeInfo?.modules,
    );
    final totalAbsent =
        modStats.values.fold<int>(0, (s, m) => s + (m['absent'] ?? 0));
    final totalUnrecovered =
        modStats.values.fold<int>(0, (s, m) => s + (m['unrecovered'] ?? 0));
    final totalToRecover =
        modStats.values.fold<int>(0, (s, m) => s + (m['toRecover'] ?? 0));
    final totalToRecoverT =
        modStats.values.fold<int>(0, (s, m) => s + (m['toRecoverT'] ?? 0));
    final totalToRecoverP =
        modStats.values.fold<int>(0, (s, m) => s + (m['toRecoverP'] ?? 0));
    final modulesToRecover = typeInfo == null
        ? <({ModuleInfo mod, int total, int theory, int practical})>[]
        : typeInfo.modules
            .where((m) => (modStats[m.number]?['toRecover'] ?? 0) > 0)
            .map((m) => (
                  mod: m,
                  total: modStats[m.number]?['toRecover'] ?? 0,
                  theory: modStats[m.number]?['toRecoverT'] ?? 0,
                  practical: modStats[m.number]?['toRecoverP'] ?? 0,
                ))
            .toList();
    return StudentAttendanceSummary(
      attendee: a,
      modStats: modStats,
      totalAbsent: totalAbsent,
      totalUnrecovered: totalUnrecovered,
      totalPlannedHours: totalPlannedHours,
      totalToRecover: totalToRecover,
      totalToRecoverT: totalToRecoverT,
      totalToRecoverP: totalToRecoverP,
      modulesToRecover: modulesToRecover,
    );
  }).toList();

  final regular = summaries.where((s) => s.totalToRecover == 0).toList()
    ..sort((a, b) {
      final cmp = b.totalUnrecovered.compareTo(a.totalUnrecovered);
      return cmp != 0 ? cmp : a.attendee.cognome.compareTo(b.attendee.cognome);
    });

  final toRecover = summaries.where((s) => s.totalToRecover > 0).toList()
    ..sort((a, b) {
      final cmp = b.totalToRecover.compareTo(a.totalToRecover);
      return cmp != 0 ? cmp : a.attendee.cognome.compareTo(b.attendee.cognome);
    });

  final totalPendingHours =
      toRecover.fold<int>(0, (s, item) => s + item.totalToRecover);

  return CourseAttendanceBreakdown(
    toRecover: toRecover,
    regular: regular,
    totalPendingHours: totalPendingHours,
  );
}

/// Vista presenze a due pannelli («Da recuperare» / «In regola») su desktop
/// e impilata in verticale su schermi stretti, condivisa fra Direttore e TM.
class CourseAttendancePanels extends StatelessWidget {
  final Course course;
  final List<AppUser> attendees;
  final List<ScheduledLesson> allLessons;
  final CourseTypeInfo? typeInfo;
  final AttendanceService? attendanceService;
  final ReferenceService? refService;

  /// Se `true`, su desktop mostra «Da recuperare» a sinistra e «In regola» a destra.
  final bool toRecoverFirst;
  final EdgeInsets desktopPadding;

  /// Azioni opzionali del Direttore (se omesse, la vista è in sola lettura).
  final void Function(AppUser attendee)? onExpel;
  final void Function(AppUser attendee, ModuleInfo mod)? onAddRecovery;
  final void Function(AppUser attendee, ModuleInfo mod)? onShowRecoveries;

  const CourseAttendancePanels({
    super.key,
    required this.course,
    required this.attendees,
    required this.allLessons,
    required this.typeInfo,
    this.attendanceService,
    this.refService,
    this.toRecoverFirst = true,
    this.desktopPadding = const EdgeInsets.fromLTRB(20, 12, 20, 16),
    this.onExpel,
    this.onAddRecovery,
    this.onShowRecoveries,
  });

  @override
  Widget build(BuildContext context) {
    if (attendees.isEmpty) {
      return const Center(
        child: Text('Nessun frequentatore', style: TextStyle(color: kTextDim)),
      );
    }

    final att = attendanceService ?? AttendanceService();
    final ref = refService ?? ReferenceService();
    final breakdown = computeCourseAttendanceBreakdown(
      courseId: course.id,
      attendees: attendees,
      allLessons: allLessons,
      typeInfo: typeInfo,
      attendanceService: att,
    );
    final toRecover = breakdown.toRecover;
    final regular = breakdown.regular;
    final totalPendingHours = breakdown.totalPendingHours;

    final toRecoverSubtitle = toRecover.isEmpty
        ? 'Tutti i frequentatori sono in regola'
        : onAddRecovery != null
            ? '${totalPendingHours}h totali da recuperare · clicca un modulo per registrare il recupero'
            : '${totalPendingHours}h totali da recuperare · ordinati per ore mancanti';

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          final regularPanel = _buildAttendancePanel(
            title: 'In regola (${regular.length})',
            subtitle: 'Nessun recupero obbligatorio pendente',
            color: kAccent,
            icon: Icons.check_circle_outline,
            emptyText: 'Nessun frequentatore in regola',
            items: regular,
            att: att,
            ref: ref,
          );
          final toRecoverPanel = _buildAttendancePanel(
            title: 'Da recuperare (${toRecover.length})',
            subtitle: toRecoverSubtitle,
            color: toRecover.isEmpty ? kAccent : kError,
            icon: toRecover.isEmpty
                ? Icons.verified_outlined
                : Icons.warning_amber_rounded,
            emptyText: 'Nessun recupero pendente',
            items: toRecover,
            att: att,
            ref: ref,
          );
          return Padding(
            padding: desktopPadding,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: toRecoverFirst ? toRecoverPanel : regularPanel),
                const SizedBox(width: 16),
                Expanded(child: toRecoverFirst ? regularPanel : toRecoverPanel),
              ],
            ),
          );
        }

        // Fallback verticale su finestre strette: prima chi ha recuperi pendenti.
        return ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          children: [
            _buildPanelHeader(
              title: 'Da recuperare (${toRecover.length})',
              subtitle: toRecover.isEmpty
                  ? 'Tutti i frequentatori sono in regola'
                  : '${totalPendingHours}h totali da recuperare',
              color: toRecover.isEmpty ? kAccent : kError,
              icon: toRecover.isEmpty
                  ? Icons.verified_outlined
                  : Icons.warning_amber_rounded,
            ),
            const SizedBox(height: 8),
            if (toRecover.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Nessun recupero pendente',
                  style: TextStyle(color: kTextDim, fontSize: 13),
                ),
              )
            else
              ...toRecover.map((s) => _buildStudentCard(s, att, ref)),
            const SizedBox(height: 16),
            _buildPanelHeader(
              title: 'In regola (${regular.length})',
              subtitle: 'Nessun recupero obbligatorio pendente',
              color: kAccent,
              icon: Icons.check_circle_outline,
            ),
            const SizedBox(height: 8),
            if (regular.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Nessun frequentatore in regola',
                  style: TextStyle(color: kTextDim, fontSize: 13),
                ),
              )
            else
              ...regular.map((s) => _buildStudentCard(s, att, ref)),
          ],
        );
      },
    );
  }

  Widget _buildAttendancePanel({
    required String title,
    required String subtitle,
    required Color color,
    required IconData icon,
    required String emptyText,
    required List<StudentAttendanceSummary> items,
    required AttendanceService att,
    required ReferenceService ref,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: _buildPanelHeader(
              title: title,
              subtitle: subtitle,
              color: color,
              icon: icon,
            ),
          ),
          const Divider(height: 1, color: kBorder),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        emptyText,
                        style: const TextStyle(color: kTextDim, fontSize: 13),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(10),
                    itemCount: items.length,
                    itemBuilder: (_, i) => _buildStudentCard(items[i], att, ref),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildPanelHeader({
    required String title,
    required String subtitle,
    required Color color,
    required IconData icon,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              Text(
                subtitle,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: kTextDim, fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStudentCard(
    StudentAttendanceSummary summary,
    AttendanceService att,
    ReferenceService ref,
  ) {
    final a = summary.attendee;
    final modStats = summary.modStats;
    final totalAbsent = summary.totalAbsent;
    final totalUnrecovered = summary.totalUnrecovered;
    final totalPlannedHours = summary.totalPlannedHours;
    final totalToRecover = summary.totalToRecover;
    final totalToRecoverT = summary.totalToRecoverT;
    final totalToRecoverP = summary.totalToRecoverP;
    final presPct = totalPlannedHours > 0
        ? ((totalPlannedHours - totalAbsent) / totalPlannedHours * 100)
            .toStringAsFixed(0)
        : '100';
    final absPct = totalPlannedHours > 0
        ? (totalAbsent / totalPlannedHours * 100).toStringAsFixed(0)
        : '0';
    final anyWarning = totalToRecover > 0;

    return Card(
      color: kCard,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: anyWarning ? kError.withValues(alpha: 0.35) : kBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            leading: CircleAvatar(
              backgroundColor: anyWarning
                  ? kError.withValues(alpha: 0.15)
                  : kPrimary.withValues(alpha: 0.15),
              child: Text(
                a.cognome.isNotEmpty ? a.cognome[0].toUpperCase() : '?',
                style: TextStyle(
                  color: anyWarning ? kError : kPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            title: Text(
              a.fullName,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: kText,
                fontWeight: FontWeight.w500,
                fontSize: 14,
              ),
            ),
            subtitle: Text(
              'Pres. $presPct% · Ass. $absPct% — $totalAbsent ore ass. · $totalUnrecovered non rec. su $totalPlannedHours ore prev.'
              '${totalToRecover > 0 ? '\nDa recuperare: ${totalToRecover}h'
                  '${totalToRecoverP > 0 ? ' · ${totalToRecoverP}h pratica (100%)' : ''}'
                  '${totalToRecoverT > 0 ? ' · ${totalToRecoverT}h teoria (oltre 10%)' : ''}' : ''}',
              style: TextStyle(
                color: anyWarning ? kError : kTextDim,
                fontSize: 12,
              ),
            ),
            trailing: onExpel != null
                ? IconButton(
                    icon: const Icon(
                      Icons.person_remove_outlined,
                      color: kError,
                      size: 18,
                    ),
                    tooltip: 'Espelli dal corso',
                    onPressed: () => onExpel!(a),
                  )
                : null,
            children: typeInfo == null
                ? const []
                : typeInfo!.modules
                    .where((mod) =>
                        modStats.containsKey(mod.number) &&
                        (modStats[mod.number]!['total'] ?? 0) > 0)
                    .map((mod) => _buildModuleRow(
                        a, mod, modStats[mod.number]!, att, ref))
                    .toList(),
          ),
          if (summary.modulesToRecover.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: summary.modulesToRecover.map((item) {
                  final parts = <String>[];
                  if (item.practical > 0) parts.add('${item.practical}h P');
                  if (item.theory > 0) parts.add('${item.theory}h T');
                  final labelText =
                      'M${item.mod.displayCode}: ${parts.join(' + ')}';
                  if (onAddRecovery != null) {
                    return ActionChip(
                      avatar: const Icon(
                        Icons.add_circle_outline,
                        size: 15,
                        color: kError,
                      ),
                      label: Text(
                        labelText,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kText,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      tooltip: 'Registra recupero per M${item.mod.displayCode}',
                      backgroundColor: kError.withValues(alpha: 0.10),
                      side: BorderSide(color: kError.withValues(alpha: 0.35)),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => onAddRecovery!(a, item.mod),
                    );
                  }
                  return Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: kError.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kError.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      labelText,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildModuleRow(
    AppUser a,
    ModuleInfo mod,
    Map<String, int> stats,
    AttendanceService att,
    ReferenceService ref,
  ) {
    final absent = stats['absent'] ?? 0;
    final recovered = stats['recovered'] ?? 0;
    final unrecovered = stats['unrecovered'] ?? 0;
    final toRecover = stats['toRecover'] ?? 0;
    final toRecoverT = stats['toRecoverT'] ?? 0;
    final toRecoverP = stats['toRecoverP'] ?? 0;
    final warn = toRecover > 0;
    final modPlan = mod.totalHours;
    final presPct = modPlan > 0
        ? ((modPlan - absent) / modPlan * 100).toStringAsFixed(0)
        : '100';
    final absPct =
        modPlan > 0 ? (absent / modPlan * 100).toStringAsFixed(0) : '0';

    final details = absent > 0
        ? att.absenceDetailsForModule(
            course.id,
            a.id,
            allLessons,
            mod.number,
            modules: [mod],
          )
        : const <AbsenceDetail>[];

    String submoduleName(String? code) {
      if (code == null) return '';
      final nc = ScheduleService.normalizeSubCode(code);
      for (final s in mod.submodules) {
        if (ScheduleService.normalizeSubCode(s.code) == nc) return s.name;
      }
      return code;
    }

    final showTrailing =
        (onAddRecovery != null && absent > 0) ||
        (onShowRecoveries != null && recovered > 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          dense: true,
          contentPadding: const EdgeInsets.fromLTRB(24, 0, 8, 0),
          leading: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: (warn ? kError : kPrimary).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              'M${mod.displayCode}',
              style: TextStyle(
                color: warn ? kError : kPrimary,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          title: Text(
            mod.name,
            style: const TextStyle(color: kText, fontSize: 12),
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: warn
              ? Text(
                  [
                    'Ass. $absPct% · $unrecovered non rec.',
                    'Da recuperare: ${toRecover}h',
                    if (toRecoverP > 0) 'P: ${toRecoverP}h (100%)',
                    if (toRecoverT > 0) 'T: ${toRecoverT}h (oltre 10%)',
                  ].join(' — '),
                  style: const TextStyle(color: kError, fontSize: 11),
                )
              : Text(
                  absent == 0
                      ? 'Pres. 100% · Ass. 0% — nessuna assenza su $modPlan ore prev.'
                      : 'Pres. $presPct% · Ass. $absPct% — $absent ass. · $recovered rec. · $unrecovered non rec. / $modPlan ore prev.',
                  style: const TextStyle(color: kTextDim, fontSize: 11),
                ),
          trailing: showTrailing
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (onAddRecovery != null && absent > 0)
                      IconButton(
                        icon: const Icon(
                          Icons.add_circle_outline,
                          color: kAccent,
                          size: 20,
                        ),
                        tooltip: 'Aggiungi recupero',
                        onPressed: () => onAddRecovery!(a, mod),
                      ),
                    if (onShowRecoveries != null && recovered > 0)
                      IconButton(
                        icon: const Icon(
                          Icons.history,
                          color: kTextDim,
                          size: 20,
                        ),
                        tooltip: 'Vedi recuperi',
                        onPressed: () => onShowRecoveries!(a, mod),
                      ),
                  ],
                )
              : null,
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
                    ? ref.taskLabelFor(typeInfo, d.lesson.taskId)
                    : null;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: kSurface,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          d.type == 'pratica' ? 'P' : 'T',
                          style: const TextStyle(
                            color: kTextDim,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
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
                            fontWeight: d.needsRecovery
                                ? FontWeight.w600
                                : FontWeight.normal,
                          ),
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
  }
}
