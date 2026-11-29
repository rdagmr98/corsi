import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/course_models.dart';
import '../../models/grade_models.dart';
import '../../models/reference_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/course_service.dart';
import '../../services/grade_service.dart';
import '../../services/reference_service.dart';
import '../../theme.dart';

class AttendeeGradesScreen extends ConsumerStatefulWidget {
  final String userId;
  final String courseId;
  const AttendeeGradesScreen({super.key, required this.userId, required this.courseId});

  @override
  ConsumerState<AttendeeGradesScreen> createState() => _AttendeeGradesScreenState();
}

class _AttendeeGradesScreenState extends ConsumerState<AttendeeGradesScreen> {
  final _courseService = CourseService();
  final _gradeService = GradeService();
  final _refService = ReferenceService();

  List<Course> _courses = [];
  Course? _selected;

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

    final typeInfo = _refService.getEffectiveCourseType(course.courseTypeId, course.extensionTypeId, course.mamlCombinationId);
    final summary = _gradeService.getAttendeeSummary(course.id, widget.userId);

    final gradScore = _gradeService.getGraduationScore(course.id, widget.userId);
    final hasAnyGrade = summary.values.any((s) => s.hasGrades);
    final globalAvg = hasAnyGrade ? gradScore : null;

    // Provisional ranking
    final ranking = _gradeService.getCourseRanking(course.id, course.attendeeIds);
    final myRank = ranking.firstWhere(
        (r) => r.attendeeId == widget.userId,
        orElse: () => (attendeeId: widget.userId, score: 0, rank: 0));
    final rankPos = hasAnyGrade ? myRank.rank : null;

    final allModules = typeInfo?.modules ?? const <ModuleInfo>[];
    final gradedModules = <ModuleInfo>[];
    final pendingModules = <ModuleInfo>[];
    for (final m in allModules) {
      final s = summary[m.number];
      if (s != null && s.hasGrades) {
        gradedModules.add(m);
      } else {
        pendingModules.add(m);
      }
    }

    return RefreshIndicator(
      onRefresh: _reload,
      color: kWarning,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (globalAvg != null)
                    Card(
                      color: kCard,
                      margin: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: (globalAvg >= 22.5 ? kAccent : kError)
                              .withValues(alpha: 0.35),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Flexible(
                                  child: Text(
                                    globalAvg > 0
                                        ? globalAvg.toStringAsFixed(3)
                                        : '—',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color:
                                          globalAvg >= 22.5 ? kAccent : kError,
                                      fontSize: 34,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                if (globalAvg > 0)
                                  const Text(' /30',
                                      style: TextStyle(
                                          color: kTextDim, fontSize: 16)),
                              ],
                            ),
                            const SizedBox(height: 2),
                            const Text('Media ponderata graduatoria',
                                textAlign: TextAlign.center,
                                style:
                                    TextStyle(color: kTextDim, fontSize: 11)),
                            if (allModules.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                '${gradedModules.length} di ${allModules.length} moduli valutati',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: kTextDim, fontSize: 11),
                              ),
                            ],
                            if (rankPos != null && rankPos > 0) ...[
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.leaderboard,
                                      color: kWarning, size: 14),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      'Posizione provvisoria: $rankPos° / ${course.attendeeIds.length}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: kWarning,
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 20),
                      decoration: BoxDecoration(
                        color: kSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: kBorder),
                      ),
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.school_outlined,
                              color: kTextDim, size: 28),
                          SizedBox(height: 8),
                          Text(
                            'Nessuna valutazione registrata',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: kText,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'I voti dei moduli compariranno qui non appena inseriti.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: kTextDim, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (gradedModules.isNotEmpty) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              sliver: SliverToBoxAdapter(
                child: Text(
                  'Moduli valutati (${gradedModules.length})',
                  style: const TextStyle(
                    color: kTextDim,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (_, i) {
                    final module = gradedModules[i];
                    return _gradedModuleCard(module, summary[module.number]!);
                  },
                  childCount: gradedModules.length,
                ),
              ),
            ),
          ],
          if (pendingModules.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              sliver: SliverToBoxAdapter(
                child: Card(
                  color: kCard,
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: kBorder),
                  ),
                  child: ExpansionTile(
                    initiallyExpanded: false,
                    shape: const Border(),
                    collapsedShape: const Border(),
                    iconColor: kTextDim,
                    collapsedIconColor: kTextDim,
                    tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                    childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                    leading: const Icon(Icons.hourglass_empty_rounded,
                        color: kTextDim, size: 18),
                    title: Text(
                      'In attesa di valutazione (${pendingModules.length})',
                      style: const TextStyle(
                        color: kText,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    children: [
                      for (var i = 0; i < pendingModules.length; i++) ...[
                        if (i > 0) const Divider(height: 1, color: kBorder),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: kSurface,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: kBorder),
                                ),
                                child: Text(
                                  'M${pendingModules[i].displayCode}',
                                  style: const TextStyle(
                                    color: kTextDim,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  pendingModules[i].name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: kTextDim, fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            )
          else
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
        ],
      ),
    );
  }

  Widget _gradedModuleCard(ModuleInfo module, AttendeeGradeSummary s) {
    final avgLabel =
        s.weightedAverage > 0 ? s.weightedAverage.toStringAsFixed(1) : '—';
    return Card(
      color: kCard,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: kBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: kPrimary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text('M${module.displayCode}',
                      style: const TextStyle(
                          color: kPrimary,
                          fontSize: 11,
                          fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    module.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: kText,
                        fontSize: 13,
                        fontWeight: FontWeight.w500),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  avgLabel,
                  style: TextStyle(
                    color: s.isPassing ? kAccent : kError,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ...s.grades.map((g) {
              final attemptLabel = s.attemptLabel(g);
              final recoveryNote = s.recoveryNote(g);
              final capNote = s.recoveryCapNote(g);
              final chipColor =
                  g.assessmentType == AssessmentType.esame ? kWarning : kPrimary;
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: chipColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        s.chipLabel(g),
                        style: TextStyle(color: chipColor, fontSize: 10),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(DateFormat('dd/MM/yyyy').format(g.date),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: kTextDim, fontSize: 11)),
                          if (attemptLabel != null)
                            Text(attemptLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: kTextDim, fontSize: 9)),
                          if (g.notes != null && g.notes!.isNotEmpty)
                            Text(g.notes!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: kTextDim, fontSize: 10)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          g.score.toStringAsFixed(1),
                          style: TextStyle(
                            color: g.isPassing ? kAccent : kError,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (recoveryNote != null)
                          Text(recoveryNote,
                              style: TextStyle(
                                  color: recoveryNote == 'tentativo superato'
                                      ? kTextDim
                                      : kError,
                                  fontSize: 9)),
                        if (capNote != null)
                          Text(capNote,
                              style: const TextStyle(
                                  color: kWarning, fontSize: 9)),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
