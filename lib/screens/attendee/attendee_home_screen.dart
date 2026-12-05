import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../models/course_models.dart';
import '../../models/schedule_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/attendance_service.dart';
import '../../services/course_service.dart';
import '../../services/grade_service.dart';
import '../../services/material_index.dart';
import '../../services/reference_service.dart';
import '../../services/schedule_service.dart';
import '../../theme.dart';
import '../../widgets/collapsible_day.dart';
import '../../widgets/lesson_tile.dart';
import '../../widgets/pdf_viewer.dart';
import '../../widgets/status_card.dart';

/// Home frequentatore come quella istruttore (modello AVES Tecnici): presenze
/// e voti in alto (al tocco il dettaglio), la giornata, poi le prossime
/// lezioni a giorni collassati.
class AttendeeHomeScreen extends ConsumerStatefulWidget {
  final String userId;
  const AttendeeHomeScreen({super.key, required this.userId});

  @override
  ConsumerState<AttendeeHomeScreen> createState() => _AttendeeHomeScreenState();
}

class _AttendeeHomeScreenState extends ConsumerState<AttendeeHomeScreen> {
  final _courseService = CourseService();
  final _scheduleService = ScheduleService();
  final _attendanceService = AttendanceService();
  final _gradeService = GradeService();
  final _refService = ReferenceService();

  List<Course> _courses = [];
  Course? _selected;
  Set<String>? _open; // giorni espansi (yyyy-MM-dd)
  MaterialIndex? _material = MaterialIndex.current; // foto e PDF delle lezioni

  @override
  void initState() {
    super.initState();
    MaterialIndex.cached(onUpdate: (m) {
      if (mounted) setState(() => _material = m);
    }).then((m) {
      if (mounted) setState(() => _material = m);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ModalRoute.isCurrentOf(
        context); // ricarica anche al ritorno da un dettaglio
    _load();
  }

  void _load() {
    setState(() {
      _courses = _courseService.getCoursesForAttendee(widget.userId);
      _selected = _courses.where((c) => c.id == _selected?.id).firstOrNull ??
          _courses.firstOrNull;
    });
  }

  Future<void> _reload() async {
    await ref.read(authProvider).reloadDb();
    MaterialIndex.load().then((m) {
      if (mounted) setState(() => _material = m);
    }).catchError((_) {});
    _load();
  }

  static String _cap(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  @override
  Widget build(BuildContext context) {
    final course = _selected;
    if (course == null) {
      return const Center(
        child: Text('Nessun corso attivo', style: TextStyle(color: kTextDim)),
      );
    }
    final uid = widget.userId;
    final lessons = _scheduleService.getLessonsForCourse(course.id);
    final type = _refService.getEffectiveCourseType(
      course.courseTypeId,
      course.extensionTypeId,
      course.mamlCombinationId,
    );

    // Stessi conti delle pagine Presenze e Voti.
    final stats = _attendanceService.computePerModuleStats(
      course.id,
      uid,
      lessons,
      modules: type?.modules,
    );
    final confirmed = stats.values.fold(0, (s, m) => s + (m['confirmed'] ?? 0));
    final planned =
        type?.modules.fold<int>(0, (s, m) => s + m.totalHours) ?? confirmed;
    final completion =
        planned > 0 ? confirmed.clamp(0, planned) / planned : 0.0;
    final toRecover = stats.values.fold(0, (s, m) => s + (m['toRecover'] ?? 0));
    final hasGrades = _gradeService
        .getAttendeeSummary(course.id, uid)
        .values
        .any((s) => s.hasGrades);
    final avg = _gradeService.getGraduationScore(course.id, uid);
    final rank = _gradeService
            .getCourseRanking(course.id, course.attendeeIds)
            .where((r) => r.attendeeId == uid)
            .firstOrNull
            ?.rank ??
        0;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dayKey = DateFormat('yyyy-MM-dd');
    final todayKey = dayKey.format(today);
    final upcoming = lessons.where((l) => !l.date.isBefore(today)).toList();
    final describer = LessonDescriber(
      upcoming,
      index: _material,
      openPdf: (path, title) =>
          showPdfViewer(context, path: path, title: title),
      openLabPlan: (taskId) => context.go('/attendee/laboratorio/task/$taskId'),
    );
    final byDate = <String, List<ScheduledLesson>>{};
    for (final l in upcoming) {
      byDate.putIfAbsent(dayKey.format(l.date), () => []).add(l);
    }
    final notesByDate = <String, List<SlotNote>>{};
    for (final n in _scheduleService
        .getNotesForCourse(course.id)
        .where((n) => !n.date.isBefore(today))) {
      notesByDate.putIfAbsent(dayKey.format(n.date), () => []).add(n);
    }
    final todayBlocks = groupLessonBlocks(byDate[todayKey] ?? []);
    final todayNotes = notesByDate[todayKey] ?? [];
    final dates = {...byDate.keys, ...notesByDate.keys}
        .where((d) => d != todayKey)
        .toList()
      ..sort();
    // Aperto all'avvio solo il primo giorno con lezioni, gli altri al tap.
    final firstDay = dates.where((d) => byDate.containsKey(d)).firstOrNull;
    final open = _open ??= {if (firstDay != null) firstDay};

    return RefreshIndicator(
      onRefresh: _reload,
      color: kPrimary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
            16, 16, 16, 88), // spazio per il pulsante Materiale
        children: [
          if (_courses.length > 1) ...[
            PlainCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              child: DropdownButton<String>(
                value: course.id,
                dropdownColor: kSurface,
                style: mainTextStyle,
                isExpanded: true,
                itemHeight: null, // titoli lunghi su più righe
                underline: const SizedBox(),
                items: _courses
                    .map((c) => DropdownMenuItem(
                          value: c.id,
                          child: Text(c.title),
                        ))
                    .toList(),
                onChanged: (id) => setState(() {
                  _selected = _courses.firstWhere((c) => c.id == id);
                  _open = null;
                }),
              ),
            ),
            const SizedBox(height: 16),
          ],
          const Text('Situazione', style: sectionTitleStyle),
          const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: StatusCard(
                    title: 'Presenze',
                    icon: Icons.event_available_outlined,
                    valueColor: toRecover > 0 ? kError : kAccent,
                    progress: completion,
                    subtitle: 'Avanzamento',
                    value: '${(completion * 100).round()}%',
                    footer: toRecover > 0
                        ? 'Da recuperare: $toRecover h'
                        : 'Nessun recupero',
                    color: toRecover > 0 ? kError : kTextDim,
                    onTap: () => context.go(
                      '/attendee/presenze/${Uri.encodeComponent(course.id)}',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: StatusCard(
                    title: 'Voti',
                    subtitle: 'Media graduatoria',
                    value: hasGrades ? avg.toStringAsFixed(2) : '—',
                    valueColor: !hasGrades
                        ? kText
                        : avg < 22.5
                            ? kError
                            : kAccent,
                    icon: Icons.emoji_events_outlined,
                    progress: hasGrades ? avg / 30 : null,
                    footer: hasGrades && rank > 0
                        ? '$rank° su ${course.attendeeIds.length}'
                        : 'Nessun voto',
                    color: kTextDim,
                    onTap: () => context.go(
                      '/attendee/voti/${Uri.encodeComponent(course.id)}',
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Oggi', style: sectionTitleStyle),
              Text(_cap(DateFormat('EEEE d MMMM', 'it').format(now)),
                  style: dimTextStyle.copyWith(fontSize: 13)),
            ],
          ),
          const SizedBox(height: 10),
          if (todayBlocks.isEmpty && todayNotes.isEmpty)
            const PlainCard(
              child: Row(
                children: [
                  Icon(Icons.event_available_outlined,
                      color: kTextDim, size: 18),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text('Nessuna lezione oggi', style: dimTextStyle),
                  ),
                ],
              ),
            )
          else ...[
            if (todayNotes.isNotEmpty) ...[
              PlainCard(padding: EdgeInsets.zero, child: notesRow(todayNotes)),
              if (todayBlocks.isNotEmpty) const SizedBox(height: 10),
            ],
            for (final g in todayBlocks) ...[
              if (g != todayBlocks.first) const SizedBox(height: 12),
              PlainCard(
                padding: EdgeInsets.zero,
                child: describer.block(g, featured: true),
              ),
            ],
          ],
          const SizedBox(height: 24),
          const Text('Prossime lezioni', style: sectionTitleStyle),
          const SizedBox(height: 10),
          if (dates.isEmpty)
            const Text('Nessuna lezione programmata', style: dimTextStyle)
          else ...[
            Builder(builder: (_) {
              final entries = groupCalendarDays(dates, byDate, notesByDate);
              return PlainCard(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final entry in entries) ...[
                      if (entry != entries.first) rowDivider,
                      lessonDayEntry(
                        entry,
                        describer,
                        expanded: open.contains(entry.startDay),
                        onToggle: () => setState(() {
                          if (!open.remove(entry.startDay)) {
                            open.add(entry.startDay);
                          }
                        }),
                      ),
                    ],
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}
