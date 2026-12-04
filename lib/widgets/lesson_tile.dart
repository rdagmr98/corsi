import 'package:flutter/material.dart';
import '../models/course_models.dart';
import '../models/reference_models.dart';
import '../models/schedule_models.dart';
import '../services/course_service.dart';
import '../services/material_index.dart';
import '../services/reference_service.dart';
import '../services/schedule_service.dart';
import '../theme.dart';
import 'cover_photo.dart';

/// Righe lezione (istruttore e frequentatore): compatte con numero dell'ora, orario e
/// modulo; al tap argomento per esteso e avanzamento "T n/tot h" del sottomodulo.
class LessonDescriber {
  final _scheduleService = ScheduleService();
  final _refService = ReferenceService();
  final _courses = <String, Course?>{};
  final _types = <String, CourseTypeInfo?>{};
  final _courseColors = <String, Color>{};
  final _ordinals = <String, int>{};
  final _schedTotals = <String, int>{}; // corso|T/P|sottomodulo → ore calendarizzate
  final _plan = <String, int>{}; // corso|T/P|sottomodulo → monte ore del programma
  final _subNames = <String, String>{}; // corso|sottomodulo → nome
  final _taskNames = <String, String>{}; // corso|task → nome

  static String _norm(String code) => ScheduleService.normalizeSubCode(code);

  /// Corso nella riga compatta: l'istruttore insegna in più corsi, il frequentatore
  /// vede solo il corso scelto in home.
  final bool showCourse;

  /// Materiale: foto di copertina del sottomodulo a sinistra della lezione; un
  /// tocco sulla foto apre il PDF con [openPdf] (path nel repo dati, titolo).
  /// Senza, un box del colore del modulo.
  final MaterialIndex? index;
  final void Function(String path, String title)? openPdf;

  LessonDescriber(Iterable<ScheduledLesson> lessons, {this.showCourse = false, this.index, this.openPdf}) {
    final courseService = CourseService();
    final ids = lessons.map((l) => l.courseId).toSet().toList()..sort();
    const palette = [kPrimary, kAccent, kWarning, Colors.purple, Colors.teal];
    for (var i = 0; i < ids.length; i++) {
      final cid = ids[i];
      if (ids.length > 1) _courseColors[cid] = palette[i % palette.length];
      final c = _courses[cid] = courseService.findById(cid);
      // Tipo effettivo (base + estensione MIL/MAML), altrimenti i moduli
      // dell'estensione restano senza monte ore.
      final type = _types[cid] = c == null
          ? null
          : _refService.getEffectiveCourseType(c.courseTypeId, c.extensionTypeId, c.mamlCombinationId);
      final sorted = _scheduleService.getLessonsForCourse(cid).where((l) => l.timeSlot > 0).toList()
        ..sort((a, b) {
          final dc = a.date.compareTo(b.date);
          return dc != 0 ? dc : a.timeSlot.compareTo(b.timeSlot);
        });
      for (final l in sorted) {
        final k = '$cid|${l.isTheory ? 'T' : 'P'}|${_norm(l.submoduleCode)}';
        _ordinals[l.id] = _schedTotals[k] = (_schedTotals[k] ?? 0) + 1;
      }
      for (final m in type?.modules ?? <ModuleInfo>[]) {
        for (final s in m.submodules) {
          final nc = _norm(s.code);
          _subNames['$cid|$nc'] = s.name;
          _plan['$cid|T|$nc'] = (_plan['$cid|T|$nc'] ?? 0) + s.theoryHours;
          _plan['$cid|P|$nc'] = (_plan['$cid|P|$nc'] ?? 0) + s.practicalHours;
          for (final t in s.practicalTasks) {
            if (t.name.isNotEmpty) _taskNames['$cid|${t.id}'] = t.name;
          }
        }
      }
    }
  }

  Widget tile(ScheduledLesson l, {Widget? action}) {
    final cid = l.courseId;
    final nc = _norm(l.submoduleCode);
    final typeLabel = l.isTheory ? 'T' : 'P';
    final plan = _plan['$cid|$typeLabel|$nc'] ?? 0;
    // Senza monte ore nel programma il totale è quanto calendarizzato.
    final total = plan > 0 ? plan : (_schedTotals['$cid|$typeLabel|$nc'] ?? 0);
    final ord = _ordinals[l.id];
    // Ore oltre il piano = recuperi: il contatore non supera il piano.
    final hoursStr = ord == null
        ? typeLabel
        : '$typeLabel ${ord > total ? total : ord}/$total h${ord > total ? ' (rec.)' : ''}';
    final slotTime = _types[cid]
        ?.schedule
        .slotsForWeekday(l.date.weekday)
        .where((t) => t.slot == l.timeSlot)
        .firstOrNull;
    var topic = l.topic;
    if (RegExp(r'^\d').hasMatch(topic) && topic.contains('.')) {
      topic = _subNames['$cid|${_norm(topic)}'] ?? _subNames['$cid|$nc'] ?? topic;
    }
    final courseColor = _courseColors[cid];
    final head = [
      if (l.timeSlot > 0) '${l.timeSlot}ª ora' else 'Recupero',
      if (slotTime != null) '${slotTime.start}–${slotTime.end}',
    ].join(' · ');
    final module = [
      'M${_refService.moduleLabel(l.moduleNumber)}',
      if (l.submoduleCode.isNotEmpty) l.submoduleCode,
      l.isTheory ? 'Teoria' : 'Pratica',
    ].join(' · ');
    const detailStyle = TextStyle(color: kTextDim, fontSize: 12);
    final c = _courses[cid];
    final pdf = c == null
        ? null
        : index?.pdfFor([c.courseTypeId, if (c.extensionTypeId != null) c.extensionTypeId!], l.submoduleCode);
    Widget photo = ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: 60,
        height: 42,
        child: CoverPhoto(pdf == null ? null : index!.same['${pdf.$1}/${pdf.$2}.pdf'], moduleColor(l.moduleNumber),
            'M${_refService.moduleLabel(l.moduleNumber)}',
            size: 13),
      ),
    );
    if (pdf != null && openPdf != null) {
      photo = Tooltip(
        message: 'Apri il materiale',
        child: InkWell(
          onTap: () => openPdf!('materiale/${pdf.$1}/${pdf.$2}.pdf', '${l.submoduleCode}  $topic'),
          child: photo,
        ),
      );
    }

    return Card(
      key: ValueKey(l.id),
      color: kCard,
      margin: const EdgeInsets.only(bottom: 6),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: courseColor?.withValues(alpha: 0.6) ?? kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Riga compatta (ora, orario, modulo); il resto al tap.
          ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            iconColor: kTextDim,
            collapsedIconColor: kTextDim,
            tilePadding: const EdgeInsets.symmetric(horizontal: 12),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            leading: photo,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(head,
                          style: const TextStyle(color: kText, fontSize: 13, fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 6),
                    l.confirmed
                        ? const Icon(Icons.check_circle, color: kAccent, size: 18)
                        : const Icon(Icons.schedule, color: kTextDim, size: 18),
                  ],
                ),
                const SizedBox(height: 2),
                if (showCourse && _courses[cid] != null)
                  Text(_courses[cid]!.title,
                      style: TextStyle(color: courseColor ?? kText, fontWeight: FontWeight.bold, fontSize: 11)),
                Text.rich(
                  TextSpan(children: [
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Container(
                        width: 8,
                        height: 8,
                        margin: const EdgeInsets.only(right: 5),
                        decoration: BoxDecoration(color: moduleColor(l.moduleNumber), shape: BoxShape.circle),
                      ),
                    ),
                    TextSpan(text: module),
                  ]),
                  style: const TextStyle(color: kTextDim, fontSize: 11),
                ),
              ],
            ),
            children: [
              if (courseColor != null && !showCourse)
                Text(_courses[cid]?.title ?? '',
                    style: TextStyle(color: courseColor, fontWeight: FontWeight.bold, fontSize: 11)),
              Text(topic, style: const TextStyle(color: kText, fontSize: 13, fontWeight: FontWeight.w500)),
              const SizedBox(height: 2),
              Text(hoursStr, style: detailStyle),
              if (l.taskId != null) Text('Task ${_taskNames['$cid|${l.taskId}'] ?? l.taskId}', style: detailStyle),
            ],
          ),
          if (action != null)
            Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 10), child: action),
        ],
      ),
    );
  }
}
