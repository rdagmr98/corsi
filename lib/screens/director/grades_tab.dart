import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../models/course_models.dart';
import '../../models/grade_models.dart';
import '../../models/reference_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/course_service.dart';
import '../../services/grade_service.dart';
import '../../services/reference_service.dart';
import '../../services/user_service.dart';
import '../../models/user_models.dart';
import '../../theme.dart';
import '../../utils/file_download.dart';
import '../../utils/snackbar.dart';
import '../../widgets/grade_filters_bar.dart';

class DirectorGradesTab extends ConsumerStatefulWidget {
  final String userId;
  const DirectorGradesTab({super.key, required this.userId});

  @override
  ConsumerState<DirectorGradesTab> createState() => _DirectorGradesTabState();
}

class _DirectorGradesTabState extends ConsumerState<DirectorGradesTab> {
  final _courseService = CourseService();
  final _gradeService = GradeService();
  final _refService = ReferenceService();
  final _userService = UserService();
  final _filters = GradeFilters();
  final _vCtrl = ScrollController();
  final _hHeaderCtrl = ScrollController();
  final _hBodyCtrl = ScrollController();
  final _hBarCtrl = ScrollController();
  bool _syncingH = false;
  bool _scrolledLeft = false;

  List<Course> _courses = [];
  Course? _selected;

  @override
  void initState() {
    super.initState();
    _hHeaderCtrl.addListener(() => _syncHorizontal(_hHeaderCtrl));
    _hBodyCtrl.addListener(() => _syncHorizontal(_hBodyCtrl));
    _hBarCtrl.addListener(() => _syncHorizontal(_hBarCtrl));
    _load();
  }

  @override
  void dispose() {
    _vCtrl.dispose();
    _hHeaderCtrl.dispose();
    _hBodyCtrl.dispose();
    _hBarCtrl.dispose();
    super.dispose();
  }

  void _syncHorizontal(ScrollController src) {
    if (_syncingH || !src.hasClients) return;
    _syncingH = true;
    final offset = src.offset;
    for (final c in [_hHeaderCtrl, _hBodyCtrl, _hBarCtrl]) {
      if (c == src || !c.hasClients) continue;
      final target = offset.clamp(
        c.position.minScrollExtent,
        c.position.maxScrollExtent,
      );
      if ((c.offset - target).abs() > 0.5) c.jumpTo(target);
    }
    final scrolled = offset > 2;
    if (scrolled != _scrolledLeft && mounted) {
      setState(() => _scrolledLeft = scrolled);
    }
    _syncingH = false;
  }

  void _resetHorizontalScroll() {
    for (final c in [_hHeaderCtrl, _hBodyCtrl, _hBarCtrl]) {
      if (c.hasClients) c.jumpTo(0);
    }
    _scrolledLeft = false;
  }

  void _load() {
    setState(() {
      _courses = _courseService.getCoursesForDirector(widget.userId);
      if (_selected == null && _courses.isNotEmpty) _selected = _courses.first;
    });
  }

  Future<void> _reload() async {
    await ref.read(authProvider).reloadDb();
    _load();
  }

  // Esiti di un esame basic congelato in Exam 147: anteprima, poi voti d'esame.
  Future<void> _importExam147(Course course, List<ModuleInfo> modules, List<AppUser> attendees) async {
    final text = await pickTextFile();
    if (text == null || !mounted) return;
    final Map<String, dynamic> json;
    final ({List<Map<String, dynamic>> add, List<String> skipped, ModuleInfo module, DateTime date}) plan;
    try {
      json = jsonDecode(text) as Map<String, dynamic>;
      plan = GradeService.planExam147Import(json,
          courseId: course.id,
          modules: modules,
          attendees: attendees,
          existing: _gradeService.getGradesForCourse(course.id),
          enteredBy: widget.userId);
    } catch (e) {
      showAppError('File non importabile: ${e is FormatException ? e.message : e}');
      return;
    }
    final names = {for (final a in attendees) a.id: a.fullName};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Esame modulo ${plan.module.displayCode} del ${DateFormat('dd/MM/yyyy').format(plan.date)}'),
        content: SizedBox(
          width: wideDialogW(context, 480),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Exam 147: ${json['nome_corso'] ?? ''} ${json['id_corso'] ?? ''}',
                  style: const TextStyle(color: kTextDim, fontSize: 12)),
              const SizedBox(height: 8),
              for (final g in plan.add)
                Text('${names[g['attendee_id']]}  ${(g['score'] as double).toStringAsFixed(2).replaceAll('.', ',')}',
                    style: TextStyle(color: (g['score'] as double) >= 22.5 ? kText : kError)),
              for (final s in plan.skipped) Text(s, style: const TextStyle(color: kTextDim)),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          FilledButton(
            onPressed: plan.add.isEmpty ? null : () => Navigator.pop(ctx, true),
            child: Text('Registra ${plan.add.length} voti'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _gradeService.addGradeRecords(plan.add);
      showAppInfo('${plan.add.length} voti d\'esame registrati');
    } catch (e) {
      showAppError('Voti non salvati: $e');
    }
    if (mounted) setState(() {});
  }

  // Dialog di inserimento/modifica voto con input da tastiera (0–30, virgola o punto).
  Future<void> _gradeDialog(Course course, String attendeeId, ModuleInfo module,
      {Grade? existing}) async {
    final moduleNumber = module.number;

    // Voti già esistenti per questo modulo/frequentatore: servono per
    // proporre il numero di accertamento giusto (nuovo o da recuperare) e
    // per bloccare un tentativo oltre il massimo consentito o oltre il
    // numero di accertamenti previsti dal modulo (assessmentCount).
    final existingGrades = _gradeService
        .getGradesForAttendee(course.id, attendeeId)
        .where((g) => g.moduleNumber == moduleNumber)
        .toList();
    final summary = AttendeeGradeSummary(
        attendeeId: attendeeId,
        moduleNumber: moduleNumber,
        grades: existingGrades,
        assessmentCount: module.assessmentCount);

    AssessmentType type = existing?.assessmentType ??
        (summary.addableAccertamentoNumbers.isEmpty
            ? AssessmentType.esame
            : AssessmentType.accertamento);
    DateTime gradeDate = existing?.date ?? DateTime.now();
    final scoreCtrl = TextEditingController(
        text: existing == null
            ? ''
            : (existing.score % 1 == 0
                ? existing.score.toStringAsFixed(0)
                : existing.score.toStringAsFixed(1)));
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');

    int accertamentoNumber = existing?.accertamentoNumber ??
        (summary.addableAccertamentoNumbers.isNotEmpty
            ? summary.addableAccertamentoNumbers.first
            : summary.assessmentCount);

    double? parseScore() {
      final v = double.tryParse(scoreCtrl.text.trim().replaceAll(',', '.'));
      if (v == null || v < 0 || v > 30) return null;
      return v;
    }

    bool esameExhausted() {
      if (type != AssessmentType.esame || existing != null) return false;
      final list = existingGrades.where((g) => g.assessmentType == AssessmentType.esame).length;
      return list >= AssessmentType.esame.maxAttempts;
    }

    // true se si vuole inserire un NUOVO accertamento ma il modulo non ne
    // prevede altri (assessmentCount già raggiunto, o tentativi esauriti su
    // tutti gli accertamenti esistenti): non c'è più nulla da proporre.
    bool accertamentoBlocked() {
      if (type != AssessmentType.accertamento || existing != null) return false;
      return summary.addableAccertamentoNumbers.isEmpty;
    }

    Future<void> save(BuildContext ctx) async {
      final score = parseScore();
      if (score == null || esameExhausted() || accertamentoBlocked()) return;
      Navigator.pop(ctx);
      final number = type == AssessmentType.esame ? 1 : accertamentoNumber;
      if (existing == null) {
        await _gradeService.addGrade(
          courseId: course.id,
          attendeeId: attendeeId,
          moduleNumber: moduleNumber,
          type: type,
          accertamentoNumber: number,
          score: score,
          enteredBy: widget.userId,
          date: gradeDate,
          notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
        );
      } else {
        await _gradeService.updateGrade(existing.copyWith(
          type: type.value,
          accertamentoNumber: number,
          score: score,
          date: gradeDate,
          notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
        ));
      }
      if (mounted) setState(() {});
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final score = parseScore();
          return AlertDialog(
            backgroundColor: kCard,
            title: Text(existing == null ? 'Inserisci voto' : 'Modifica voto',
                style: const TextStyle(color: kText)),
            content: SizedBox(
              width: wideDialogW(context, 320),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<AssessmentType>(
                    value: type,
                    dropdownColor: kSurface,
                    style: const TextStyle(color: kText),
                    decoration: const InputDecoration(labelText: 'Tipo', isDense: true),
                    items: [
                      DropdownMenuItem(value: AssessmentType.accertamento, child: Text(AssessmentType.accertamento.label)),
                      DropdownMenuItem(value: AssessmentType.esame, child: Text(AssessmentType.esame.label)),
                    ],
                    onChanged: (v) => setDlg(() => type = v ?? type),
                  ),
                  if (type == AssessmentType.accertamento) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      value: (existing == null
                              ? summary.addableAccertamentoNumbers
                              : {
                                  ...summary.accertamentoNumbers,
                                  summary.nextAccertamentoNumber,
                                  existing.accertamentoNumber,
                                })
                          .contains(accertamentoNumber)
                          ? accertamentoNumber
                          : null,
                      dropdownColor: kSurface,
                      style: const TextStyle(color: kText),
                      decoration: const InputDecoration(labelText: 'Accertamento', isDense: true),
                      items: (existing == null
                              ? summary.addableAccertamentoNumbers
                              : ({
                                  ...summary.accertamentoNumbers,
                                  summary.nextAccertamentoNumber,
                                  existing.accertamentoNumber,
                                }.toList()
                                ..sort()))
                          .map((n) => DropdownMenuItem(
                                value: n,
                                child: Text(summary.accertamentoNumbers.contains(n)
                                    ? 'Accertamento $n'
                                    : 'Nuovo accertamento ($n)'),
                              ))
                          .toList(),
                      onChanged: (v) => setDlg(() => accertamentoNumber = v ?? accertamentoNumber),
                    ),
                  ],
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: () async {
                      // ponytail: no locale — Locale('it') needs flutter_localizations (white screen)
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: gradeDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now().add(const Duration(days: 365)),
                      );
                      if (picked != null) setDlg(() => gradeDate = picked);
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'Data', isDense: true),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              DateFormat('dd/MM/yyyy').format(gradeDate),
                              style: const TextStyle(color: kText),
                            ),
                          ),
                          const Icon(Icons.calendar_today, size: 16, color: kTextDim),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: scoreCtrl,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(color: kText, fontSize: 20, fontWeight: FontWeight.bold),
                    decoration: const InputDecoration(
                      labelText: 'Voto (0–30)',
                      hintText: 'es. 24,5',
                      isDense: true,
                    ),
                    onChanged: (_) => setDlg(() {}),
                    onSubmitted: (_) => save(ctx),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    score == null
                        ? (scoreCtrl.text.trim().isEmpty ? ' ' : 'Valore non valido (0–30)')
                        : (score >= 22.5 ? 'SUFFICIENTE' : 'INSUFFICIENTE'),
                    style: TextStyle(
                      color: score != null && score >= 22.5 ? kAccent : kError,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  if (esameExhausted())
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Numero massimo di tentativi raggiunto per l\'esame '
                        '(${AssessmentType.esame.maxAttempts})',
                        style: const TextStyle(color: kError, fontSize: 11),
                      ),
                    ),
                  if (accertamentoBlocked())
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Il modulo prevede ${summary.assessmentCount} '
                        '${summary.assessmentCount == 1 ? "accertamento" : "accertamenti"}: '
                        'già tutti inseriti o con tentativi esauriti',
                        style: const TextStyle(color: kError, fontSize: 11),
                      ),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: notesCtrl,
                    style: const TextStyle(color: kText),
                    decoration: const InputDecoration(labelText: 'Note (opzionale)', isDense: true),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Annulla', style: TextStyle(color: kTextDim)),
              ),
              ElevatedButton(
                onPressed: score == null || esameExhausted() || accertamentoBlocked()
                    ? null
                    : () => save(ctx),
                child: Text(existing == null ? 'Salva' : 'Aggiorna'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<bool> _confirmDeleteGrade(Grade g, AttendeeGradeSummary summary) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Elimina voto', style: TextStyle(color: kText)),
        content: Text(
          'Eliminare il voto ${g.score.toStringAsFixed(1)} (${summary.chipLabel(g)}) '
          'del ${DateFormat('dd/MM/yyyy').format(g.date)}?',
          style: const TextStyle(color: kTextDim),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla', style: TextStyle(color: kTextDim)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kError),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _gradeService.deleteGrade(g.id);
      if (mounted) setState(() {});
      return true;
    }
    return false;
  }

  // Dettaglio voti del modulo: tipo (accertamento/esame), voto, data, note,
  // con modifica/eliminazione e aggiunta.
  Future<void> _moduleGradesDialog(
      Course course, String attendeeId, String attendeeName, ModuleInfo module) async {
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final grades = _gradeService
              .getGradesForAttendee(course.id, attendeeId)
              .where((g) => g.moduleNumber == module.number)
              .toList();
          final summary = AttendeeGradeSummary(
              attendeeId: attendeeId,
              moduleNumber: module.number,
              grades: grades,
              assessmentCount: module.assessmentCount);
          return AlertDialog(
            backgroundColor: kCard,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('M${module.displayCode} — $attendeeName',
                    style: const TextStyle(color: kText, fontSize: 15)),
                Text(module.name,
                    style: const TextStyle(color: kTextDim, fontSize: 11),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ],
            ),
            content: SizedBox(
              width: wideDialogW(context, 440),
              child: grades.isEmpty
                  ? const Text('Nessun voto registrato.', style: TextStyle(color: kTextDim, fontSize: 13))
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: grades.map((g) {
                        final isEsame = g.assessmentType == AssessmentType.esame;
                        final typeColor = isEsame ? kWarning : kPrimary;
                        final attemptLabel = summary.attemptLabel(g);
                        final recoveryNote = summary.recoveryNote(g);
                        final capNote = summary.recoveryCapNote(g);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            children: [
                              Container(
                                width: 92,
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                decoration: BoxDecoration(
                                  color: typeColor.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                alignment: Alignment.center,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(summary.chipLabel(g),
                                      maxLines: 1,
                                      style: TextStyle(color: typeColor, fontSize: 10)),
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 44,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      g.score.toStringAsFixed(1),
                                      style: TextStyle(
                                        color: g.isPassing ? kAccent : kError,
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    if (recoveryNote != null)
                                      Text(recoveryNote,
                                          style: TextStyle(
                                              color: recoveryNote == 'tentativo superato' ? kTextDim : kError,
                                              fontSize: 8)),
                                    if (capNote != null)
                                      Text(capNote,
                                          style: const TextStyle(color: kWarning, fontSize: 8)),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(DateFormat('dd/MM/yyyy').format(g.date),
                                        style: const TextStyle(color: kTextDim, fontSize: 11)),
                                    if (attemptLabel != null)
                                      Text(attemptLabel,
                                          style: const TextStyle(color: kTextDim, fontSize: 9)),
                                    if (g.notes != null && g.notes!.isNotEmpty)
                                      Text(g.notes!,
                                          style: const TextStyle(color: kTextDim, fontSize: 10),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit, color: kTextDim, size: 18),
                                tooltip: 'Modifica voto',
                                onPressed: () async {
                                  await _gradeDialog(course, attendeeId, module, existing: g);
                                  setDlg(() {});
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, color: kError, size: 18),
                                tooltip: 'Elimina voto',
                                onPressed: () async {
                                  final deleted = await _confirmDeleteGrade(g, summary);
                                  if (deleted) setDlg(() {});
                                },
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
            ),
            actions: [
              TextButton.icon(
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Aggiungi voto'),
                onPressed: () async {
                  await _gradeDialog(course, attendeeId, module);
                  setDlg(() {});
                },
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Chiudi', style: TextStyle(color: kTextDim)),
              ),
            ],
          );
        },
      ),
    );
  }

  static const double _headerH = 42;
  static const double _rowH = 44;
  static const double _posW = 40;
  static const double _mediaW = 86;
  static const double _minModW = 72;

  Widget _header(
    BuildContext context,
    Course course,
    CourseTypeInfo? typeInfo,
    List<AppUser> attendees,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
      child: Row(
        children: [
          Expanded(
            child: _courses.length > 1
                ? Row(
                    children: [
                      Text('Voti', style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(width: 12),
                      Flexible(
                        child: DropdownButton<String>(
                          value: _selected?.id,
                          isExpanded: true,
                          dropdownColor: kSurface,
                          style: const TextStyle(color: kText, fontSize: 14),
                          underline: const SizedBox(),
                          items: _courses
                              .map((c) => DropdownMenuItem(
                                    value: c.id,
                                    child: Text(c.title,
                                        maxLines: 1, overflow: TextOverflow.ellipsis),
                                  ))
                              .toList(),
                          onChanged: (id) {
                            if (id == null || id == _selected?.id) return;
                            setState(() {
                              _selected = _courses.firstWhere((c) => c.id == id);
                              _resetHorizontalScroll();
                            });
                          },
                        ),
                      ),
                    ],
                  )
                : Text(
                    'Voti: ${course.title}',
                    style: Theme.of(context).textTheme.titleLarge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
          const SizedBox(width: 12),
          if (typeInfo != null)
            Tooltip(
              message: 'Importa da Exam 147 (Esiti per Corsi SMAM.json)',
              child: OutlinedButton.icon(
                onPressed: () => _importExam147(course, typeInfo.modules, attendees),
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Importa Exam 147'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Ricarica',
            icon: const Icon(Icons.refresh, color: kTextDim),
            onPressed: _reload,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_courses.isEmpty) {
      return const Center(child: Text('Nessun corso assegnato', style: TextStyle(color: kTextDim)));
    }

    final course = _selected;
    if (course == null) return const SizedBox();

    final typeInfo = _refService.getEffectiveCourseType(
        course.courseTypeId, course.extensionTypeId, course.mamlCombinationId);
    final attendees = _userService.getAllUsers()
        .where((u) => course.attendeeIds.contains(u.id))
        .toList();

    return Column(
      children: [
        _header(context, course, typeInfo, attendees),
        if (typeInfo != null)
          GradeFiltersBar(
            filters: _filters,
            modules: typeInfo.modules,
            onChanged: () => setState(() {
              _resetHorizontalScroll();
            }),
          ),
        Expanded(
          child: typeInfo == null || attendees.isEmpty
              ? const Center(child: Text('Nessun dato disponibile', style: TextStyle(color: kTextDim)))
              : _buildGradesTable(context, course, typeInfo, attendees),
        ),
      ],
    );
  }

  Widget _buildGradesTable(
    BuildContext context,
    Course course,
    CourseTypeInfo typeInfo,
    List<AppUser> attendees,
  ) {
    final ranking = _gradeService.getCourseRanking(course.id, course.attendeeIds);
    final rankMap = {for (final r in ranking) r.attendeeId: r.rank};
    final mods = _filters.modules.isEmpty
        ? typeInfo.modules
        : typeInfo.modules.where((m) => _filters.modules.contains(m.number)).toList();

    if (mods.isEmpty) {
      return const Center(
          child: Text('Nessun modulo selezionato', style: TextStyle(color: kTextDim)));
    }

    AttendeeGradeSummary? filteredSummary(
        String attendeeId, int moduleNumber, int assessmentCount) {
      final grades = _filters.apply(
        _gradeService
            .getGradesForAttendee(course.id, attendeeId)
            .where((g) => g.moduleNumber == moduleNumber),
      );
      if (grades.isEmpty) return null;
      return AttendeeGradeSummary(
        attendeeId: attendeeId,
        moduleNumber: moduleNumber,
        grades: grades,
        assessmentCount: assessmentCount,
      );
    }

    final visibleAttendees = attendees.where((a) {
      if (!_filters.isActive) return true;
      return mods.any((m) {
        final s = filteredSummary(a.id, m.number, m.assessmentCount);
        return s != null && s.hasGrades;
      });
    }).toList();

    if (visibleAttendees.isEmpty) {
      return const Center(
        child: Text('Nessun voto corrisponde ai filtri', style: TextStyle(color: kTextDim)),
      );
    }

    // Precalcola riepiloghi e medie per ogni riga visibile così header/colonne
    // congelate e griglia moduli leggono gli stessi dati senza ricalcoli.
    final rowData = [
      for (final a in visibleAttendees)
        () {
          final summary = _gradeService.getAttendeeSummary(course.id, a.id);
          final gradScore = _gradeService.getGraduationScore(course.id, a.id);
          final modSummaries = <int, AttendeeGradeSummary?>{
            for (final m in mods)
              m.number: _filters.isActive
                  ? filteredSummary(a.id, m.number, m.assessmentCount)
                  : summary[m.number],
          };
          final hasAny = modSummaries.values.any((s) => s != null && s.hasGrades);
          return (
            attendee: a,
            pos: rankMap[a.id],
            gradScore: gradScore,
            hasAny: hasAny,
            modSummaries: modSummaries,
          );
        }(),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        // Desktop: la tabella riempie tutta la larghezza della finestra;
        // se i moduli superano lo spazio centrale, scorrono solo i moduli
        // tenendo congelati # + Frequentatore a sinistra e Media a destra.
        final innerW = (constraints.maxWidth - 48).clamp(320.0, double.infinity);
        final nameW = constraints.maxWidth >= 900
            ? 210.0
            : (innerW * 0.34).clamp(130.0, 210.0);
        final frozenLeftW = _posW + nameW;
        final midViewportW = (innerW - frozenLeftW - _mediaW - 2).clamp(120.0, double.infinity);
        final rawModW = midViewportW / mods.length;
        final modColW = rawModW > _minModW ? rawModW : _minModW;
        final modTrackW = modColW * mods.length;
        final needsHScroll = modTrackW > midViewportW + 0.5;
        final freezeBorderColor =
            _scrolledLeft ? kPrimary.withValues(alpha: 0.65) : kBorder;
        final noScrollbar =
            ScrollConfiguration.of(context).copyWith(scrollbars: false);
        final cellBorder = kBorder.withValues(alpha: 0.55);

        Color rowBg(int index) =>
            index.isOdd ? kSurface.withValues(alpha: 0.45) : kCard;

        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
          child: Container(
            decoration: BoxDecoration(
              color: kCard,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: kBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                // ── Testata fissa: [# | Frequentatore] + [Moduli scrollabili] + [Media] ──
                Container(
                  height: _headerH,
                  color: kSurface,
                  child: Row(
                    children: [
                      Container(
                        width: frozenLeftW,
                        height: _headerH,
                        decoration: BoxDecoration(
                          border: Border(
                            right: BorderSide(color: freezeBorderColor, width: 1.5),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: _posW,
                              height: _headerH,
                              decoration: BoxDecoration(
                                border: Border(right: BorderSide(color: cellBorder, width: 0.5)),
                              ),
                              alignment: Alignment.center,
                              child: _headerText('#'),
                            ),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: _headerText('Frequentatore', align: TextAlign.left),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ScrollConfiguration(
                          behavior: noScrollbar,
                          child: SingleChildScrollView(
                            controller: _hHeaderCtrl,
                            scrollDirection: Axis.horizontal,
                            physics: const ClampingScrollPhysics(),
                            child: SizedBox(
                              width: modTrackW,
                              height: _headerH,
                              child: Row(
                                children: [
                                  for (var i = 0; i < mods.length; i++)
                                    Tooltip(
                                      message: 'M${mods[i].displayCode} - ${mods[i].name}',
                                      child: Container(
                                        width: modColW,
                                        height: _headerH,
                                        decoration: BoxDecoration(
                                          border: i < mods.length - 1
                                              ? Border(
                                                  right: BorderSide(
                                                      color: cellBorder, width: 0.5))
                                              : null,
                                        ),
                                        alignment: Alignment.center,
                                        padding: const EdgeInsets.symmetric(horizontal: 4),
                                        child: _headerText('M${mods[i].displayCode}'),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Container(
                        width: _mediaW,
                        height: _headerH,
                        decoration: const BoxDecoration(
                          border: Border(left: BorderSide(color: kBorder, width: 1.5)),
                        ),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.only(left: 4, right: 12),
                        child: _headerText('Media'),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: kBorder),
                // ── Corpo scorrevole verticalmente (sinistra/destra allineate 1:1) ──
                Expanded(
                  child: Scrollbar(
                    controller: _vCtrl,
                    thumbVisibility: true,
                    notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
                    child: SingleChildScrollView(
                      controller: _vCtrl,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Colonna sinistra congelata: Pos. + Frequentatore
                          Container(
                            width: frozenLeftW,
                            decoration: BoxDecoration(
                              border: Border(
                                right: BorderSide(color: freezeBorderColor, width: 1.5),
                              ),
                            ),
                            child: Column(
                              children: [
                                for (var i = 0; i < rowData.length; i++)
                                  Container(
                                    height: _rowH,
                                    decoration: BoxDecoration(
                                      color: rowBg(i),
                                      border: Border(
                                        bottom: BorderSide(color: cellBorder, width: 0.5),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: _posW,
                                          height: _rowH,
                                          decoration: BoxDecoration(
                                            border: Border(
                                                right: BorderSide(
                                                    color: cellBorder, width: 0.5)),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            rowData[i].pos != null ? '${rowData[i].pos}°' : '—',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                color: kTextDim, fontSize: 10.5),
                                          ),
                                        ),
                                        Expanded(
                                          child: Tooltip(
                                            message: rowData[i].attendee.fullName,
                                            waitDuration: const Duration(milliseconds: 500),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(horizontal: 10),
                                              child: Align(
                                                alignment: Alignment.centerLeft,
                                                child: Text(
                                                  rowData[i].attendee.fullName,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: kText,
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          // Colonne centrali dei moduli: scorre solo questo blocco
                          Expanded(
                            child: ScrollConfiguration(
                              behavior: noScrollbar,
                              child: SingleChildScrollView(
                                controller: _hBodyCtrl,
                                scrollDirection: Axis.horizontal,
                                physics: const ClampingScrollPhysics(),
                                child: SizedBox(
                                  width: modTrackW,
                                  child: Column(
                                    children: [
                                      for (var i = 0; i < rowData.length; i++)
                                        Container(
                                          height: _rowH,
                                          decoration: BoxDecoration(
                                            color: rowBg(i),
                                            border: Border(
                                              bottom: BorderSide(color: cellBorder, width: 0.5),
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              for (var j = 0; j < mods.length; j++)
                                                _gradeCell(
                                                  course: course,
                                                  attendee: rowData[i].attendee,
                                                  module: mods[j],
                                                  summary: rowData[i]
                                                      .modSummaries[mods[j].number],
                                                  width: modColW,
                                                  rightBorder: j < mods.length - 1
                                                      ? cellBorder
                                                      : null,
                                                ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Colonna destra fissa: Media finale
                          Container(
                            width: _mediaW,
                            decoration: const BoxDecoration(
                              border: Border(left: BorderSide(color: kBorder, width: 1.5)),
                            ),
                            child: Column(
                              children: [
                                for (var i = 0; i < rowData.length; i++)
                                  Container(
                                    height: _rowH,
                                    decoration: BoxDecoration(
                                      color: rowBg(i),
                                      border: Border(
                                        bottom: BorderSide(color: cellBorder, width: 0.5),
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    padding: const EdgeInsets.only(left: 4, right: 12),
                                    child: !rowData[i].hasAny
                                        ? const Text(
                                            '—',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(color: kTextDim, fontSize: 11),
                                          )
                                        : Text(
                                            rowData[i].gradScore.toStringAsFixed(2),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: rowData[i].gradScore >= 22.5
                                                  ? kAccent
                                                  : kError,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                            ),
                                          ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // ── Barra di scorrimento orizzontale sempre visibile sotto i moduli ──
                if (needsHScroll)
                  Container(
                    height: 18,
                    decoration: const BoxDecoration(
                      color: kSurface,
                      border: Border(top: BorderSide(color: kBorder, width: 0.8)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: frozenLeftW,
                          decoration: BoxDecoration(
                            border: Border(
                              right: BorderSide(color: freezeBorderColor, width: 1.5),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Scrollbar(
                            controller: _hBarCtrl,
                            thumbVisibility: true,
                            trackVisibility: true,
                            child: SingleChildScrollView(
                              controller: _hBarCtrl,
                              scrollDirection: Axis.horizontal,
                              physics: const ClampingScrollPhysics(),
                              child: SizedBox(width: modTrackW, height: 18),
                            ),
                          ),
                        ),
                        Container(
                          width: _mediaW,
                          decoration: const BoxDecoration(
                            border: Border(left: BorderSide(color: kBorder, width: 1.5)),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _gradeCell({
    required Course course,
    required AppUser attendee,
    required ModuleInfo module,
    required AttendeeGradeSummary? summary,
    required double width,
    Color? rightBorder,
  }) {
    final hasGrades = summary != null && summary.hasGrades;
    return Container(
      width: width,
      height: _rowH,
      decoration: rightBorder != null
          ? BoxDecoration(
              border: Border(right: BorderSide(color: rightBorder, width: 0.5)),
            )
          : null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => !hasGrades
              ? _gradeDialog(course, attendee.id, module)
              : _moduleGradesDialog(course, attendee.id, attendee.fullName, module),
          child: Center(
            child: !hasGrades
                ? const Icon(Icons.add, color: kBorder, size: 13)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        summary.weightedAverage.toStringAsFixed(1),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: summary.isPassing ? kAccent : kError,
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                      ),
                      if (summary.hasFailing)
                        const Icon(Icons.warning, color: kWarning, size: 8),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _headerText(String text, {TextAlign align = TextAlign.center}) => Text(
        text,
        textAlign: align,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: kText,
          fontWeight: FontWeight.bold,
          fontSize: 11,
        ),
      );
}
