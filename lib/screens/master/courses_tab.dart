import 'package:flutter/material.dart';
import 'package:corsi/widgets/caae_title.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/course_models.dart';
import '../../models/user_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/attendance_service.dart';
import '../../services/course_archive_service.dart';
import '../../services/course_service.dart';
import '../../services/grade_service.dart';
import '../../services/kpi_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/reference_service.dart';
import '../../services/schedule_service.dart';
import '../../services/user_service.dart';
import '../../theme.dart';
import '../../utils/file_download.dart';
import '../../utils/snackbar.dart';
import '../director/schedule_tab.dart';
import 'course_detail_screen.dart';

/// L'admin apre il planner del direttore su un corso (stesso schermo, stessi permessi di modifica).
Future<void> openCoursePlanner(BuildContext context, String userId, Course c) {
  return Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => Scaffold(
      appBar: AppBar(title: CaaeTitle(Text(c.title))),
      body: DirectorScheduleTab(userId: userId, course: c),
    ),
  ));
}

class CoursesTab extends ConsumerStatefulWidget {
  const CoursesTab({super.key});

  @override
  ConsumerState<CoursesTab> createState() => _CoursesTabState();
}

class _CoursesTabState extends ConsumerState<CoursesTab> {
  final _courseService = CourseService();
  final _refService = ReferenceService();
  final _userService = UserService();
  final _scheduleService = ScheduleService();
  final _gradeService = GradeService();
  final _attendanceService = AttendanceService();
  List<Course> _courses = [];
  bool _loading = true;
  bool _showClosed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    setState(() {
      _courses = _courseService.getAllCourses();
      _loading = false;
    });
  }

  /// L'admin apre il planner del direttore su un corso (stesso schermo, stessi permessi di modifica).
  Future<void> _openPlanner(Course c) async {
    await openCoursePlanner(context, ref.read(authProvider).currentUser?.id ?? '', c);
    if (mounted) await _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    await ref.read(authProvider).reloadDb();
    _load();
  }

  Color _statusColor(CourseStatus s) => switch (s) {
    CourseStatus.planning => kWarning,
    CourseStatus.active => kAccent,
    CourseStatus.completed => kPrimary,
    CourseStatus.archived => kTextDim,
  };

  Future<void> _showCourseDialog({Course? course}) async {
    final courseTypes = _refService.getCourseTypes();
    final users = _userService.getAllUsers();
    final existingDirectors = users.where((u) => u.userRole == UserRole.courseDirector).toList();
    final instructors = users.where((u) => u.userRole == UserRole.instructor).toList();
    final attendees = users.where((u) => u.userRole == UserRole.attendee).toList();
    final isNew = course == null;

    String? selectedType = course?.courseTypeId ?? (courseTypes.isNotEmpty ? courseTypes.first.id : null);
    String? selectedMamlCombo = course?.mamlCombinationId;
    final titleCtrl     = TextEditingController(text: course?.title ?? '');
    DateTime? startDate = course?.startDate;
    DateTime? endDate = course?.endDate;
    final durationCtrl =
        TextEditingController(text: course?.durationWeeks?.toString() ?? '');
    final delayCtrl =
        TextEditingController(text: course?.delayWeeks?.toString() ?? '');
    int? defaultAula = course?.resolvedDefaultAula;
    Set<String> selectedDirectors  = Set.from(course?.directorIds ?? []);
    Set<String> selectedAttendees  = Set.from(course?.attendeeIds ?? []);

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: kCard,
          title: Text(isNew ? 'Nuovo Corso' : 'Modifica Corso',
              style: const TextStyle(color: kText)),
          content: SizedBox(
            width: wideDialogW(ctx, 620),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label('Tipo corso'),
                  DropdownButtonFormField<String>(
                    value: selectedType,
                    dropdownColor: kSurface,
                    style: const TextStyle(color: kText),
                    decoration: const InputDecoration(isDense: true),
                    items: courseTypes
                        .map((t) => DropdownMenuItem(value: t.id, child: Text(t.code)))
                        .toList(),
                    onChanged: (v) {
                      setDlg(() {
                        selectedType = v;
                        if (v != 'maml') selectedMamlCombo = null;
                      });
                    },
                  ),
                  Builder(builder: (_) {
                    if (selectedType != 'maml') return const SizedBox.shrink();
                    final combos = _refService.getCourseType('maml')?.vfiCombinations ?? [];
                    if (combos.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 12),
                        _label('Combinazione VFI (licenza in ingresso → in uscita)'),
                        DropdownButtonFormField<String?>(
                          value: selectedMamlCombo,
                          dropdownColor: kSurface,
                          style: const TextStyle(color: kText),
                          decoration: const InputDecoration(isDense: true),
                          hint: const Text('Nessuna (usa orario BTC standard)',
                              style: TextStyle(color: kTextDim, fontSize: 13)),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('Nessuna (usa orario BTC standard)',
                                  style: TextStyle(color: kTextDim)),
                            ),
                            ...combos.map((c) => DropdownMenuItem<String?>(
                                  value: c.id,
                                  child: Text(c.label),
                                )),
                          ],
                          onChanged: (v) => setDlg(() => selectedMamlCombo = v),
                        ),
                      ],
                    );
                  }),
                  const SizedBox(height: 12),
                  _label('Titolo'),
                  TextField(
                    controller: titleCtrl,
                    style: const TextStyle(color: kText),
                    decoration: const InputDecoration(isDense: true, hintText: 'es. 4° BTC'),
                  ),
                  const SizedBox(height: 12),
                  _label('DATA INIZIO CORSO'),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          startDate != null
                              ? DateFormat('dd/MM/yyyy').format(startDate!)
                              : 'Non impostata',
                          style: const TextStyle(color: kText),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final d = await showDatePicker(
                            context: ctx,
                            initialDate: startDate ?? DateTime.now(),
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2035),
                          );
                          if (d != null) setDlg(() => startDate = d);
                        },
                        child: const Text('Scegli'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _label('DATA FINE CORSO (PIANIFICATA)'),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          endDate != null
                              ? DateFormat('dd/MM/yyyy').format(endDate!)
                              : 'Non impostata',
                          style: const TextStyle(color: kText),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final d = await showDatePicker(
                            context: ctx,
                            initialDate: endDate ?? startDate ?? DateTime.now(),
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2035),
                          );
                          if (d != null) setDlg(() => endDate = d);
                        },
                        child: const Text('Scegli'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _label('DURATA (n. settimane)'),
                  TextField(
                    controller: durationCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: kText),
                    decoration: const InputDecoration(
                        isDense: true, hintText: 'es. 86'),
                  ),
                  const SizedBox(height: 12),
                  _label('EVENTUALE RITARDO (N. SETT.)'),
                  TextField(
                    controller: delayCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: kText),
                    decoration: const InputDecoration(
                        isDense: true, hintText: 'vuoto se nessuno'),
                  ),
                  const SizedBox(height: 12),
                  _label('Aula / classe default (1–7)'),
                  DropdownButtonFormField<int?>(
                    value: defaultAula,
                    dropdownColor: kSurface,
                    style: const TextStyle(color: kText),
                    decoration: const InputDecoration(isDense: true),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('—', style: TextStyle(color: kTextDim)),
                      ),
                      for (var i = 1; i <= 7; i++)
                        DropdownMenuItem(
                          value: i,
                          child: Text('Aula $i',
                              overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setDlg(() => defaultAula = v),
                  ),
                  const Divider(color: kBorder, height: 28),
                  // ── DIRETTORE ───────────────────────────────────────────
                  _label('Direttore del corso'),
                  if (existingDirectors.isEmpty)
                    const Text(
                      'Nessun direttore disponibile. Crea prima un utente con ruolo "Direttore corso" dalla scheda Utenti.',
                      style: TextStyle(color: kWarning, fontSize: 11),
                    )
                  else
                    _multiSelect(existingDirectors, selectedDirectors, setDlg),
                  const Divider(color: kBorder, height: 28),
                  const SizedBox(height: 12),
                  _label('Frequentatori'),
                  _multiSelect(attendees, selectedAttendees, setDlg),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annulla', style: TextStyle(color: kTextDim)),
            ),
            ElevatedButton(
              onPressed: () async {
                final title = titleCtrl.text.trim();
                if (title.isEmpty || selectedType == null) return;
                final masterId = ref.read(authProvider).currentUser?.id ?? '';
                final dur = int.tryParse(durationCtrl.text.trim());
                final delRaw = delayCtrl.text.trim();

                Navigator.pop(ctx);
                try {
                  if (isNew) {
                    final created = await _courseService.createCourse(
                      courseTypeId: selectedType!,
                      title: title,
                      createdBy: masterId,
                      startDate: startDate,
                      mamlCombinationId: selectedMamlCombo,
                      directorIds: selectedDirectors.toList(),
                      instructorIds: instructors.map((u) => u.id).toList(),
                      attendeeIds: selectedAttendees.toList(),
                    );
                    await _courseService.updateCourse(created.copyWith(
                      endDate: endDate,
                      durationWeeks: dur,
                      delayWeeks:
                          delRaw.isEmpty ? null : int.tryParse(delRaw),
                      defaultAula: defaultAula,
                    ));
                  } else {
                    await _courseService.updateCourse(course.copyWith(
                      courseTypeId: selectedType,
                      mamlCombinationId: selectedMamlCombo,
                      title: title,
                      startDate: startDate,
                      endDate: endDate,
                      durationWeeks: dur,
                      delayWeeks:
                          delRaw.isEmpty ? null : int.tryParse(delRaw),
                      defaultAula: defaultAula,
                      directorIds: selectedDirectors.toList(),
                      instructorIds: instructors.map((u) => u.id).toList(),
                      attendeeIds: selectedAttendees.toList(),
                    ));
                  }
                } catch (_) {
                  showAppError('Salvataggio del corso non riuscito. Riprova.');
                } finally {
                  _reload();
                }
              },
              child: const Text('Salva'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(text, style: const TextStyle(color: kTextDim, fontSize: 12)),
  );

  Widget _multiSelect(List<AppUser> users, Set<String> selected, StateSetter setDlg) {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: users.map((u) {
        final sel = selected.contains(u.id);
        return FilterChip(
          label: Text(u.fullName, style: TextStyle(color: sel ? Colors.white : kTextDim, fontSize: 11)),
          selected: sel,
          selectedColor: kPrimary,
          backgroundColor: kSurface,
          checkmarkColor: Colors.white,
          onSelected: (v) => setDlg(() {
            if (v) selected.add(u.id); else selected.remove(u.id);
          }),
        );
      }).toList(),
    );
  }

  Future<void> _deleteCourse(Course c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Elimina corso', style: TextStyle(color: kText)),
        content: Text('Eliminare "${c.title}"?', style: const TextStyle(color: kTextDim)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kError),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _courseService.deleteCourse(c.id);
      _reload();
    }
  }

  Future<void> _extendCourse(Course c) async {
    final extId = c.courseTypeId == 'b1' ? 'b1mil' : 'b2mil';
    final milType = _refService.getCourseType(extId);
    if (milType == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tipo $extId non trovato in reference.json'), backgroundColor: kError),
      );
      return;
    }
    final modCodes = milType.modules.map((m) => 'M${m.displayCode}').join(', ');
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: Text('Estendi ${c.courseTypeId.toUpperCase()} con moduli MIL',
            style: const TextStyle(color: kText)),
        content: Text(
          'Verranno aggiunti al programma i moduli militari: $modCodes '
          '(${milType.totalHours}h totali).\n\nQuesti moduli compariranno nel calendario, '
          'nelle presenze e nei voti.',
          style: const TextStyle(color: kTextDim),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla', style: TextStyle(color: kTextDim)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Estendi'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await _courseService.updateCourse(c.copyWith(extensionTypeId: extId));
    _reload();
  }

  Future<void> _changeStatus(Course c, String newStatus) async {
    if (newStatus == 'archived') {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Archivia corso', style: TextStyle(color: Colors.white)),
          content: const Text(
            'Verranno scaricati il PDF con tutti i dati probanti del corso e il '
            'file dati (.json) per ricaricarlo nell\'app con «Importa archivio». '
            'Conservarli entrambi per almeno 20 anni dal termine del corso '
            '(AER(EP).P-147, 147.A.125).\n\n'
            'Gli account dei frequentatori del corso verranno eliminati '
            '(esclusi quelli iscritti ad altri corsi non archiviati).\n\nProcedere?',
            style: TextStyle(color: Colors.white70),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annulla', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Archivia e scarica'),
            ),
          ],
        ),
      );
      if (confirm != true) return;

      if (!await _downloadArchive(c)) return;
    }

    if (newStatus == 'active') await _courseService.activateCourse(c.id);
    else if (newStatus == 'completed') await _courseService.completeCourse(c.id);
    else await _courseService.updateCourse(c.copyWith(status: newStatus));

    if (newStatus == 'archived') await _deleteArchivedAttendees(c);
    _reload();
  }

  /// PDF probante + file dati per il reimport. false se qualcosa è fallito.
  Future<bool> _downloadArchive(Course c) async {
    final typeInfo = _refService.getEffectiveCourseType(c.courseTypeId, c.extensionTypeId, c.mamlCombinationId);
    final allUsers = _userService.getAllUsers();
    final base = '${c.title.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}_archivio_'
        '${DateFormat('yyyy-MM-dd').format(DateTime.now())}';
    try {
      await PdfExportService.downloadCourseReport(
        course: c,
        typeInfo: typeInfo,
        lessons: _scheduleService.getLessonsForCourse(c.id),
        attendees: allUsers.where((u) => c.attendeeIds.contains(u.id)).toList(),
        directors: allUsers.where((u) => c.directorIds.contains(u.id)).toList(),
        instructors: _userService.getInstructors(),
        gradeService: _gradeService,
        attendanceService: _attendanceService,
        filename: '$base.pdf',
      );
      await downloadBytes(CourseArchiveService().bytes(c.id), '$base.json',
          mimeType: 'application/json');
      return true;
    } catch (e) {
      showAppError('Errore generazione archivio: $e');
      return false;
    }
  }

  Future<void> _importArchive() async {
    final text = await pickTextFile();
    if (text == null) return;
    try {
      showAppInfo(await CourseArchiveService().importJson(text));
    } catch (e) {
      showAppError('Import non riuscito: $e');
    }
    _reload();
  }

  // Elimina gli account dei frequentatori di un corso archiviato,
  // tranne quelli ancora iscritti ad altri corsi non archiviati.
  Future<void> _deleteArchivedAttendees(Course c) async {
    final otherCourses =
        _courseService.getAllCourses().where((o) => o.id != c.id && o.status != 'archived');
    final stillEnrolled = <String>{
      for (final o in otherCourses) ...o.attendeeIds,
    };
    final toDelete = c.attendeeIds.where((id) => !stillEnrolled.contains(id)).toList();
    await _userService.deleteUsers(toDelete);
    if (toDelete.isNotEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Eliminati ${toDelete.length} account frequentatori'),
          backgroundColor: kAccent,
        ),
      );
    }
  }

  static bool _current(Course c) =>
      c.courseStatus == CourseStatus.planning || c.courseStatus == CourseStatus.active;

  /// Corsi della scheda scelta, i più recenti prima.
  List<Course> _visible() => [
        for (final c in _courses)
          if (_current(c) != _showClosed) c
      ]..sort((a, b) => (b.startDate ?? DateTime(2100)).compareTo(a.startDate ?? DateTime(2100)));

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(text, style: TextStyle(color: color, fontSize: 11)),
      );

  Widget _info(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          Icon(icon, size: 15, color: kTextDim),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: kTextDim, fontSize: 12)),
          ),
        ]),
      );

  PopupMenuButton<String> _menu(Course c) {
    final canExtend = c.extensionTypeId == null && (c.courseTypeId == 'b1' || c.courseTypeId == 'b2');
    return PopupMenuButton<String>(
      color: kSurface,
      tooltip: 'Altre azioni',
      icon: const Icon(Icons.more_vert, color: kTextDim, size: 20),
      onSelected: (v) => switch (v) {
        'extend' => _extendCourse(c),
        'archive' => _downloadArchive(c),
        'delete' => _deleteCourse(c),
        _ => _changeStatus(c, v),
      },
      itemBuilder: (_) => [
        for (final s in CourseStatus.values)
          PopupMenuItem(
            value: s.value,
            enabled: s != c.courseStatus,
            child: Row(children: [
              Icon(s == c.courseStatus ? Icons.radio_button_checked : Icons.radio_button_off,
                  size: 18, color: _statusColor(s)),
              const SizedBox(width: 10),
              Text(s.label, style: const TextStyle(color: kText)),
            ]),
          ),
        const PopupMenuDivider(),
        if (canExtend)
          const PopupMenuItem(
            value: 'extend',
            child: ListTile(
              dense: true,
              leading: Icon(Icons.military_tech_outlined, color: kWarning),
              title: Text('Estendi con moduli MIL', style: TextStyle(color: kText)),
            ),
          ),
        const PopupMenuItem(
          value: 'archive',
          child: ListTile(
            dense: true,
            leading: Icon(Icons.archive_outlined, color: kTextDim),
            title: Text('Scarica archivio (PDF e dati)', style: TextStyle(color: kText)),
          ),
        ),
        const PopupMenuItem(
          value: 'delete',
          child: ListTile(
            dense: true,
            leading: Icon(Icons.delete_outline, color: kError),
            title: Text('Elimina corso', style: TextStyle(color: kError)),
          ),
        ),
      ],
    );
  }

  /// Card del corso per la griglia: stessa altezza per tutte (righe fisse).
  Widget _courseCard(Course c) {
    final typeInfo = _refService.getEffectiveCourseType(c.courseTypeId, c.extensionTypeId, c.mamlCombinationId);
    final color = _statusColor(c.courseStatus);
    final confirmed = _scheduleService
        .getLessonsForCourse(c.id)
        .where((l) => l.confirmed && l.timeSlot > 0)
        .toList();
    final (done, planned) = courseHours(typeInfo?.modules ?? const [], confirmed);
    final pct = planned > 0 ? done / planned : 0.0;
    final fmt = DateFormat('dd/MM/yyyy');
    final dirs = [
      for (final id in c.directorIds) _userService.findById(id)?.fullName
    ].whereType<String>().join(', ');
    final delay = KpiService.delayOf(c);
    final band = KpiIndicator.a.band(delay);
    final bandColor = switch (band) {
      KpiBand.nonAccettabile => kError,
      KpiBand.buono => kWarning,
      KpiBand.ottimo => kAccent,
      null => kTextDim,
    };
    return Card(
      color: kCard,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: kBorder),
      ),
      child: InkWell(
        hoverColor: kPrimary.withValues(alpha: 0.05),
        onTap: () => showDialog(
          context: context,
          barrierDismissible: true,
          builder: (_) => MasterCourseDetailScreen(
            course: c,
            onOpenPlanner: () => _openPlanner(c),
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(height: 4, color: color),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 6, 0),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kText, fontWeight: FontWeight.w600, fontSize: 16)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 4, runSpacing: 4, children: [
                    if (typeInfo != null) _badge(typeInfo.code, kPrimary),
                    if (c.extensionTypeId != null) _badge('+MIL', kWarning),
                    _badge(c.courseStatus.label, color),
                  ]),
                ]),
              ),
              _menu(c),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _info(
                  Icons.event_outlined,
                  c.startDate == null
                      ? 'Date da definire'
                      : '${fmt.format(c.startDate!)} - ${c.endDate == null ? '...' : fmt.format(c.endDate!)}'),
              _info(Icons.person_outline, dirs.isEmpty ? 'Direttore non assegnato' : 'Dir. $dirs'),
              _info(
                  Icons.groups_outlined,
                  [
                    c.attendeeIds.length == 1 ? '1 frequentatore' : '${c.attendeeIds.length} frequentatori',
                    confirmed.isEmpty ? 'nessuna lezione svolta' : '${instructorsIn(confirmed)} istruttori',
                  ].join(' · ')),
              const SizedBox(height: 12),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('${(pct * 100).toStringAsFixed(0)}%',
                    style: const TextStyle(color: kText, fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('$done / $planned h svolte',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kTextDim, fontSize: 12)),
                  ),
                ),
                if (delay != null)
                  Tooltip(
                    message: 'Scostamento lezioni (MTOE-QU-01 a)'
                        '${band == null ? '' : ': ${band.label}'}'
                        '${c.delayNote == null ? '' : '\n${c.delayNote}'}',
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 2),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: bandColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.event_busy_outlined, size: 13, color: bandColor),
                        const SizedBox(width: 4),
                        Text('$delay gg', style: TextStyle(color: bandColor, fontSize: 11)),
                      ]),
                    ),
                  ),
              ]),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: pct.clamp(0.0, 1.0),
                  minHeight: 6,
                  color: _current(c) ? kPrimary : kTextDim,
                  backgroundColor: kBorder,
                ),
              ),
            ]),
          ),
          const SizedBox(height: 8),
          const Divider(height: 1, color: kBorder),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Row(children: [
              TextButton.icon(
                onPressed: () => _openPlanner(c),
                icon: const Icon(Icons.calendar_month, size: 18),
                label: const Text('Planner'),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.edit_outlined, color: kTextDim, size: 20),
                tooltip: 'Modifica corso',
                onPressed: () => _showCourseDialog(course: c),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _tabChip(String label, bool closed) {
    final sel = _showClosed == closed;
    final n = _courses.where((c) => _current(c) != closed).length;
    return ChoiceChip(
      label: Text('$label ($n)'),
      selected: sel,
      showCheckmark: false,
      onSelected: (_) => setState(() => _showClosed = closed),
      selectedColor: kPrimary.withValues(alpha: 0.22),
      side: BorderSide(color: sel ? kPrimary : kBorder),
      labelStyle: TextStyle(color: sel ? kText : kTextDim, fontSize: 13),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator(color: kPrimary));
    final list = _visible();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          child: Row(
            children: [
              Text('Corsi', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(width: 20),
              _tabChip('In corso', false),
              const SizedBox(width: 8),
              _tabChip('Conclusi', true),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.refresh, color: kTextDim),
                tooltip: 'Ricarica',
                onPressed: _reload,
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _importArchive,
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Importa archivio'),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: () => _showCourseDialog(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Nuovo corso'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: list.isEmpty
              ? Center(
                  child: Text(_showClosed ? 'Nessun corso concluso' : 'Nessun corso in corso',
                      style: const TextStyle(color: kTextDim)))
              : LayoutBuilder(builder: (context, box) {
                  // ponytail: colonne da ~360 px, la card si allarga a riempire la riga.
                  const gap = 16.0;
                  final w = box.maxWidth - 48;
                  final cols = ((w + gap) / (360 + gap)).floor().clamp(1, 6);
                  final cw = (w - gap * (cols - 1)) / cols;
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    child: Wrap(spacing: gap, runSpacing: gap, children: [
                      for (final c in list) SizedBox(width: cw, child: _courseCard(c)),
                    ]),
                  );
                }),
        ),
      ],
    );
  }
}
