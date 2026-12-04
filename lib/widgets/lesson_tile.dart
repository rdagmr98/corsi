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
/// Con `featured: true` (usato per "Oggi") mostra una card più ricca con foto
/// di copertina a tutta larghezza e argomento subito visibile.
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

  /// Materiale: foto di copertina del sottomodulo; un tocco sulla foto apre il
  /// PDF con [openPdf] (path nel repo dati, titolo). Senza, un box del colore
  /// del modulo.
  final MaterialIndex? index;
  final void Function(String path, String title)? openPdf;

  LessonDescriber(
    Iterable<ScheduledLesson> lessons, {
    this.showCourse = false,
    this.index,
    this.openPdf,
  }) {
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

  Widget tile(ScheduledLesson l, {Widget? action, bool featured = false}) {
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
      topic =
          _subNames['$cid|${_norm(topic)}'] ?? _subNames['$cid|$nc'] ?? topic;
    }
    final courseColor = _courseColors[cid];
    final modColor = moduleColor(l.moduleNumber);
    final modLabel = 'M${_refService.moduleLabel(l.moduleNumber)}';
    final typeColor = l.isTheory ? kPrimary : kAccent;
    final typeWord = l.isTheory ? 'Teoria' : 'Pratica';
    final slotLabel = l.timeSlot > 0 ? '${l.timeSlot}ª ora' : 'Recupero';
    final timeStr = slotTime != null ? '${slotTime.start}–${slotTime.end}' : null;
    final head = [slotLabel, if (timeStr != null) timeStr].join(' · ');

    final c = _courses[cid];
    final pdf = c == null
        ? null
        : index?.pdfFor(
            [c.courseTypeId, if (c.extensionTypeId != null) c.extensionTypeId!],
            l.submoduleCode,
          );
    final same = pdf == null ? null : index!.same['${pdf.$1}/${pdf.$2}.pdf'];
    final canOpenPdf = pdf != null && openPdf != null;
    void handleOpenPdf() => openPdf!(
          'materiale/${pdf!.$1}/${pdf.$2}.pdf',
          '${l.submoduleCode}  $topic',
        );

    if (featured) {
      return _featuredCard(
        l: l,
        cid: cid,
        modColor: modColor,
        modLabel: modLabel,
        typeColor: typeColor,
        typeWord: typeWord,
        courseColor: courseColor,
        slotLabel: slotLabel,
        timeStr: timeStr,
        topic: topic,
        hoursStr: hoursStr,
        same: same,
        onOpenPdf: canOpenPdf ? handleOpenPdf : null,
        action: action,
      );
    }

    Widget photo = ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 64,
        height: 48,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CoverPhoto(same, modColor, modLabel, size: 14),
            if (canOpenPdf)
              Positioned(
                right: 3,
                bottom: 3,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: kBg.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Icon(
                    Icons.menu_book_rounded,
                    color: kPrimary,
                    size: 11,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (canOpenPdf) {
      photo = Tooltip(
        message: 'Apri il materiale',
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: handleOpenPdf,
          child: photo,
        ),
      );
    }

    return Card(
      key: ValueKey(l.id),
      color: kCard,
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: (courseColor ?? modColor).withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: 3, color: modColor),
          // Riga compatta (ora, orario, modulo); il resto al tap.
          ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            iconColor: kTextDim,
            collapsedIconColor: kTextDim,
            tilePadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            leading: photo,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        head,
                        style: const TextStyle(
                          color: kText,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    l.confirmed
                        ? const Icon(Icons.check_circle, color: kAccent, size: 18)
                        : const Icon(Icons.schedule, color: kTextDim, size: 18),
                  ],
                ),
                if (showCourse && _courses[cid] != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    _courses[cid]!.title,
                    style: TextStyle(
                      color: courseColor ?? kText,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: modColor.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: modColor.withValues(alpha: 0.55),
                        ),
                      ),
                      child: Text(
                        modLabel,
                        style: TextStyle(
                          color: modColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (l.submoduleCode.isNotEmpty)
                      Text(
                        l.submoduleCode,
                        style: const TextStyle(
                          color: kText,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    Text(
                      typeWord,
                      style: TextStyle(
                        color: typeColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            children: [
              Container(
                height: 1,
                color: kBorder.withValues(alpha: 0.6),
                margin: const EdgeInsets.only(bottom: 8),
              ),
              if (courseColor != null && !showCourse) ...[
                Text(
                  _courses[cid]?.title ?? '',
                  style: TextStyle(
                    color: courseColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 2),
              ],
              Text(
                topic,
                style: const TextStyle(
                  color: kText,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _metaChip(hoursStr, color: kText),
                  if (l.taskId != null)
                    _metaChip(
                      'Task ${_taskNames['$cid|${l.taskId}'] ?? l.taskId}',
                      color: kText.withValues(alpha: 0.85),
                    ),
                ],
              ),
            ],
          ),
          if (action != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: action,
            ),
        ],
      ),
    );
  }

  Widget _featuredCard({
    required ScheduledLesson l,
    required String cid,
    required Color modColor,
    required String modLabel,
    required Color typeColor,
    required String typeWord,
    required Color? courseColor,
    required String slotLabel,
    required String? timeStr,
    required String topic,
    required String hoursStr,
    required String? same,
    required VoidCallback? onOpenPdf,
    required Widget? action,
  }) {
    final banner = SizedBox(
      height: 128,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CoverPhoto(same, modColor, modLabel, size: 30),
          // Sfumatura scura per leggibilità di badge e orario sopra qualsiasi foto.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.42, 1.0],
                colors: [
                  Colors.black.withValues(alpha: 0.42),
                  Colors.black.withValues(alpha: 0.14),
                  Colors.black.withValues(alpha: 0.84),
                ],
              ),
            ),
          ),
          Positioned(
            top: 8,
            left: 10,
            right: 10,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: kBg.withValues(alpha: 0.84),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: modColor.withValues(alpha: 0.9),
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: modColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                l.submoduleCode.isNotEmpty
                                    ? '$modLabel · ${l.submoduleCode}'
                                    : modLabel,
                                style: const TextStyle(
                                  color: kText,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: kBg.withValues(alpha: 0.84),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: typeColor.withValues(alpha: 0.75),
                          ),
                        ),
                        child: Text(
                          typeWord,
                          style: TextStyle(
                            color: typeColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: kBg.withValues(alpha: 0.84),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: (l.confirmed ? kAccent : kBorder)
                          .withValues(alpha: 0.8),
                    ),
                  ),
                  child: Icon(
                    l.confirmed ? Icons.check_circle : Icons.schedule,
                    color: l.confirmed ? kAccent : kTextDim,
                    size: 16,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 10,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        slotLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                        ),
                      ),
                      if (timeStr != null)
                        Text(
                          timeStr,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
                if (onOpenPdf != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: kPrimary.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.menu_book_rounded,
                          color: Colors.white,
                          size: 13,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'PDF',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onOpenPdf != null)
            Positioned.fill(
              child: Tooltip(
                message: 'Apri il materiale',
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(onTap: onOpenPdf),
                ),
              ),
            ),
        ],
      ),
    );

    return Card(
      key: ValueKey(l.id),
      color: kCard,
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kCardRadius),
        side: BorderSide(
          color: (courseColor ?? modColor).withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: kAccentBarHeight, color: modColor),
          banner,
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showCourse && _courses[cid] != null) ...[
                  Text(
                    _courses[cid]!.title,
                    style: TextStyle(
                      color: courseColor ?? modColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                Text(
                  topic,
                  style: const TextStyle(
                    color: kText,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _metaChip(hoursStr, color: kText),
                    if (l.taskId != null)
                      _metaChip(
                        'Task ${_taskNames['$cid|${l.taskId}'] ?? l.taskId}',
                        color: kText.withValues(alpha: 0.88),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (action != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: action,
            ),
        ],
      ),
    );
  }

  Widget _metaChip(String label, {required Color color}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: kBorder),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
}
