import 'package:flutter/material.dart';
import '../theme.dart';

/// Stile mobile istruttore/frequentatore: una superficie sola (kCard, bordo
/// kBorder, raggio 12), colore solo per lo stato, testo a tre livelli.
const sectionTitleStyle =
    TextStyle(color: kText, fontSize: 17, fontWeight: FontWeight.w600);
const mainTextStyle =
    TextStyle(color: kText, fontSize: 14, fontWeight: FontWeight.w500);
const dimTextStyle = TextStyle(color: kTextDim, fontSize: 12);
const rowDivider = Divider(height: 1, thickness: 1, color: kBorder);

/// Card piatta delle schermate mobile; con [onTap] tutta tappabile.
class PlainCard extends StatelessWidget {
  const PlainCard({
    super.key,
    required this.child,
    this.onTap,
    this.margin = EdgeInsets.zero,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets margin;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final body = Padding(padding: padding, child: child);
    return Card(
      color: kCard,
      elevation: 0,
      margin: margin,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: kBorder),
      ),
      child: onTap == null ? body : InkWell(onTap: onTap, child: body),
    );
  }
}

/// Unica etichetta a pillola ammessa: lo stato GO / NO GO.
class GoBadge extends StatelessWidget {
  const GoBadge(this.label, this.color, {super.key});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.7)),
        ),
        child: Text(label,
            style: TextStyle(
                color: color, fontSize: 11, fontWeight: FontWeight.w700)),
      );
}

/// Pallino 8 px del colore del modulo, accanto al codice.
Widget moduleDot(int module) => Container(
      width: 8,
      height: 8,
      margin: const EdgeInsets.only(right: 6),
      decoration:
          BoxDecoration(color: moduleColor(module), shape: BoxShape.circle),
    );

/// Card di stato della home (currency istruttore, presenze e voti del
/// frequentatore), tutta tappabile: titolo, numero, periodo, riga di stato.
class StatusCard extends StatelessWidget {
  const StatusCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.footer,
    required this.color,
    required this.onTap,
    this.badge,
    this.valueColor = kText,
  });

  final String title;
  final String subtitle;
  final String value;
  final String footer;

  /// Colore della riga di stato ([footer]) e del [badge].
  final Color color;
  final VoidCallback onTap;
  final String? badge;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return PlainCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Una parola sola: si riduce invece di spezzarsi a metà.
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(title, style: mainTextStyle),
                ),
              ),
              const Icon(Icons.chevron_right, color: kTextDim, size: 18),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: TextStyle(
                      color: valueColor,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                    ),
                  ),
                ),
              ),
              if (badge != null) ...[
                const SizedBox(width: 6),
                GoBadge(badge!, color),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: dimTextStyle),
          Text(footer, style: dimTextStyle.copyWith(color: color)),
        ],
      ),
    );
  }
}
