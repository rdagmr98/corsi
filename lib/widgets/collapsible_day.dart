import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/schedule_models.dart';
import '../services/reference_service.dart';
import '../theme.dart';
import 'lesson_tile.dart';
import 'status_card.dart';

/// Giorno delle prossime lezioni (home istruttore e frequentatore): ore
/// consecutive uguali in un blocco; giorno senza lezioni = la nota (es. ponte)
/// come riepilogo.
Widget lessonDay(
  String day,
  List<ScheduledLesson> lessons,
  List<SlotNote> notes,
  LessonDescriber describer, {
  required bool expanded,
  required VoidCallback onToggle,
}) {
  final refs = ReferenceService();
  final modules =
      lessons.map((l) => 'M${refs.moduleLabel(l.moduleNumber)}').toSet();
  final n = lessons.length;
  return CollapsibleDay(
    date: DateTime.parse(day),
    summary: n == 0
        ? notes.map((x) => x.text).toSet().join(' · ')
        : '$n ${n == 1 ? 'ora' : 'ore'} · ${modules.join(' · ')}',
    hasNotes: n > 0 && notes.isNotEmpty,
    expanded: expanded,
    onToggle: onToggle,
    children: n == 0
        ? const []
        : [
            if (notes.isNotEmpty) notesRow(notes),
            for (final g in groupLessonBlocks(lessons)) describer.block(g),
          ],
  );
}

/// Note del direttore del giorno, una riga nella card.
Widget notesRow(List<SlotNote> notes) => Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child:
                Icon(Icons.sticky_note_2_outlined, color: kTextDim, size: 16),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(notes.map((n) => n.text).toSet().join(' · '),
                style: const TextStyle(color: kText, fontSize: 14)),
          ),
        ],
      ),
    );

/// Giorno del calendario mobile: riga (data e riepilogo) dentro la card delle
/// prossime lezioni; al tap apre sotto le lezioni del giorno.
class CollapsibleDay extends StatelessWidget {
  final DateTime date;
  final String summary;
  final bool hasNotes;
  final bool allConfirmed;
  final bool expanded;
  final VoidCallback onToggle;
  final List<Widget> children;

  const CollapsibleDay({
    super.key,
    required this.date,
    required this.summary,
    required this.expanded,
    required this.onToggle,
    required this.children,
    this.hasNotes = false,
    this.allConfirmed = false,
  });

  static String _cap(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  @override
  Widget build(BuildContext context) {
    final canOpen = children.isNotEmpty;
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_cap(DateFormat('EEEE d MMMM', 'it').format(date)),
                    style: mainTextStyle),
                if (summary.isNotEmpty) Text(summary, style: dimTextStyle),
              ],
            ),
          ),
          if (hasNotes)
            const Padding(
              padding: EdgeInsets.only(left: 6),
              child:
                  Icon(Icons.sticky_note_2_outlined, color: kTextDim, size: 16),
            ),
          if (allConfirmed)
            const Padding(
              padding: EdgeInsets.only(left: 6),
              child: Icon(Icons.check_circle, color: kAccent, size: 16),
            ),
          if (canOpen)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Icon(expanded ? Icons.expand_less : Icons.expand_more,
                  color: kTextDim, size: 20),
            ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        canOpen ? InkWell(onTap: onToggle, child: header) : header,
        if (expanded && canOpen)
          for (final c in children) ...[
            const Divider(height: 1, thickness: 1, color: kBorder, indent: 14),
            c,
          ],
      ],
    );
  }
}
