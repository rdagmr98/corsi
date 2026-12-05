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
              accent: globalAvg >= 22.5 ? kAccent : kError,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Media ponderata graduatoria',
                      style: dimTextStyle),
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(
                        text: globalAvg.toStringAsFixed(3),
                        style: TextStyle(
                          color: globalAvg >= 22.5 ? kAccent : kError,
                          fontSize: 32,
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                        ),
                      ),
                      const TextSpan(
                        text: ' /30',
                        style: TextStyle(
                            color: kTextDim,
                            fontSize: 15,
                            fontWeight: FontWeight.w500),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  thinBar(globalAvg / 30, globalAvg >= 22.5 ? kAccent : kError),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (rankPos != null && rankPos > 0)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.leaderboard_outlined,
                                color: kWarning, size: 15),
                            const SizedBox(width: 5),
                            Text(
                              'Posizione $rankPos° su ${course.attendeeIds.length}',
                              style: dimTextStyle.copyWith(
                                  color: kWarning, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      Text(
                        '${gradedModules.length} di ${allModules.length} moduli valutati',
                        style: dimTextStyle,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (gradedModules.isNotEmpty) ...[
            const SizedBox(height: 24),
            const Text('Per modulo', style: sectionTitleStyle),
            const SizedBox(height: 10),
            PlainCard(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final m in gradedModules) ...[
                    if (m != gradedModules.first) rowDivider,
                    _gradedModuleTile(m, summary[m.number]!),
                  ],
                ],
              ),
            ),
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

  /// Modulo valutato collassabile: intestazione con media e numero prove, al
  /// tap si apre il dettaglio dei singoli accertamenti ed esami.
  Widget _gradedModuleTile(ModuleInfo module, AttendeeGradeSummary s) {
    final avgColor = s.isPassing ? kAccent : kError;
    final count = s.grades.length;
    return ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      iconColor: kTextDim,
      collapsedIconColor: kTextDim,
      tilePadding: const EdgeInsets.fromLTRB(14, 4, 10, 4),
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _moduleTitle(module),
                Text(
                  '$count ${count == 1 ? 'prova' : 'prove'}',
                  style: dimTextStyle,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: avgColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: avgColor.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  s.weightedAverage > 0
                      ? s.weightedAverage.toStringAsFixed(1)
                      : '—',
                  style: TextStyle(
                    color: avgColor,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    height: 1.05,
                  ),
                ),
                Text('media',
                    style: dimTextStyle.copyWith(
                        color: avgColor.withValues(alpha: 0.85), fontSize: 10)),
              ],
            ),
          ),
        ],
      ),
      children: [
        Container(
          color: kSurface.withValues(alpha: 0.5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final g in s.grades) ...[rowDivider, _gradeRow(s, g)],
            ],
          ),
        ),
      ],
    );
  }

  Widget _gradeRow(AttendeeGradeSummary s, Grade g) {
    final recoveryNote = s.recoveryNote(g);
    final capNote = s.recoveryCapNote(g);
    final label = s.chipLabel(g);
    final isExam = label.toLowerCase().startsWith('esame');
    final rawNote = g.notes?.trim() ?? '';
    // Evita ripetizioni come "Esame" + "01/06/2025 · Esame".
    final showNote =
        rawNote.isNotEmpty && rawNote.toLowerCase() != label.toLowerCase();
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 14, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: isExam ? kWarning : kText,
                    fontSize: 14,
                    fontWeight: isExam ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
                Text(
                  [
                    DateFormat('dd/MM/yyyy').format(g.date),
                    if (showNote) rawNote,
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
              color: g.isPassing ? kAccent : kError,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
