import 'package:flutter/material.dart';
import '../theme.dart';

/// Stile mobile istruttore/frequentatore: una superficie sola (kCard, bordo
/// kBorder, raggio 12), colore solo per lo stato, testo a tre livelli.
const sectionTitleStyle =
    TextStyle(color: kText, fontSize: 20, fontWeight: FontWeight.w700);
const mainTextStyle =
    TextStyle(color: kText, fontSize: 14, fontWeight: FontWeight.w500);
const dimTextStyle = TextStyle(color: kTextDim, fontSize: 12);
const rowDivider = Divider(height: 1, thickness: 1, color: kBorder);

/// Card delle schermate mobile; con [accent] una leggera tinta di stato sul
/// fondo e sul bordo (solo per le card riepilogative).
class PlainCard extends StatelessWidget {
  const PlainCard({
    super.key,
    required this.child,
    this.onTap,
    this.accent,
    this.margin = EdgeInsets.zero,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget child;
  final VoidCallback? onTap;
  final Color? accent;
  final EdgeInsets margin;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final body = Padding(padding: padding, child: child);
    final bg = accent == null ? kCard : Color.lerp(kCard, accent, 0.07)!;
    final border =
        accent == null ? kBorder : accent!.withValues(alpha: 0.35);
    return Card(
      color: bg,
      elevation: 0,
      margin: margin,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: border),
      ),
      child: onTap == null ? body : InkWell(onTap: onTap, child: body),
    );
  }
}

/// Icona di un avviso: quadrato tinto nel colore dello stato.
Widget noticeIcon(IconData icon, Color color) => Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, size: 18, color: color),
    );

/// Avviso unico per tutta l'app (notifiche, questionari, prese visione,
/// backup, recuperi): card con tinta di stato, icona, titolo, testo e azione
/// a destra (o freccia se si tocca). [child] sotto, per pulsanti o elenchi.
class NoticeCard extends StatelessWidget {
  const NoticeCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.text,
    this.action,
    this.onTap,
    this.child,
    this.margin = EdgeInsets.zero,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? text;
  final Widget? action;
  final VoidCallback? onTap;
  final Widget? child;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) => PlainCard(
        accent: color,
        margin: margin,
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                noticeIcon(icon, color),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: kText,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (text != null) ...[
                        const SizedBox(height: 2),
                        Text(text!,
                            style: const TextStyle(
                                color: kTextDim, fontSize: 12.5, height: 1.3)),
                      ],
                    ],
                  ),
                ),
                if (action != null)
                  action!
                else if (onTap != null)
                  const Icon(Icons.chevron_right_rounded, color: kTextDim),
              ],
            ),
            if (child != null) ...[const SizedBox(height: 8), child!],
          ],
        ),
      );
}

/// Barra di avanzamento sottile (4 px) riutilizzata nelle card di stato.
Widget thinBar(double value, Color color, {double height = 4}) => ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: LinearProgressIndicator(
        value: value.clamp(0.0, 1.0),
        minHeight: height,
        color: color,
        backgroundColor: kBorder,
      ),
    );

/// Unica etichetta a pillola ammessa: lo stato GO / NO GO.
class GoBadge extends StatelessWidget {
  const GoBadge(this.label, this.color, {super.key});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.45)),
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
    this.icon,
    this.progress,
    this.valueSuffix,
  });

  final String title;
  final String subtitle;
  final String value;

  /// Testo piccolo accanto al numero (es. il minimo richiesto «/ 6»).
  final String? valueSuffix;
  final String footer;

  /// Colore della riga di stato ([footer]) e del [badge].
  final Color color;
  final VoidCallback onTap;
  final String? badge;

  /// Colore del numero, dell'icona e della barra di avanzamento.
  final Color valueColor;
  final IconData? icon;

  /// Avanzamento 0..1 (barra sottile sotto il numero).
  final double? progress;

  @override
  Widget build(BuildContext context) {
    return PlainCard(
      onTap: onTap,
      accent: valueColor == kText ? null : valueColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (icon != null) ...[
                Icon(icon, color: valueColor, size: 16),
                const SizedBox(width: 6),
              ],
              // Una parola sola: si riduce invece di spezzarsi a metà.
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(title, softWrap: false, style: mainTextStyle),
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
                  child: Text.rich(
                    TextSpan(text: value, children: [
                      if (valueSuffix != null)
                        TextSpan(
                          text: '  $valueSuffix',
                          style: const TextStyle(
                              color: kTextDim,
                              fontSize: 16,
                              fontWeight: FontWeight.w500),
                        ),
                    ]),
                    softWrap: false,
                    style: TextStyle(
                      color: valueColor,
                      fontSize: 32,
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
          if (progress != null) ...[
            const SizedBox(height: 8),
            thinBar(progress!, valueColor),
          ],
          const SizedBox(height: 8),
          Text(subtitle, style: dimTextStyle),
          Text(footer, style: dimTextStyle.copyWith(color: color)),
        ],
      ),
    );
  }
}
