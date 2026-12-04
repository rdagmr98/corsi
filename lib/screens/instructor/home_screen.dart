import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../models/schedule_models.dart';
import '../../models/user_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/attendance_service.dart';
import '../../services/course_service.dart';
import '../../services/gh_db_service.dart';
import '../../services/grade_service.dart';
import '../../services/material_index.dart';
import '../../services/notification_service.dart';
import '../../services/reference_service.dart';
import '../../services/schedule_service.dart';
import '../../services/user_service.dart';
import '../../theme.dart';
import '../../utils/snackbar.dart';
import '../../widgets/collapsible_day.dart';
import '../../widgets/lesson_tile.dart';
import '../../widgets/ojt_periods_panel.dart';
import '../../widgets/pdf_viewer.dart';
import '../../widgets/status_card.dart';

/// Home istruttore: le due currency in alto (al tocco lo storico), la giornata
/// con la registrazione presenze, poi le prossime lezioni a giorni collassati.
class InstructorHomeScreen extends ConsumerStatefulWidget {
  final String userId;
  const InstructorHomeScreen({super.key, required this.userId});

  @override
  ConsumerState<InstructorHomeScreen> createState() =>
      _InstructorHomeScreenState();
}

class _InstructorHomeScreenState extends ConsumerState<InstructorHomeScreen> {
  final _scheduleService = ScheduleService();
  final _attendanceService = AttendanceService();
  final _courseService = CourseService();
  final _userService = UserService();
  final _gradeService = GradeService();
  final _notifService = NotificationService();
  final _refService = ReferenceService();
  List<ScheduledLesson> _today = [];
  List<ScheduledLesson> _upcoming = [];
  List<SlotNote> _notes = [];
  Set<String>? _open; // giorni espansi (yyyy-MM-dd)
  MaterialIndex? _material; // foto e PDF delle lezioni

  @override
  void initState() {
    super.initState();
    _generateDayBeforeReminders();
    MaterialIndex.cached().then((m) {
      if (mounted) setState(() => _material = m);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ModalRoute.isCurrentOf(context); // ricarica anche al ritorno da uno storico
    _load();
  }

  Future<void> _generateDayBeforeReminders() async {
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final lessons = _scheduleService
        .getLessonsForInstructor(widget.userId)
        .where((l) =>
            !l.confirmed &&
            l.date.year == tomorrow.year &&
            l.date.month == tomorrow.month &&
            l.date.day == tomorrow.day)
        .toList();
    for (final l in lessons) {
      final course = _courseService.findById(l.courseId);
      await _notifService.notifyLessonReminder(
        instructorId: widget.userId,
        courseTitle: course?.title ?? '',
        dateLabel: DateFormat('dd/MM/yyyy').format(l.date),
        moduleLabel: l.topic.isNotEmpty ? l.topic : 'M${l.moduleNumber}',
      );
    }
  }

  void _load() {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    setState(() {
      _today =
          _scheduleService.getLessonsRelevantForInstructorToday(widget.userId);
      _upcoming = _scheduleService
          .getAllRelevantLessonsForInstructor(widget.userId)
          .where((l) => !l.date.isBefore(tomorrow))
          .toList();
      _notes = _courseService
          .getCoursesForInstructor(widget.userId)
          .expand((c) => _scheduleService.getNotesForCourse(c.id))
          .where((n) => !n.date.isBefore(DateTime(now.year, now.month, now.day)))
          .toList();
    });
  }

  Future<void> _reload() async {
    await ref.read(authProvider).reloadDb();
    _load();
  }

  Future<void> _confirmLesson(ScheduledLesson lesson) async {
    final course = _courseService.findById(lesson.courseId);
    if (course == null) return;
    final attendees = _userService
        .getAllUsers()
        .where((u) => course.attendeeIds.contains(u.id))
        .toList();

    final presence = <String, bool>{
      for (final a in attendees) a.id: true,
    };

    await showModalBottomSheet(
      context: context,
      backgroundColor: kCard,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => DraggableScrollableSheet(
          initialChildSize: 0.7,
          minChildSize: 0.4,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, scroll) => Column(
            children: [
              Container(
                margin: const EdgeInsets.symmetric(vertical: 8),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: kTextDim,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Conferma presenza',
                        style: Theme.of(context).textTheme.titleMedium),
                    Text(lesson.topic,
                        style: const TextStyle(color: kTextDim, fontSize: 13)),
                  ],
                ),
              ),
              const Divider(color: kBorder),
              Expanded(
                child: ListView.builder(
                  controller: scroll,
                  itemCount: attendees.length,
                  itemBuilder: (_, i) {
                    final a = attendees[i];
                    final present = presence[a.id] ?? true;
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: present
                            ? kAccent.withValues(alpha: 0.16)
                            : kError.withValues(alpha: 0.16),
                        child: Text(
                          a.cognome.isNotEmpty ? a.cognome[0] : '?',
                          style: TextStyle(color: present ? kAccent : kError),
                        ),
                      ),
                      title: Text(a.fullName,
                          style: const TextStyle(color: kText)),
                      trailing: Switch(
                        value: present,
                        activeColor: kAccent,
                        onChanged: (v) => setSheet(() => presence[a.id] = v),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                    16, 8, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await _attendanceService.saveAttendance(
                        scheduleId: lesson.id,
                        courseId: lesson.courseId,
                        attendeeIds: attendees.map((a) => a.id).toList(),
                        presence: presence,
                        confirmedBy: widget.userId,
                      );
                      await _scheduleService.confirmLesson(
                          lesson.id, widget.userId);
                      // Cache già aggiornata: evita reloadDb (flush+re-fetch di tutti i JSON).
                      _load();
                      // Notifica in background — non blocca l'UI.
                      _notifService.notifyLessonValidated(
                        directorIds: course.directorIds,
                        instructorName:
                            _userService.findById(widget.userId)?.fullName ??
                                widget.userId,
                        courseTitle: course.title,
                        dateLabel: DateFormat('dd/MM/yyyy').format(lesson.date),
                        moduleLabel: lesson.topic.isNotEmpty
                            ? lesson.topic
                            : 'M${lesson.moduleNumber}',
                      );
                    },
                    child: const Text('Conferma presenze'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _cap(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  @override
  Widget build(BuildContext context) {
    final uid = widget.userId;
    final teachH = _gradeService.getConfirmedLessonHoursRollingYear(uid) +
        _gradeService.getManualTeachingHoursRollingYear(uid);
    final profH = _gradeService.getProfessionalUpdateHoursLast2Years(uid);
    final me = _userService.findById(uid) ?? ref.watch(authProvider).currentUser;
    final daaExpiry = me?.daaExpiry;
    final grace =
        me == null ? (teach: false, prof: false) : _gradeService.ojtGrace(me);
    final teachOk = teachH >= 6 || grace.teach;
    final profOk = profH >= 35 || grace.prof;
    final daaOk = daaExpiry == null ||
        (me?.goOverride ?? false) ||
        daaExpiry.isAfter(DateTime.now());
    final amend = _refService.latestMtoeAmendment();
    final ackDue = me != null && !GradeService.mtoeAcked(me, amend);
    final overallGo = !ackDue && teachOk && profOk;
    final statusColor = !overallGo ? kError : (daaOk ? kAccent : kWarning);
    final conf = (GhDbService().amcData['conferimenti'] as Map?)?[uid] as Map?;
    final confDec = '${conf?['decorrenza'] ?? ''}';
    final confDue =
        me != null && confDec.isNotEmpty && !me.confAcks.containsKey(confDec);

    String? statusNote() {
      if (!overallGo) {
        final reasons = <String>[
          if (ackDue) 'emendamento MTOE da visionare',
          if (!teachOk) 'insegnamento < 6 h',
          if (!profOk) 'aggiornamento < 35 h',
        ];
        final detail = reasons.join(' · ');
        return detail.isEmpty ? 'Currency non regolare' : _cap(detail);
      }
      if (!daaOk) {
        return 'DAAA (M10) scaduta il ${DateFormat('dd/MM/yyyy').format(daaExpiry)}';
      }
      if ((grace.teach && teachH < 6) || (grace.prof && profH < 35)) {
        return 'Deroga affiancamento attiva';
      }
      return null;
    }

    final note = statusNote();

    final describer = LessonDescriber(
      [..._today, ..._upcoming],
      showCourse: true,
      index: _material,
      openPdf: (path, title) =>
          showPdfViewer(context, path: path, title: title),
    );
    final dayKey = DateFormat('yyyy-MM-dd');
    final now = DateTime.now();
    final todayKey = dayKey.format(now);
    final notesByDate = <String, List<SlotNote>>{};
    for (final n in _notes) {
      notesByDate.putIfAbsent(dayKey.format(n.date), () => []).add(n);
    }
    final byDate = <String, List<ScheduledLesson>>{};
    for (final l in _upcoming) {
      byDate.putIfAbsent(dayKey.format(l.date), () => []).add(l);
    }
    for (final g in byDate.values) {
      g.sort((a, b) => a.timeSlot.compareTo(b.timeSlot));
    }
    final dates = {
      ...byDate.keys,
      ...notesByDate.keys.where((d) => d != todayKey),
    }.toList()
      ..sort();
    // Aperto all'avvio solo il primo giorno, gli altri al tap.
    final open = _open ??= {if (dates.isNotEmpty) dates.first};
    final todayNotes = notesByDate[todayKey] ?? [];

    final sectionStyle = Theme.of(context).textTheme.titleLarge?.copyWith(
          color: kText,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        );

    String fmt(double h) =>
        h == h.roundToDouble() ? h.toStringAsFixed(0) : h.toStringAsFixed(1);

    Widget currency(
      String title,
      String subtitle,
      double hours,
      double required,
      bool ok,
      String route,
      IconData icon,
    ) =>
        StatusCard(
          title: title,
          subtitle: subtitle,
          value: '${fmt(hours)} h',
          badge: ok ? 'GO' : 'NO GO',
          footer: ok
              ? 'Minimo ${fmt(required)} h'
              : 'Mancano ${fmt(required - hours)} h',
          color: ok ? kAccent : kError,
          icon: icon,
          progress: (hours / required).clamp(0.0, 1.0),
          onTap: () => context.go(route),
        );

    return RefreshIndicator(
      onRefresh: _reload,
      color: kPrimary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 88),
        children: [
          if (ackDue) ...[
            _amendmentCard(amend!),
            const SizedBox(height: 14),
          ],
          if (confDue) ...[
            _ackCard(
              title: 'Conferimento abilitazione (MTOE-IS-03)',
              body: [
                'Decorrenza ${_fmtYmd(confDec)}',
                if ((conf!['teoria'] as List?)?.isNotEmpty == true)
                  'Teoria: ${(conf['teoria'] as List).join(', ')}',
                if ((conf['pratica'] as List?)?.isNotEmpty == true)
                  'Pratica: ${(conf['pratica'] as List).join(', ')}',
              ].join('\n'),
              onAck: () => _userService.ackConferimento(uid, confDec),
            ),
            const SizedBox(height: 14),
          ],
          // Affiancamenti in corso di cui sono tutor: convalido i periodi.
          for (final t in _userService.getAllUsers().where((x) =>
              x.ojtTutorId == widget.userId &&
              x.ojtAt != null &&
              x.ojtEndAt == null)) ...[
            _tutorCard(t),
            const SizedBox(height: 14),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: Text('Currency', style: sectionStyle)),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: statusColor.withValues(alpha: 0.6)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      overallGo
                          ? (daaOk
                              ? Icons.verified_rounded
                              : Icons.warning_amber_rounded)
                          : Icons.error_outline_rounded,
                      color: statusColor,
                      size: 14,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      overallGo ? 'GO' : 'NO GO',
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: 4),
            Text(
              note,
              style: TextStyle(
                color: statusColor,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: currency(
                    'Insegnamento',
                    'Ultimi 365 giorni',
                    teachH,
                    6,
                    teachOk,
                    '/instructor/insegnamento',
                    Icons.school_outlined,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: currency(
                    'Aggiornamento',
                    'Ultimi 2 anni',
                    profH,
                    35,
                    profOk,
                    '/instructor/aggiornamenti',
                    Icons.auto_stories_outlined,
                  ),
                ),
              ],
            ),
          ),
          if (daaExpiry != null) ...[
            const SizedBox(height: 12),
            _daaCard(daaExpiry, daaOk),
          ],
          if (me != null &&
              (me.goOverride ||
                  me.currencyLostAt != null ||
                  me.ojtKind != null)) ...[
            const SizedBox(height: 12),
            _serviceStatusCard(me),
          ],
          const SizedBox(height: 24),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Oggi', style: sectionStyle),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: kPrimary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: kPrimary.withValues(alpha: 0.35)),
                ),
                child: Text(
                  _cap(DateFormat('EEEE d MMMM', 'it').format(now)),
                  style: const TextStyle(
                    color: kText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (todayNotes.isNotEmpty) _notesBox(todayNotes),
          if (_today.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              decoration: BoxDecoration(
                color: kSurface,
                borderRadius: BorderRadius.circular(kCardRadius),
                border: Border.all(color: kBorder),
              ),
              child: const Row(
                children: [
                  Icon(Icons.event_available_outlined,
                      color: kTextDim, size: 20),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Nessuna lezione oggi',
                      style: TextStyle(
                        color: kTextDim,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            for (final l in _today)
              describer.tile(
                l,
                featured: true,
                action: l.confirmed
                    ? null
                    : SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: () => _confirmLesson(l),
                          icon: const Icon(Icons.how_to_reg, size: 18),
                          label: const Text('Registra presenze'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kPrimary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
              ),
          const SizedBox(height: 24),
          Text('Prossime lezioni', style: sectionStyle),
          const SizedBox(height: 12),
          if (dates.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              decoration: BoxDecoration(
                color: kSurface,
                borderRadius: BorderRadius.circular(kCardRadius),
                border: Border.all(color: kBorder),
              ),
              child: const Row(
                children: [
                  Icon(Icons.calendar_today_outlined,
                      color: kTextDim, size: 18),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Nessuna lezione programmata',
                      style: TextStyle(color: kTextDim, fontSize: 13),
                    ),
                  ),
                ],
              ),
            )
          else
            for (final d in dates)
              CollapsibleDay(
                date: DateTime.parse(d),
                isToday: false,
                accent: kPrimary,
                summary: _summary(byDate[d] ?? []),
                hasNotes: notesByDate[d]?.isNotEmpty ?? false,
                expanded: open.contains(d),
                onToggle: () => setState(() {
                  if (!open.remove(d)) open.add(d);
                }),
                children: [
                  if (notesByDate[d] != null) _notesBox(notesByDate[d]!),
                  for (final l in byDate[d] ?? <ScheduledLesson>[])
                    describer.tile(l),
                ],
              ),
        ],
      ),
    );
  }

  String _summary(List<ScheduledLesson> lessons) {
    if (lessons.isEmpty) return '';
    final modules =
        lessons.map((l) => 'M${_refService.moduleLabel(l.moduleNumber)}').toSet();
    return '${lessons.length} ${lessons.length == 1 ? 'ora' : 'ore'} · ${modules.join(' · ')}';
  }

  Widget _notesBox(List<SlotNote> notes) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: kWarning.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kWarning.withValues(alpha: 0.4)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(Icons.sticky_note_2_outlined,
                  color: kWarning, size: 16),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                notes.map((n) => n.text).toSet().join(' · '),
                style: const TextStyle(
                  color: kWarning,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _alertShell({required Color color, required Widget child}) => Card(
        color: kCard,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kCardRadius),
          side: BorderSide(color: color.withValues(alpha: 0.5)),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.alphaBlend(color.withValues(alpha: 0.12), kCard),
                kCard,
              ],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(height: kAccentBarHeight, color: color),
              Padding(padding: const EdgeInsets.all(14), child: child),
            ],
          ),
        ),
      );

  Widget _serviceStatusCard(AppUser me) {
    final ojt = me.ojtSummary;
    final color = me.goOverride ? kWarning : kError;
    return _alertShell(
      color: color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline_rounded, color: color, size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Stato di servizio',
                  style: TextStyle(
                    color: kText,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (me.currencyLostAt != null)
            Text(
              'Perdita currency: ${DateFormat('dd/MM/yyyy').format(me.currencyLostAt!)}',
              style: const TextStyle(
                color: kError,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          if (ojt != null) ...[
            if (me.currencyLostAt != null) const SizedBox(height: 4),
            Text(
              '$ojt${me.goOverride ? ' (GO attivo)' : ''}',
              style: const TextStyle(
                color: kWarning,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (me.ojtNote?.trim().isNotEmpty == true) ...[
              const SizedBox(height: 2),
              Text(
                me.ojtNote!,
                style: TextStyle(
                  color: kText.withValues(alpha: 0.8),
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  /// Presa visione dell'ultimo emendamento del MTOE (niente modulo cartaceo).
  Widget _tutorCard(AppUser t) => _alertShell(
        color: kWarning,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.how_to_reg, color: kWarning, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Tutor di ${t.fullName}',
                    style: const TextStyle(
                      color: kText,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              AppUser.ojtKindLabel(t.ojtKind) ?? 'Affiancamento',
              style: TextStyle(
                color: kText.withValues(alpha: 0.78),
                fontSize: 12,
              ),
            ),
            OjtPeriodsPanel(
              userId: t.id,
              viewerId: widget.userId,
              // Integrale: la teoria la convalida il Training Manager.
              fasi: t.ojtKind == 'ripristino'
                  ? const {'teoria', 'pratica'}
                  : const {'pratica'},
            ),
          ],
        ),
      );

  static String _fmtYmd(String ymd) {
    final d = DateTime.tryParse(ymd);
    return d == null ? ymd : DateFormat('dd/MM/yyyy').format(d);
  }

  Widget _amendmentCard(Map<String, dynamic> a) {
    final n = (a['n'] as num).toInt();
    return _ackCard(
      title: 'Emendamento $n del MTOE',
      body: '${a['description'] ?? ''}',
      warn: 'Sei NO GO finché non ne prendi visione.',
      onAck: () => _userService.ackMtoeAmendment(widget.userId, n),
    );
  }

  Widget _ackCard({
    required String title,
    required String body,
    String? warn,
    required Future<void> Function() onAck,
  }) {
    return _alertShell(
      color: kError,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.menu_book, color: kError, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: kText,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(body, style: const TextStyle(color: kText, fontSize: 13)),
          if (warn != null) ...[
            const SizedBox(height: 6),
            Text(
              warn,
              style: const TextStyle(
                color: kError,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton.icon(
              onPressed: () async {
                try {
                  await onAck();
                } catch (_) {
                  showAppError('Presa visione non salvata. Riprova.');
                }
                if (mounted) setState(() {});
              },
              icon: const Icon(Icons.check, size: 16),
              label: const Text('Prendi visione'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _daaCard(DateTime expiry, bool ok) {
    final color = ok ? kAccent : kError;
    return _alertShell(
      color: color,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.verified_user, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Aggiornamento biennale DAAA (M10)',
                  style: TextStyle(
                    color: kText,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Scade: ${DateFormat('dd/MM/yyyy').format(expiry)}',
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color.withValues(alpha: 0.55)),
            ),
            child: Text(
              ok ? 'GO' : 'SCADUTA',
              style: TextStyle(
                color: color,
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
