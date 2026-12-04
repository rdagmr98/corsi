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
import '../../widgets/status_card.dart';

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
      color: kPrimary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          if (globalAvg == null)
            const PlainCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Nessun voto registrato', style: mainTextStyle),
                  Text('I voti dei moduli compariranno qui.',
                      style: dimTextStyle),
                ],
              ),
            )
          else
            PlainCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(
                        text: globalAvg.toStringAsFixed(3),
                        style: TextStyle(
                          color: globalAvg >= 22.5 ? kText : kError,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const TextSpan(text: ' /30', style: dimTextStyle),
                    ]),
                  ),
                  const Text('Media ponderata graduatoria',
                      style: dimTextStyle),
                  Text(
                    [
                      if (rankPos != null && rankPos > 0)
                        'Posizione provvisoria $rankPos° su ${course.attendeeIds.length}',
                      '${gradedModules.length} di ${allModules.length} moduli valutati',
                    ].join(' · '),
                    style: dimTextStyle,
                  ),
                ],
              ),
            ),
          for (final m in gradedModules) ...[
            const SizedBox(height: 12),
            _gradedModuleCard(m, summary[m.number]!),
          ],
          if (pendingModules.isNotEmpty) ...[
            const SizedBox(height: 24),
            const Text('In attesa di valutazione', style: sectionTitleStyle),
            const SizedBox(height: 10),
            PlainCard(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final m in pendingModules) ...[
                    if (m != pendingModules.first) rowDivider,
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      child: _moduleTitle(m),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// "● M1 Mathematics": codice col pallino del modulo, nome a capo se serve.
  Widget _moduleTitle(ModuleInfo m) => Text.rich(
        TextSpan(children: [
          WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: moduleDot(m.number)),
          TextSpan(text: 'M${m.displayCode} ${m.name}'),
        ]),
        style: mainTextStyle,
      );

  /// Modulo valutato: intestazione con la media, poi un voto per riga.
  Widget _gradedModuleCard(ModuleInfo module, AttendeeGradeSummary s) {
    return PlainCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _moduleTitle(module)),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      s.weightedAverage > 0
                          ? s.weightedAverage.toStringAsFixed(1)
                          : '—',
                      style: TextStyle(
                        color: s.isPassing ? kText : kError,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Text('media', style: dimTextStyle),
                  ],
                ),
              ],
            ),
          ),
          for (final g in s.grades) ...[rowDivider, _gradeRow(s, g)],
        ],
      ),
    );
  }

  Widget _gradeRow(AttendeeGradeSummary s, Grade g) {
    final recoveryNote = s.recoveryNote(g);
    final capNote = s.recoveryCapNote(g);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.chipLabel(g),
                    style: const TextStyle(color: kText, fontSize: 14)),
                Text(
                  [
                    DateFormat('dd/MM/yyyy').format(g.date),
                    if (g.notes != null && g.notes!.isNotEmpty) g.notes!,
                    if (s.attemptLabel(g) != null) s.attemptLabel(g)!,
                  ].join(' · '),
                  style: dimTextStyle,
                ),
                if (recoveryNote != null)
                  Text(
                    recoveryNote,
                    style: dimTextStyle.copyWith(
                      color: recoveryNote == 'tentativo superato'
                          ? kTextDim
                          : kError,
                    ),
                  ),
                if (capNote != null)
                  Text(capNote, style: dimTextStyle.copyWith(color: kWarning)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            g.score.toStringAsFixed(1),
            style: TextStyle(
              color: g.isPassing ? kText : kError,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
