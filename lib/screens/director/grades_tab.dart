import 'dart:convert';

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
  final _hCtrl = ScrollController();

  List<Course> _courses = [];
  Course? _selected;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _hCtrl.dispose();
    super.dispose();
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
          width: 480,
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
              width: 320,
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
              width: 440,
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

  @override
  Widget build(BuildContext context) {
    if (_courses.isEmpty) {
      return const Center(child: Text('Nessun corso assegnato', style: TextStyle(color: kTextDim)));
    }

    final course = _selected;
    if (course == null) return const SizedBox();

    final typeInfo = _refService.getEffectiveCourseType(course.courseTypeId, course.extensionTypeId, course.mamlCombinationId);
    final attendees = _userService.getAllUsers()
        .where((u) => course.attendeeIds.contains(u.id))
        .toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
          child: Row(
            children: [
              if (_courses.length > 1)
                DropdownButton<String>(
                  value: _selected?.id,
                  dropdownColor: kSurface,
                  style: const TextStyle(color: kText),
                  underline: const SizedBox(),
                  items: _courses
                      .map((c) => DropdownMenuItem(value: c.id, child: Text(c.title)))
                      .toList(),
                  onChanged: (id) => setState(() {
                    _selected = _courses.firstWhere((c) => c.id == id);
                  }),
                )
              else
                Text('Voti: ${course.title}', style: Theme.of(context).textTheme.titleLarge),
              const Spacer(),
              if (typeInfo != null)
                IconButton(
                  tooltip: 'Importa da Exam 147 (Esiti per Corsi SMAM.json)',
                  icon: const Icon(Icons.upload_file, color: kTextDim),
                  onPressed: () => _importExam147(course, typeInfo.modules, attendees),
                ),
              IconButton(icon: const Icon(Icons.refresh, color: kTextDim), onPressed: _reload),
            ],
          ),
        ),
        if (typeInfo != null)
          GradeFiltersBar(
            filters: _filters,
            modules: typeInfo.modules,
            onChanged: () => setState(() {}),
          ),
        Expanded(
          child: typeInfo == null || attendees.isEmpty
              ? const Center(child: Text('Nessun dato disponibile', style: TextStyle(color: kTextDim)))
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final ranking = _gradeService.getCourseRanking(
                        course.id, course.attendeeIds);
                    final rankMap = {for (final r in ranking) r.attendeeId: r.rank};
                    final mods = _filters.modules.isEmpty
                        ? typeInfo.modules
                        : typeInfo.modules
                            .where((m) => _filters.modules.contains(m.number))
                            .toList();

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

                    // Desktop: la tabella riempie la larghezza; se i moduli
                    // non entrano, scrollbar orizzontale sempre visibile in basso.
                    final minW = 32 + 130 + 64.0 * (mods.length + 1) + 48;
                    final tableW =
                        constraints.maxWidth > minW ? constraints.maxWidth : minW;
                    return Scrollbar(
                      controller: _hCtrl,
                      thumbVisibility: true,
                      child: SingleChildScrollView(
                      controller: _hCtrl,
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                      width: tableW,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Table(
                          border: TableBorder.all(color: kBorder, width: 0.5),
                          defaultColumnWidth: const FlexColumnWidth(1),
                          columnWidths: const {
                            0: FixedColumnWidth(32),   // Pos.
                            1: FlexColumnWidth(2),     // Nome
                          },
                          children: [
                            TableRow(
                              decoration: const BoxDecoration(color: kSurface),
                              children: [
                                _cell('#', header: true),
                                _cell('Frequentatore', header: true),
                                ...mods.map((m) => Tooltip(
                                  message: 'M${m.displayCode} - ${m.name}',
                                  child: _cell('M${m.displayCode}', header: true),
                                )),
                                _cell('Media', header: true),
                              ],
                            ),
                            ...attendees.where((a) {
                              if (!_filters.isActive) return true;
                              return mods.any((m) {
                                final s = filteredSummary(
                                    a.id, m.number, m.assessmentCount);
                                return s != null && s.hasGrades;
                              });
                            }).map((a) {
                              final summary =
                                  _gradeService.getAttendeeSummary(course.id, a.id);
                              final gradScore = _gradeService.getGraduationScore(course.id, a.id);
                              final hasAny = mods.any((m) {
                                final s = _filters.isActive
                                    ? filteredSummary(
                                        a.id, m.number, m.assessmentCount)
                                    : summary[m.number];
                                return s != null && s.hasGrades;
                              });
                              final pos = rankMap[a.id];

                              return TableRow(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: Text(
                                      pos != null ? '$pos°' : '—',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                          color: kTextDim, fontSize: 10),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 4),
                                    child: Text(a.fullName,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            color: kText, fontSize: 11)),
                                  ),
                                  ...mods.map((m) {
                                    final s = _filters.isActive
                                        ? filteredSummary(
                                            a.id, m.number, m.assessmentCount)
                                        : summary[m.number];
                                    return TableCell(
                                      child: InkWell(
                                        onTap: () => s == null || !s.hasGrades
                                            ? _gradeDialog(course, a.id, m)
                                            : _moduleGradesDialog(course, a.id, a.fullName, m),
                                        child: Container(
                                          padding: const EdgeInsets.all(4),
                                          alignment: Alignment.center,
                                          child: s == null || !s.hasGrades
                                              ? const Icon(Icons.add,
                                                  color: kBorder, size: 12)
                                              : Column(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Text(
                                                      s.weightedAverage
                                                          .toStringAsFixed(1),
                                                      style: TextStyle(
                                                        color: s.isPassing
                                                            ? kAccent
                                                            : kError,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 11,
                                                      ),
                                                    ),
                                                    if (s.hasFailing)
                                                      const Icon(Icons.warning,
                                                          color: kWarning,
                                                          size: 8),
                                                  ],
                                                ),
                                        ),
                                      ),
                                    );
                                  }),
                                  Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: !hasAny
                                        ? const Text('—',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                                color: kTextDim, fontSize: 11))
                                        : Text(
                                            gradScore.toStringAsFixed(2),
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: gradScore >= 22.5
                                                  ? kAccent
                                                  : kError,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                            ),
                                          ),
                                  ),
                                ],
                              );
                            }),
                          ],
                        ),
                      ),
                      ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _cell(String text, {bool header = false}) => Padding(
    padding: const EdgeInsets.all(8),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: header ? kText : kTextDim,
        fontWeight: header ? FontWeight.bold : FontWeight.normal,
        fontSize: 11,
      ),
    ),
  );
}
