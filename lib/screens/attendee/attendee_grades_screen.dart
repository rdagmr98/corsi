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
  const AttendeeGradesScreen({
    super.key,
    required this.userId,
    required this.courseId,
  });

  @override
  ConsumerState<AttendeeGradesScreen> createState() =>
      _AttendeeGradesScreenState();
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
      return const Center(
        child: Text('Nessun corso attivo', style: TextStyle(color: kTextDim)),
      );
    }

    final course = _selected;
    if (course == null) return const SizedBox();

    final typeInfo = _refService.getEffectiveCourseType(
      course.courseTypeId,
      course.extensionTypeId,
      course.mamlCombinationId,
    );
    final summary = _gradeService.getAttendeeSummary(course.id, widget.userId);

    final gradScore =
        _gradeService.getGraduationScore(course.id, widget.userId);
    final hasAnyGrade = summary.values.any((s) => s.hasGrades);
    final globalAvg = hasAnyGrade ? gradScore : null;

    // Provisional ranking
    final ranking =
        _gradeService.getCourseRanking(course.id, course.attendeeIds);
    final myRank = ranking.firstWhere(
      (r) => r.attendeeId == widget.userId,
      orElse: () => (attendeeId: widget.userId, score: 0, rank: 0),
    );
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
                    _heroSummaryCard(
                      globalAvg: globalAvg,
                      gradedCount: gradedModules.length,
                      totalModules: allModules.length,
                      rankPos: rankPos,
                      attendeesCount: course.attendeeIds.length,
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 22,
                      ),
                      decoration: BoxDecoration(
                        color: kSurface,
                        borderRadius: BorderRadius.circular(kCardRadius),
                        border: Border.all(color: kBorder),
                      ),
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.school_outlined,
                              color: kTextDim, size: 30),
                          SizedBox(height: 8),
                          Text(
                            'Nessuna valutazione registrata',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: kText,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'I voti dei moduli compariranno qui non appena inseriti.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: kTextDim, fontSize: 12),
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
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              sliver: SliverToBoxAdapter(
                child: Text(
                  'Moduli valutati (${gradedModules.length})',
                  style: const TextStyle(
                    color: kText,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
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
                    borderRadius: BorderRadius.circular(kCardRadius),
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
                    leading: const Icon(
                      Icons.hourglass_empty_rounded,
                      color: kWarning,
                      size: 20,
                    ),
                    title: Text(
                      'In attesa di valutazione (${pendingModules.length})',
                      style: const TextStyle(
                        color: kText,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    children: [
                      for (var i = 0; i < pendingModules.length; i++) ...[
                        if (i > 0) const Divider(height: 1, color: kBorder),
                        _pendingModuleRow(pendingModules[i]),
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

  Widget _heroSummaryCard({
    required double globalAvg,
    required int gradedCount,
    required int totalModules,
    required int? rankPos,
    required int attendeesCount,
  }) {
    final avgColor = globalAvg >= 22.5 ? kAccent : kError;
    return Card(
      color: kCard,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kCardRadius),
        side: BorderSide(color: avgColor.withValues(alpha: 0.45)),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.alphaBlend(avgColor.withValues(alpha: 0.14), kCard),
              kCard,
            ],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(height: kAccentBarHeight, color: avgColor),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const Text(
                    'Media ponderata graduatoria',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: kText,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          globalAvg > 0 ? globalAvg.toStringAsFixed(3) : '—',
                          style: TextStyle(
                            color: avgColor,
                            fontSize: 38,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                            height: 1.05,
                          ),
                        ),
                        if (globalAvg > 0)
                          Text(
                            ' /30',
                            style: TextStyle(
                              color: kText.withValues(alpha: 0.7),
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (globalAvg / 30).clamp(0.0, 1.0),
                      minHeight: 7,
                      backgroundColor: kSurface,
                      color: avgColor,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      if (rankPos != null && rankPos > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: kWarning.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: kWarning.withValues(alpha: 0.55),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.leaderboard,
                                color: kWarning,
                                size: 14,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  'Posizione provvisoria: $rankPos° / $attendeesCount',
                                  style: const TextStyle(
                                    color: kWarning,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (totalModules > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: kSurface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: kBorder),
                          ),
                          child: Text(
                            '$gradedCount di $totalModules moduli valutati',
                            style: const TextStyle(
                              color: kText,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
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
  }

  Widget _pendingModuleRow(ModuleInfo m) {
    final modColor = moduleColor(m.number);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: modColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: modColor.withValues(alpha: 0.5)),
            ),
            child: Text(
              'M${m.displayCode}',
              style: TextStyle(
                color: modColor,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              m.name,
              style: TextStyle(
                color: kText.withValues(alpha: 0.85),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _gradedModuleCard(ModuleInfo module, AttendeeGradeSummary s) {
    final modColor = moduleColor(module.number);
    final scoreColor = s.isPassing ? kAccent : kError;
    final avgLabel =
        s.weightedAverage > 0 ? s.weightedAverage.toStringAsFixed(1) : '—';

    return Card(
      color: kCard,
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kCardRadius),
        side: BorderSide(color: modColor.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: kAccentBarHeight, color: modColor),
          Container(
            color: Color.alphaBlend(modColor.withValues(alpha: 0.1), kCard),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: modColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              'M${module.displayCode}',
                              style: const TextStyle(
                                color: kText,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                height: 1.05,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (module.name.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          module.name,
                          style: TextStyle(
                            color: kText.withValues(alpha: 0.85),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: scoreColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(11),
                    border:
                        Border.all(color: scoreColor.withValues(alpha: 0.55)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        avgLabel,
                        style: TextStyle(
                          color: scoreColor,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          height: 1.05,
                        ),
                      ),
                      Text(
                        'Media',
                        style: TextStyle(
                          color: scoreColor.withValues(alpha: 0.9),
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: kBorder),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
              children: [
                for (var i = 0; i < s.grades.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 14,
                      color: kBorder.withValues(alpha: 0.6),
                    ),
                  _gradeRow(s, s.grades[i]),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _gradeRow(AttendeeGradeSummary s, Grade g) {
    final attemptLabel = s.attemptLabel(g);
    final recoveryNote = s.recoveryNote(g);
    final capNote = s.recoveryCapNote(g);
    final chipColor =
        g.assessmentType == AssessmentType.esame ? kWarning : kPrimary;
    final gradeColor = g.isPassing ? kAccent : kError;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: chipColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(6),
                      border:
                          Border.all(color: chipColor.withValues(alpha: 0.45)),
                    ),
                    child: Text(
                      s.chipLabel(g),
                      style: TextStyle(
                        color: chipColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    DateFormat('dd/MM/yyyy').format(g.date),
                    style: TextStyle(
                      color: kText.withValues(alpha: 0.85),
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              if (attemptLabel != null) ...[
                const SizedBox(height: 3),
                Text(
                  attemptLabel,
                  style: TextStyle(
                    color: kText.withValues(alpha: 0.72),
                    fontSize: 11,
                  ),
                ),
              ],
              if (g.notes != null && g.notes!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  g.notes!,
                  style: TextStyle(
                    color: kText.withValues(alpha: 0.8),
                    fontSize: 11,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              g.score.toStringAsFixed(1),
              style: TextStyle(
                color: gradeColor,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (recoveryNote != null)
              Text(
                recoveryNote,
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: recoveryNote == 'tentativo superato'
                      ? kTextDim
                      : kError,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (capNote != null)
              Text(
                capNote,
                textAlign: TextAlign.right,
                style: const TextStyle(
                  color: kWarning,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
      ],
    );
  }
}
