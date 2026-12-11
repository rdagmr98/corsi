import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../models/course_models.dart';
import '../models/grade_models.dart';
import '../models/reference_models.dart';
import '../models/schedule_models.dart';
import '../services/grade_service.dart';
import '../services/reference_service.dart';
import '../services/schedule_service.dart';
import '../services/user_service.dart';
import '../theme.dart';
import '../utils/snackbar.dart';
import 'status_card.dart';

/// Verifiche pianificate del corso e voti di grades.json abbinati
/// (`matchGrades`): unico calcolo per planner e riepilogo.
({List<SlotNote> checks, Map<String, List<Grade>> byCheck, Map<String, List<Grade>> orphans})
    courseChecks(String courseId) {
  final checks = ScheduleService()
      .getNotesForCourse(courseId)
      .where((n) => n.isAssessment)
      .toList();
  final gs = GradeService();
  final graded = {for (final g in gs.getGradesForCourse(courseId)) g.attendeeId};
  final m = matchGrades(
      [for (final id in graded) ...gs.getAttendeeSummary(courseId, id).values], checks);
  return (checks: checks, byCheck: m.byCheck, orphans: m.orphans);
}

/// Verifica conclusa: giorno passato, oppure oggi dopo la fine della sua ora
/// (riga Rec. e fuori orario: dal giorno dopo).
bool checkConcluded(SlotNote c, ScheduleTemplate? t, DateTime now) {
  final day = DateTime(c.date.year, c.date.month, c.date.day);
  final today = DateTime(now.year, now.month, now.day);
  if (day != today) return day.isBefore(today);
  final end = t
      ?.slotsForWeekday(day.weekday)
      .where((s) => s.slot == c.timeSlot)
      .firstOrNull
      ?.end
      .split(':');
  return end != null && now.hour * 60 + now.minute >= int.parse(end[0]) * 60 + int.parse(end[1]);
}

/// Verifiche concluse senza nessun voto registrato, dalla più vecchia.
List<SlotNote> ungradedChecks(String courseId, ScheduleTemplate? t, [DateTime? now]) {
  final m = courseChecks(courseId);
  return m.checks
      .where((c) => !m.byCheck.containsKey(c.id) && checkConcluded(c, t, now ?? DateTime.now()))
      .toList()
    ..sort((a, b) => a.date.compareTo(b.date));
}

/// Inserimento voti di una verifica pianificata: scrive in grades.json come la
/// sezione Voti, con la data della verifica. Propone solo chi deve ancora
/// sostenere quel tentativo, così il voto si abbina a questa verifica.
/// Campo vuoto = assente, nessun voto. true se ha salvato.
Future<bool> showCheckGradesDialog(BuildContext context,
    {required Course course, required SlotNote check, required String enteredBy}) async {
  final gs = GradeService();
  final users = UserService();
  final type = AssessmentTypeExt.fromString(check.assessment!);
  final ids = check.attendeeIds.isEmpty ? course.attendeeIds : check.attendeeIds;
  final due = [
    for (final id in ids)
      if (isDueFor(gs.getAttendeeSummary(course.id, id)[check.moduleNumber], check.assessment!,
          check.number, check.attempt))
        id
  ]..sort((a, b) =>
      (users.findById(a)?.fullName ?? '').compareTo(users.findById(b)?.fullName ?? ''));
  final ctrls = {for (final id in due) id: TextEditingController()};
  double? parse(String t) {
    final v = double.tryParse(t.trim().replaceAll(',', '.'));
    return v == null || v < 0 || v > 30 ? null : v;
  }

  var saving = false;
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setDlg) {
      final filled = ctrls.entries.where((e) => e.value.text.trim().isNotEmpty);
      final valid = filled.isNotEmpty && filled.every((e) => parse(e.value.text) != null);
      return AlertDialog(
        backgroundColor: kCard,
        title: Text('Voti – ${check.text} · ${DateFormat('dd/MM/yyyy').format(check.date)}',
            style: const TextStyle(color: kText, fontSize: 14)),
        content: SizedBox(
          width: wideDialogW(ctx, 420),
          child: due.isEmpty
              ? const Text('Nessun frequentatore deve ancora sostenere questa prova.',
                  style: TextStyle(color: kTextDim, fontSize: 12))
              : SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('Voto in trentesimi. Lascia vuoto chi era assente.',
                        style: TextStyle(color: kTextDim, fontSize: 12)),
                    const SizedBox(height: 8),
                    for (final id in due)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(children: [
                          Expanded(
                            child: Text(users.findById(id)?.fullName ?? '?',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: kText, fontSize: 13)),
                          ),
                          SizedBox(
                            width: 90,
                            child: TextField(
                              controller: ctrls[id],
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              style: const TextStyle(color: kText, fontSize: 13),
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: '0-30',
                                errorText: ctrls[id]!.text.trim().isEmpty ||
                                        parse(ctrls[id]!.text) != null
                                    ? null
                                    : '0-30',
                              ),
                              onChanged: (_) => setDlg(() {}),
                            ),
                          ),
                        ]),
                      ),
                  ]),
                ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          FilledButton(
            onPressed: !valid || saving
                ? null
                : () async {
                    setDlg(() => saving = true);
                    try {
                      await gs.addGrades(
                        courseId: course.id,
                        scores: {for (final e in filled) e.key: parse(e.value.text)!},
                        moduleNumber: check.moduleNumber,
                        type: type,
                        accertamentoNumber: check.number,
                        enteredBy: enteredBy,
                        date: check.date,
                      );
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    } catch (e) {
                      setDlg(() => saving = false);
                      showAppError('Voti non salvati: $e');
                    }
                  },
            child: const Text('Salva voti'),
          ),
        ],
      );
    }),
  );
  for (final c in ctrls.values) {
    c.dispose();
  }
  return saved ?? false;
}

/// Avviso al direttore: verifiche concluse dei suoi corsi ancora senza voti.
class UngradedChecksNotice extends StatefulWidget {
  const UngradedChecksNotice({super.key, required this.courses, required this.userId});
  final List<Course> courses;
  final String userId;

  @override
  State<UngradedChecksNotice> createState() => _UngradedChecksNoticeState();
}

class _UngradedChecksNoticeState extends State<UngradedChecksNotice> {
  @override
  Widget build(BuildContext context) {
    final items = [
      for (final course in widget.courses)
        for (final c in ungradedChecks(
            course.id,
            ReferenceService()
                .getEffectiveCourseType(
                    course.courseTypeId, course.extensionTypeId, course.mamlCombinationId)
                ?.schedule))
          (course, c),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return NoticeCard(
      icon: Icons.fact_check_outlined,
      color: kWarning,
      title: items.length == 1 ? 'Voti da inserire' : 'Voti da inserire: ${items.length} prove',
      text: 'Prove concluse senza voti registrati.',
      child: Column(children: [
        for (final (course, c) in items)
          Row(children: [
            Expanded(
              child: Text(
                  '${c.text} · ${DateFormat('dd/MM').format(c.date)}'
                  '${widget.courses.length > 1 ? ' · ${course.title}' : ''}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kText, fontSize: 13)),
            ),
            TextButton(
              onPressed: () async {
                if (await showCheckGradesDialog(context,
                    course: course, check: c, enteredBy: widget.userId)) {
                  setState(() {});
                }
              },
              child: const Text('Inserisci'),
            ),
          ]),
      ]),
    );
  }
}
