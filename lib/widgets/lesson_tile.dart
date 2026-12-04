import 'dart:math' as math;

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
import 'status_card.dart';

/// Ore consecutive (per timeSlot) della stessa lezione: stesso giorno, corso,
/// sottomodulo, teoria/pratica e task. Ogni gruppo in ordine di ora; i gruppi
/// nell'ordine della loro prima ora. Le ore di recupero (slot 0) restano sole.
List<List<ScheduledLesson>> groupLessonBlocks(
    Iterable<ScheduledLesson> lessons) {
  final sorted = lessons.toList()
    ..sort((a, b) {
      final d = a.date.compareTo(b.date);
      return d != 0 ? d : a.timeSlot.compareTo(b.timeSlot);
    });
  bool sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
  final groups = <List<ScheduledLesson>>[];
  for (final l in sorted) {
    final g = groups.where((g) {
      final p = g.last;
      return p.timeSlot > 0 &&
          p.timeSlot + 1 == l.timeSlot &&
          sameDay(p.date, l.date) &&
          p.courseId == l.courseId &&
          ScheduleService.normalizeSubCode(p.submoduleCode) ==
              ScheduleService.normalizeSubCode(l.submoduleCode) &&
          p.isTheory == l.isTheory &&
          p.taskId == l.taskId;
    }).firstOrNull;
    if (g == null) {
      groups.add([l]);
    } else {
      g.add(l);
    }
  }
  return groups;
}

/// Righe lezione (istruttore e frequentatore): miniatura della copertina (al
/// tocco il PDF), ora/orario, modulo e avanzamento "T n/tot h"; argomento
/// subito visibile con `featured` (Oggi), altrimenti al tap.
class LessonDescriber {
  final _scheduleService = ScheduleService();
  final _refService = ReferenceService();
  final _courses = <String, Course?>{};
  final _types = <String, CourseTypeInfo?>{};
  final _ordinals = <String, int>{};
  final _schedTotals =
      <String, int>{}; // corso|T/P|sottomodulo → ore calendarizzate
  final _plan =
      <String, int>{}; // corso|T/P|sottomodulo → monte ore del programma
  final _subNames = <String, String>{}; // corso|sottomodulo → nome
  final _taskNames = <String, String>{}; // corso|task → nome

  static String _norm(String code) => ScheduleService.normalizeSubCode(code);

  /// Corso nella riga: l'istruttore insegna in più corsi, il frequentatore
  /// vede solo il corso scelto in home.
  final bool showCourse;

  /// Materiale: foto di copertina del sottomodulo; un tocco sulla foto apre il
  /// PDF con [openPdf] (path nel repo dati, titolo).
  final MaterialIndex? index;
  final void Function(String path, String title)? openPdf;

  LessonDescriber(
    Iterable<ScheduledLesson> lessons, {
    this.showCourse = false,
    this.index,
    this.openPdf,
  }) {
    final courseService = CourseService();
    for (final cid in lessons.map((l) => l.courseId).toSet()) {
      final c = _courses[cid] = courseService.findById(cid);
      // Tipo effettivo (base + estensione MIL/MAML), altrimenti i moduli
      // dell'estensione restano senza monte ore.
      final type = _types[cid] = c == null
          ? null
          : _refService.getEffectiveCourseType(
              c.courseTypeId,
              c.extensionTypeId,
              c.mamlCombinationId,
            );
      final sorted = _scheduleService
          .getLessonsForCourse(cid)
          .where((l) => l.timeSlot > 0)
          .toList()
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

  Widget tile(ScheduledLesson l, {Widget? action}) =>
      block([l], action: action);

  /// Una riga per un gruppo di ore consecutive ([groupLessonBlocks]):
  /// "1ª–3ª ora · 08:20–11:40", contatore "T 4–6/10 h".
  Widget block(List<ScheduledLesson> g,
      {Widget? action, bool featured = false}) {
    final l = g.first;
    final last = g.last;
    final cid = l.courseId;
    final nc = _norm(l.submoduleCode);
    final tl = l.isTheory ? 'T' : 'P';
    final plan = _plan['$cid|$tl|$nc'] ?? 0;
    // Senza monte ore nel programma il totale è quanto calendarizzato.
    final total = plan > 0 ? plan : (_schedTotals['$cid|$tl|$nc'] ?? 0);
    final a = _ordinals[l.id];
    final b = _ordinals[last.id];
    // Ore oltre il piano = recuperi: il contatore non supera il piano.
    String hours = tl;
    if (a != null && b != null) {
      final from = math.min(a, total);
      final to = math.min(b, total);
      hours = '$tl ${from == to ? '$from' : '$from–$to'}/$total h'
          '${b > total ? ' (rec.)' : ''}';
    }
    final slots = _types[cid]?.schedule.slotsForWeekday(l.date.weekday);
    final t1 = slots?.where((t) => t.slot == l.timeSlot).firstOrNull;
    final t2 = slots?.where((t) => t.slot == last.timeSlot).firstOrNull;
    final head = [
      l.timeSlot <= 0
          ? 'Recupero'
          : g.length > 1
              ? '${l.timeSlot}ª–${last.timeSlot}ª ora'
              : '${l.timeSlot}ª ora',
      if (t1 != null && t2 != null) '${t1.start}–${t2.end}',
    ].join(' · ');
    var topic = l.topic;
    if (RegExp(r'^\d').hasMatch(topic) && topic.contains('.')) {
      topic =
          _subNames['$cid|${_norm(topic)}'] ?? _subNames['$cid|$nc'] ?? topic;
    }
    final modLabel = 'M${_refService.moduleLabel(l.moduleNumber)}';
    final c = _courses[cid];
    final pdf = c == null
        ? null
        : index?.pdfFor(
            [c.courseTypeId, if (c.extensionTypeId != null) c.extensionTypeId!],
            l.submoduleCode,
          );
    Widget thumb = ClipRRect(
      borderRadius: featured ? BorderRadius.zero : BorderRadius.circular(6),
      child: SizedBox(
        width: featured ? double.infinity : 72,
        height: featured ? 124 : 52,
        child: Stack(fit: StackFit.expand, children: [
          CoverPhoto(
            pdf == null ? null : index!.same['${pdf.$1}/${pdf.$2}.pdf'],
            moduleColor(l.moduleNumber),
            modLabel,
            size: featured ? 24 : 13,
          ),
          // Oggi: segnala in modo discreto che la foto apre il materiale PDF.
          if (featured && pdf != null && openPdf != null)
            Positioned(
              right: 10,
              bottom: 10,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                      color: Colors.white.withValues(alpha: 0.18)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.menu_book_outlined,
                        color: Colors.white, size: 13),
                    SizedBox(width: 4),
                    Text('PDF',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
        ]),
      ),
    );
    if (pdf != null && openPdf != null) {
      thumb = Tooltip(
        message: 'Apri il materiale',
        child: InkWell(
          borderRadius: featured ? BorderRadius.zero : BorderRadius.circular(6),
          onTap: () => openPdf!('materiale/${pdf.$1}/${pdf.$2}.pdf',
              '${l.submoduleCode}  $topic'),
          child: thumb,
        ),
      );
    }
    final task = l.taskId == null
        ? null
        : 'Task ${_taskNames['$cid|${l.taskId}'] ?? l.taskId}';

    return _LessonRow(
      key: ValueKey(l.id),
      thumb: thumb,
      head: head,
      course: showCourse ? c?.title : null,
      meta: Text.rich(
        TextSpan(children: [
          WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: moduleDot(l.moduleNumber)),
          TextSpan(
              text: [
                modLabel,
                if (l.submoduleCode.isNotEmpty) l.submoduleCode,
              ].join(' · '),
              style: TextStyle(
                  color: moduleColor(l.moduleNumber),
                  fontWeight: FontWeight.w600)),
          TextSpan(text: ' · $hours'),
        ]),
        style: dimTextStyle,
      ),
      details: [
        Text(
          topic,
          style: TextStyle(
            color: kText,
            fontSize: featured ? 15 : 14,
            fontWeight: featured ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        if (task != null) Text(task, style: dimTextStyle),
      ],
      confirmed: g.every((x) => x.confirmed),
      featured: featured,
      action: action,
    );
  }
}

class _LessonRow extends StatefulWidget {
  const _LessonRow({
    super.key,
    required this.thumb,
    required this.head,
    required this.course,
    required this.meta,
    required this.details,
    required this.confirmed,
    required this.featured,
    required this.action,
  });

  final Widget thumb;
  final String head;
  final String? course;
  final Widget meta;
  final List<Widget> details;
  final bool confirmed;
  final bool featured;
  final Widget? action;

  @override
  State<_LessonRow> createState() => _LessonRowState();
}

class _LessonRowState extends State<_LessonRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final showDetails = w.featured || _open;
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(w.head, style: mainTextStyle),
        if (w.course != null)
          Text(w.course!,
              style: dimTextStyle.copyWith(
                  color: kText, fontWeight: FontWeight.w500)),
        w.meta,
        if (showDetails) ...[
          const SizedBox(height: 4),
          ...w.details,
        ],
      ],
    );
    final check = w.confirmed
        ? const Padding(
            padding: EdgeInsets.only(left: 6, top: 2),
            child: Icon(Icons.check_circle, color: kAccent, size: 16),
          )
        : null;
    // Oggi: foto a banner a filo sopra, testo con padding sotto; altrimenti miniatura a sinistra.
    final row = w.featured
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              w.thumb,
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Expanded(child: texts), if (check != null) check],
                ),
              ),
            ],
          )
        : Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          w.thumb,
          const SizedBox(width: 12),
          Expanded(child: texts),
          if (check != null) check,
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Icon(_open ? Icons.expand_less : Icons.expand_more,
                color: kTextDim, size: 20),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        w.featured
            ? row
            : InkWell(onTap: () => setState(() => _open = !_open), child: row),
        if (w.action != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: w.action,
          ),
      ],
    );
  }
}
