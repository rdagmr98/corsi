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
import '../master/currency_dashboard_widgets.dart' show initialsOf;

/// Home istruttore: le due currency in alto (al tocco lo storico), la giornata
/// con la registrazione presenze, poi le prossime lezioni a giorni collassati.
class InstructorHomeScreen extends ConsumerStatefulWidget {
  final String userId;
  const InstructorHomeScreen({super.key, required this.userId});

  @override
  ConsumerState<InstructorHomeScreen> createState() => _InstructorHomeScreenState();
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
      _today = _scheduleService.getLessonsRelevantForInstructorToday(widget.userId);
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
    final attendees = _userService.getAllUsers()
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
                    Text('Conferma presenza', style: Theme.of(context).textTheme.titleMedium),
                    Text(lesson.topic, style: const TextStyle(color: kTextDim, fontSize: 13)),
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
                        backgroundColor: present ? kAccent.withOpacity(0.15) : kError.withOpacity(0.15),
                        child: Text(
                          a.cognome.isNotEmpty ? a.cognome[0] : '?',
                          style: TextStyle(color: present ? kAccent : kError),
                        ),
                      ),
                      title: Text(a.fullName, style: const TextStyle(color: kText)),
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
                padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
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
                      await _scheduleService.confirmLesson(lesson.id, widget.userId);
                      // Cache già aggiornata: evita reloadDb (flush+re-fetch di tutti i JSON).
                      _load();
                      // Notifica in background — non blocca l'UI.
                      _notifService.notifyLessonValidated(
                        directorIds: course.directorIds,
                        instructorName: _userService.findById(widget.userId)?.fullName ?? widget.userId,
                        courseTitle: course.title,
                        dateLabel: DateFormat('dd/MM/yyyy').format(lesson.date),
                        moduleLabel: lesson.topic.isNotEmpty ? lesson.topic : 'M${lesson.moduleNumber}',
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

  @override
  Widget build(BuildContext context) {
    final uid = widget.userId;
    final teachH = _gradeService.getConfirmedLessonHoursRollingYear(uid) +
        _gradeService.getManualTeachingHoursRollingYear(uid);
    final profH = _gradeService.getProfessionalUpdateHoursLast2Years(uid);
    final me = _userService.findById(uid) ?? ref.watch(authProvider).currentUser;
    final daaExpiry = me?.daaExpiry;
    final grace = me == null ? (teach: false, prof: false) : _gradeService.ojtGrace(me);
    final teachOk = teachH >= 6 || grace.teach;
    final profOk = profH >= 35 || grace.prof;
    final daaOk = daaExpiry == null || (me?.goOverride ?? false) || daaExpiry.isAfter(DateTime.now());
    final amend = _refService.latestMtoeAmendment();
    final ackDue = me != null && !GradeService.mtoeAcked(me, amend);
    final overallGo = !ackDue && teachOk && profOk;
    final ringColor = !overallGo ? kError : (daaOk ? kAccent : kWarning);
    final conf = (GhDbService().amcData['conferimenti'] as Map?)?[uid] as Map?;
    final confDec = '${conf?['decorrenza'] ?? ''}';
    final confDue = me != null && confDec.isNotEmpty && !me.confAcks.containsKey(confDec);

    String statusCaption() {
      if (!overallGo) {
        final reasons = <String>[
          if (ackDue) 'emendamento MTOE da visionare',
          if (!teachOk) 'insegnamento < 6 h',
          if (!profOk) 'aggiornamento < 35 h',
        ];
        final detail = reasons.join(' · ');
        return detail.isEmpty
            ? 'Currency non regolare'
            : '${detail[0].toUpperCase()}${detail.substring(1)}';
      }
      if (!daaOk) {
        return 'DAAA (M10) scaduta il ${DateFormat('dd/MM/yyyy').format(daaExpiry)}';
      }
      if ((grace.teach && teachH < 6) || (grace.prof && profH < 35)) {
        return 'Currency regolare · deroga affiancamento';
      }
      return 'Currency regolare';
    }

    final describer = LessonDescriber([..._today, ..._upcoming],
        showCourse: true,
        index: _material,
        openPdf: (path, title) => showPdfViewer(context, path: path, title: title));
    final dayKey = DateFormat('yyyy-MM-dd');
    final todayKey = dayKey.format(DateTime.now());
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
    final dates = {...byDate.keys, ...notesByDate.keys.where((d) => d != todayKey)}.toList()..sort();
    // Aperto all'avvio solo il primo giorno, gli altri al tap.
    final open = _open ??= {if (dates.isNotEmpty) dates.first};
    final todayNotes = notesByDate[todayKey] ?? [];

    final sectionStyle = Theme.of(context)
        .textTheme
        .titleLarge
        ?.copyWith(color: kText, fontWeight: FontWeight.w700, letterSpacing: -0.3);

    String fmt(double h) => h == h.roundToDouble() ? h.toStringAsFixed(0) : h.toStringAsFixed(1);

    Widget currency(String title, String subtitle, double hours, double required, bool ok, String route) =>
        StatusCard(
          title: title,
          subtitle: subtitle,
          value: '${fmt(hours)} h',
          badge: ok ? 'GO' : 'NO GO',
          footer: ok ? 'Minimo ${fmt(required)} h' : 'Mancano ${fmt(required - hours)} h',
          color: ok ? kAccent : kError,
          onTap: () => context.go(route),
        );

    return RefreshIndicator(
      onRefresh: _reload,
      color: kPrimary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
        children: [
          _CompactHeader(
            name: (me?.fullName.isNotEmpty ?? false) ? me!.fullName : 'Istruttore',
            initials: me == null ? 'IS' : initialsOf(me.nome, me.cognome),
            go: overallGo,
            ringColor: ringColor,
            caption: statusCaption(),
            captionWarning: !overallGo || !daaOk,
          ),
          const SizedBox(height: 16),
          if (ackDue) ...[
            _amendmentCard(amend!),
            const SizedBox(height: 16),
          ],
          if (confDue) ...[
            _ackCard(
              title: 'Conferimento abilitazione (MTOE-IS-03)',
              body: [
                'Decorrenza ${_fmtYmd(confDec)}',
                if ((conf!['teoria'] as List?)?.isNotEmpty == true) 'Teoria: ${(conf['teoria'] as List).join(', ')}',
                if ((conf['pratica'] as List?)?.isNotEmpty == true) 'Pratica: ${(conf['pratica'] as List).join(', ')}',
              ].join('\n'),
              onAck: () => _userService.ackConferimento(uid, confDec),
            ),
            const SizedBox(height: 16),
          ],
          // Affiancamenti in corso di cui sono tutor: convalido i periodi.
          for (final t in _userService.getAllUsers().where((x) =>
              x.ojtTutorId == widget.userId && x.ojtAt != null && x.ojtEndAt == null)) ...[
            _tutorCard(t),
            const SizedBox(height: 16),
          ],
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: currency('Insegnamento', 'Ultimi 365 giorni', teachH, 6,
                      teachOk, '/instructor/insegnamento'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: currency('Aggiornamento', 'Ultimi 2 anni', profH, 35,
                      profOk, '/instructor/aggiornamenti'),
                ),
              ],
            ),
          ),
          if (daaExpiry != null) ...[
            const SizedBox(height: 12),
            _daaCard(daaExpiry, daaOk),
          ],
          if (me != null && (me.goOverride || me.currencyLostAt != null || me.ojtKind != null)) ...[
            const SizedBox(height: 12),
            _serviceStatusCard(me),
          ],
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('Oggi', style: sectionStyle),
              const SizedBox(width: 8),
              Text(DateFormat('EEEE d MMMM', 'it').format(DateTime.now()),
                  style: const TextStyle(color: kTextDim, fontSize: 13)),
            ],
          ),
          const SizedBox(height: 12),
          if (todayNotes.isNotEmpty) _notesBox(todayNotes),
          if (_today.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('Nessuna lezione oggi', style: TextStyle(color: kTextDim)),
            )
          else
            for (final l in _today)
              describer.tile(
                l,
                action: l.confirmed
                    ? null
                    : ElevatedButton.icon(
                        onPressed: () => _confirmLesson(l),
                        icon: const Icon(Icons.how_to_reg, size: 16),
                        label: const Text('Registra presenze'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPrimary,
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                      ),
              ),
          const SizedBox(height: 20),
          Text('Prossime lezioni', style: sectionStyle),
          const SizedBox(height: 12),
          if (dates.isEmpty)
            const Text('Nessuna lezione programmata', style: TextStyle(color: kTextDim))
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
                  for (final l in byDate[d] ?? <ScheduledLesson>[]) describer.tile(l),
                ],
              ),
        ],
      ),
    );
  }

  String _summary(List<ScheduledLesson> lessons) {
    if (lessons.isEmpty) return '';
    final modules = lessons.map((l) => 'M${_refService.moduleLabel(l.moduleNumber)}').toSet();
    return '${lessons.length} ${lessons.length == 1 ? 'ora' : 'ore'} · ${modules.join(' · ')}';
  }

  Widget _notesBox(List<SlotNote> notes) => Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: kWarning.withOpacity(0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: kWarning.withOpacity(0.3)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.sticky_note_2_outlined, color: kWarning, size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(notes.map((n) => n.text).toSet().join(' · '),
                  style: const TextStyle(color: kWarning, fontSize: 12)),
            ),
          ],
        ),
      );

  Widget _serviceStatusCard(AppUser me) {
    final ojt = me.ojtSummary;
    return Card(
      color: kCard,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: (me.goOverride ? kWarning : kError).withOpacity(0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Stato di servizio',
                style: TextStyle(color: kText, fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            if (me.currencyLostAt != null)
              Text(
                'Perdita currency: ${DateFormat('dd/MM/yyyy').format(me.currencyLostAt!)}',
                style: const TextStyle(color: kError, fontSize: 12),
              ),
            if (ojt != null) ...[
              if (me.currencyLostAt != null) const SizedBox(height: 4),
              Text(
                '$ojt${me.goOverride ? ' (GO attivo)' : ''}',
                style: const TextStyle(color: kWarning, fontSize: 12),
              ),
              if (me.ojtNote?.trim().isNotEmpty == true)
                Text(me.ojtNote!,
                    style: const TextStyle(color: kTextDim, fontSize: 11)),
            ],
          ],
        ),
      ),
    );
  }

  /// Presa visione dell'ultimo emendamento del MTOE (niente modulo cartaceo).
  Widget _tutorCard(AppUser t) => Card(
        color: kCard,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: kWarning.withOpacity(0.5)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.how_to_reg, color: kWarning, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text('Tutor di ${t.fullName}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kText, fontSize: 13, fontWeight: FontWeight.w600)),
              ),
            ]),
            const SizedBox(height: 4),
            Text(AppUser.ojtKindLabel(t.ojtKind) ?? 'Affiancamento',
                style: const TextStyle(color: kTextDim, fontSize: 12)),
            OjtPeriodsPanel(
              userId: t.id,
              viewerId: widget.userId,
              // Integrale: la teoria la convalida il Training Manager.
              fasi: t.ojtKind == 'ripristino' ? const {'teoria', 'pratica'} : const {'pratica'},
            ),
          ]),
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
    return Card(
      color: kCard,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: kError.withOpacity(0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.menu_book, color: kError, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(title,
                  style: const TextStyle(color: kText, fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          ]),
          const SizedBox(height: 8),
          Text(body, style: const TextStyle(color: kText, fontSize: 13)),
          if (warn != null) ...[
            const SizedBox(height: 4),
            Text(warn, style: const TextStyle(color: kError, fontSize: 12)),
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
        ]),
      ),
    );
  }

  Widget _daaCard(DateTime expiry, bool ok) {
    final color = ok ? kAccent : kError;
    return Card(
      color: kCard,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: color.withOpacity(0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          Icon(Icons.verified_user, color: color, size: 20),
          const SizedBox(width: 12),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Aggiornamento biennale DAAA (M10)',
                  style: TextStyle(color: kText, fontSize: 13)),
              const SizedBox(height: 4),
              Text(
                'Scade: ${DateFormat('dd/MM/yyyy').format(expiry)}',
                style: TextStyle(color: color, fontSize: 12),
              ),
            ],
          )),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              ok ? 'GO' : 'SCADUTA',
              style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Testata compatta stile AVES Tecnici: avatar con anello GO/NO GO, nome e stato.
class _CompactHeader extends StatelessWidget {
  const _CompactHeader({
    required this.name,
    required this.initials,
    required this.go,
    required this.ringColor,
    required this.caption,
    required this.captionWarning,
  });

  final String name;
  final String initials;
  final bool go;
  final Color ringColor;
  final String caption;
  final bool captionWarning;

  @override
  Widget build(BuildContext context) {
    final badgeColor = go ? kAccent : kError;
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [kCard, kSurface],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ringColor.withValues(alpha: 0.45)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: ringColor, width: 2.5),
            ),
            child: CircleAvatar(
              radius: 26,
              backgroundColor: kPrimary.withValues(alpha: 0.22),
              child: Text(
                initials,
                style: const TextStyle(
                  color: kText,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kText,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          height: 1.15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        go ? 'GO' : 'NO GO',
                        style: TextStyle(
                          color: badgeColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        captionWarning
                            ? Icons.warning_amber_rounded
                            : Icons.verified_outlined,
                        size: 14,
                        color: ringColor,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        caption,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: captionWarning ? ringColor : kTextDim,
                          fontSize: 12,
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
    );
  }
}
