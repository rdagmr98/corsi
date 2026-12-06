import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../models/schedule_models.dart';
import '../../models/user_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/attendance_service.dart';
import '../../services/course_service.dart';
import '../../services/currency_loss_service.dart' show lastDayWith;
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
  MaterialIndex? _material = MaterialIndex.current; // foto e PDF delle lezioni

  @override
  void initState() {
    super.initState();
    _generateDayBeforeReminders();
    MaterialIndex.cached(onUpdate: (m) {
      if (mounted) setState(() => _material = m);
    }).then((m) {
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
          .where(
              (n) => !n.date.isBefore(DateTime(now.year, now.month, now.day)))
          .toList();
    });
  }

  Future<void> _reload() async {
    await ref.read(authProvider).reloadDb();
    MaterialIndex.load().then((m) {
      if (mounted) setState(() => _material = m);
    }).catchError((_) {});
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

  /// Registrazione presenze di un blocco: un pulsante per ogni ora ancora da
  /// registrare (uno solo, "Registra presenze", se ne resta una), spunta
  /// sulle ore già registrate.
  Widget? _registerActions(List<ScheduledLesson> g) {
    final todo = g.where((l) => !l.confirmed).toList();
    if (todo.isEmpty) return null;
    final style = FilledButton.styleFrom(
      backgroundColor: kPrimary,
      foregroundColor: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      minimumSize: const Size(0, 36),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final l in g)
          if (l.confirmed)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check, color: kAccent, size: 16),
                const SizedBox(width: 4),
                Text('${l.timeSlot}ª ora', style: dimTextStyle),
              ],
            )
          else
            FilledButton(
              style: style,
              onPressed: () => _confirmLesson(l),
              child: Text(todo.length == 1
                  ? 'Registra presenze'
                  : 'Registra ${l.timeSlot}ª ora'),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final uid = widget.userId;
    final teachH = _gradeService.getConfirmedLessonHoursRollingYear(uid) +
        _gradeService.getManualTeachingHoursRollingYear(uid);
    final profH = _gradeService.getProfessionalUpdateHoursLast2Years(uid);
    final me =
        _userService.findById(uid) ?? ref.watch(authProvider).currentUser;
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
      openLabPlan: (taskId) =>
          context.go('/instructor/laboratorio/task/$taskId'),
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
    final dates = {
      ...byDate.keys,
      ...notesByDate.keys.where((d) => d != todayKey),
    }.toList()
      ..sort();
    // Aperto all'avvio solo il primo giorno con lezioni, gli altri al tap.
    final firstDay = dates.where((d) => byDate.containsKey(d)).firstOrNull;
    final open = _open ??= {if (firstDay != null) firstDay};
    final todayNotes = notesByDate[todayKey] ?? [];
    final todayBlocks = groupLessonBlocks(_today);

    String fmt(double h) =>
        h == h.roundToDouble() ? h.toStringAsFixed(0) : h.toStringAsFixed(1);

    // Fino a quando resto GO senza altre ore: scadenza delle ore o della
    // deroga OJT, la più lontana.
    final ev = _gradeService.currencyEvents(uid);
    final ojtAt = me == null
        ? null
        : GradeService.ojtAnchor(me, _gradeService.lastOjtDate(uid));
    DateTime? until(List<(DateTime, double)> e, int days, double target, int graceYears) {
      final h = lastDayWith(e, days, target, now);
      final g = ojtAt == null
          ? null
          : DateTime(ojtAt.year + graceYears, ojtAt.month, ojtAt.day - 1);
      if (g == null || g.isBefore(now)) return h;
      return h == null || g.isAfter(h) ? g : h;
    }

    Widget currency(
      String title,
      String subtitle,
      double hours,
      double required,
      bool ok,
      DateTime? validUntil,
      String route,
      IconData icon,
    ) =>
        StatusCard(
          title: title,
          subtitle: subtitle,
          icon: icon,
          value: '${fmt(hours)} h',
          valueSuffix: '/ ${fmt(required)}',
          valueColor: ok ? kAccent : kError,
          progress: hours / required,
          footer: !ok
              ? 'Mancano ${fmt(required - hours)} h'
              : validUntil == null
                  ? 'GO manuale'
                  : 'Fino al ${DateFormat('dd/MM/yy').format(validUntil)}',
          color: ok ? kTextDim : kError,
          onTap: () => context.go(route),
        );

    return RefreshIndicator(
      onRefresh: _reload,
      color: kPrimary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
        children: [
          if (ackDue) ...[
            _amendmentCard(amend!),
            const SizedBox(height: 12),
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
            const SizedBox(height: 12),
          ],
          // Affiancamenti in corso di cui sono tutor: convalido i periodi.
          for (final t in _userService.getAllUsers().where((x) =>
              x.ojtTutorId == widget.userId &&
              x.ojtAt != null &&
              x.ojtEndAt == null)) ...[
            _tutorCard(t),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              const Expanded(child: Text('Currency', style: sectionTitleStyle)),
              GoBadge(overallGo ? 'GO' : 'NO GO', statusColor),
            ],
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child:
                  Text(note, style: dimTextStyle.copyWith(color: statusColor)),
            ),
          const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: currency('Insegnamento', 'Ultimi 12 mesi', teachH, 6,
                      teachOk, until(ev.teach, 365, 6, 1),
                      '/instructor/insegnamento', Icons.school_outlined),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: currency('Aggiornamento', 'Ultimi 2 anni', profH, 35,
                      profOk, until(ev.prof, 730, 35, 2),
                      '/instructor/aggiornamenti', Icons.auto_stories_outlined),
                ),
              ],
            ),
          ),
          if (daaExpiry != null) ...[
            const SizedBox(height: 12),
            PlainCard(
              child: Row(
                children: [
                  const Expanded(
                    child: Text('Aggiornamento DAAA (M10)', style: mainTextStyle),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${daaOk ? 'scade' : 'scaduto'} ${DateFormat('dd/MM/yy').format(daaExpiry)}',
                    style:
                        dimTextStyle.copyWith(color: daaOk ? kTextDim : kError),
                  ),
                ],
              ),
            ),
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
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Oggi', style: sectionTitleStyle),
              Text(_cap(DateFormat('EEEE d MMMM', 'it').format(now)),
                  style: dimTextStyle.copyWith(fontSize: 13)),
            ],
          ),
          const SizedBox(height: 10),
          if (_today.isEmpty && todayNotes.isEmpty)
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
                child: describer.block(g,
                    featured: true, action: _registerActions(g)),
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

  Widget _serviceStatusCard(AppUser me) {
    final ojt = me.ojtSummary;
    return PlainCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Stato di servizio', style: mainTextStyle),
          if (me.currencyLostAt != null)
            Text(
              'Perdita currency: ${DateFormat('dd/MM/yyyy').format(me.currencyLostAt!)}',
              style: dimTextStyle.copyWith(color: kError),
            ),
          if (ojt != null)
            Text(
              '$ojt${me.goOverride ? ' (GO attivo)' : ''}',
              style: dimTextStyle.copyWith(color: kWarning),
            ),
          if (me.ojtNote?.trim().isNotEmpty == true)
            Text(me.ojtNote!, style: dimTextStyle),
        ],
      ),
    );
  }

  /// Affiancamento di cui sono tutor: convalido i periodi.
  Widget _tutorCard(AppUser t) => PlainCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tutor di ${t.fullName}', style: mainTextStyle),
            Text(AppUser.ojtKindLabel(t.ojtKind) ?? 'Affiancamento',
                style: dimTextStyle),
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

  /// Presa visione dell'ultimo emendamento del MTOE (niente modulo cartaceo).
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
    return PlainCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: mainTextStyle),
          const SizedBox(height: 4),
          Text(body, style: const TextStyle(color: kText, fontSize: 14)),
          if (warn != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(warn, style: dimTextStyle.copyWith(color: kError)),
            ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: kPrimary, foregroundColor: Colors.white),
              onPressed: () async {
                try {
                  await onAck();
                } catch (_) {
                  showAppError('Presa visione non salvata. Riprova.');
                }
                if (mounted) setState(() {});
              },
              child: const Text('Prendi visione'),
            ),
          ),
        ],
      ),
    );
  }
}
