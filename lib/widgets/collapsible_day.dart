import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../theme.dart';

/// Giorno del calendario mobile: riga con badge data e riepilogo che al tap
/// apre le lezioni del giorno.
class CollapsibleDay extends StatelessWidget {
  final DateTime date;
  final bool isToday;
  final Color accent;
  final String summary;
  final bool hasNotes;
  final bool allConfirmed;
  final bool expanded;
  final VoidCallback onToggle;
  final List<Widget> children;

  const CollapsibleDay({
    super.key,
    required this.date,
    required this.isToday,
    required this.accent,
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
    final past = !isToday && date.isBefore(DateTime.now());
    final active = isToday || expanded;
    final dayNum = DateFormat('d', 'it').format(date);
    final monthShort = DateFormat('MMM', 'it').format(date).toUpperCase();
    final fullLabel = _cap(DateFormat('EEEE d MMMM', 'it').format(date));
    final badgeFg = accent == kWarning ? Colors.black : Colors.white;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: expanded ? kCardAlt : kCard,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: active ? accent.withValues(alpha: 0.55) : kBorder,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                child: Row(
                  children: [
                    Container(
                      constraints: const BoxConstraints(minWidth: 46),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: isToday
                            ? accent
                            : accent.withValues(alpha: past ? 0.08 : 0.16),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: accent.withValues(alpha: past ? 0.2 : 0.45),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            dayNum,
                            style: TextStyle(
                              color: isToday
                                  ? badgeFg
                                  : (past ? kTextDim : kText),
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              height: 1.05,
                            ),
                          ),
                          Text(
                            monthShort,
                            style: TextStyle(
                              color: isToday
                                  ? badgeFg
                                  : (past ? kTextDim : accent),
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              height: 1.15,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (isToday)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'OGGI',
                                    style: TextStyle(
                                      color: badgeFg,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              Text(
                                fullLabel,
                                style: TextStyle(
                                  color: past ? kTextDim : kText,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                          if (summary.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              summary,
                              style: TextStyle(
                                color: past
                                    ? kTextDim
                                    : kText.withValues(alpha: 0.78),
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (hasNotes)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: kWarning.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Icon(
                            Icons.sticky_note_2_outlined,
                            color: kWarning,
                            size: 14,
                          ),
                        ),
                      ),
                    if (allConfirmed)
                      const Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: Icon(
                          Icons.check_circle,
                          color: kAccent,
                          size: 17,
                        ),
                      ),
                    const SizedBox(width: 4),
                    Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                      color: active ? accent : kTextDim,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded)
            Container(
              margin: const EdgeInsets.only(top: 8, left: 6),
              padding: const EdgeInsets.only(left: 10),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(
                    color: accent.withValues(alpha: 0.35),
                    width: 2,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
        ],
      ),
    );
  }
}
