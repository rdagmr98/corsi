import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../theme.dart';
import 'status_card.dart';

/// Intestazione di sezione per le home mobile (Currency / Situazione):
/// titolo a sinistra e stato tipografico ben leggibile a destra, senza pillole.
class HomeSectionHeader extends StatelessWidget {
  const HomeSectionHeader({
    super.key,
    required this.title,
    this.statusLabel,
    this.statusColor,
    this.statusIcon,
    this.prominentStatus = false,
  });

  final String title;
  final String? statusLabel;
  final Color? statusColor;
  final IconData? statusIcon;

  /// True per lo stato GO / NO GO dell'istruttore (scala maggiore).
  final bool prominentStatus;

  @override
  Widget build(BuildContext context) {
    final color = statusColor;
    final label = statusLabel;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: Text(title, style: sectionTitleStyle)),
        if (label != null && color != null) ...[
          const SizedBox(width: 10),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (statusIcon != null) ...[
                Icon(statusIcon, size: prominentStatus ? 20 : 16, color: color),
                SizedBox(width: prominentStatus ? 6 : 5),
              ],
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: prominentStatus ? 18 : 12.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: prominentStatus ? 0.9 : 0.6,
                  height: 1.0,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Fascia compatta con banda sinistra colorata per note di stato (motivo NO GO,
/// deroga OJT attiva, scadenza DAAA).
class HomeStatusNote extends StatelessWidget {
  const HomeStatusNote({
    super.key,
    required this.text,
    required this.color,
    required this.icon,
  });

  final String text;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Color.lerp(kSurface, color, 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 3.5, color: color),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(icon, size: 15, color: color),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        text,
                        style: TextStyle(
                          color: color,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Indicatore circolare piatto in stile strumento: traccia tenue nel colore
/// dello stato e arco arrotondato in [color], senza bagliori né sfumature.
class HomeRingGauge extends StatelessWidget {
  const HomeRingGauge({
    super.key,
    required this.progress,
    required this.color,
    this.trackColor,
    this.size = 38,
    this.strokeWidth = 4.5,
    this.center,
  });

  final double progress;
  final Color color;
  final Color? trackColor;
  final double size;
  final double strokeWidth;
  final Widget? center;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _RingPainter(
          progress: progress.clamp(0.0, 1.0),
          color: color,
          trackColor: trackColor ?? color.withValues(alpha: 0.18),
          strokeWidth: strokeWidth,
        ),
        child: center == null ? null : Center(child: center),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.strokeWidth,
  });

  final double progress;
  final Color color;
  final Color trackColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    if (radius <= 0) return;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress <= 0) return;

    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final rect = Rect.fromCircle(center: center, radius: radius);
    if (progress >= 1.0) {
      canvas.drawCircle(center, radius, arcPaint);
    } else {
      canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * progress, false, arcPaint);
    }
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.strokeWidth != strokeWidth;
}

/// Card cliccabile per le coppie affiancate delle home mobile:
/// banda colorata in testa (come Biblioteca), zona dati con anello strumento
/// e piede incassato [kSurface] con freccia che rende immediata la cliccabilità.
class HomeMetricTile extends StatelessWidget {
  const HomeMetricTile({
    super.key,
    required this.title,
    required this.icon,
    required this.value,
    required this.detail,
    required this.footer,
    required this.accent,
    required this.progress,
    required this.onTap,
    this.unit,
    this.detailSecondary,
    this.valueColor = kText,
    this.footerColor = kText,
    this.alert = false,
    this.ringCenter,
  });

  final String title;
  final IconData icon;
  final String value;
  final String? unit;
  final String detail;
  final String? detailSecondary;
  final String footer;
  final Color accent;
  final Color valueColor;
  final Color footerColor;
  final bool alert;
  final double progress;
  final Widget? ringCenter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neutral = accent == kBorder;
    final iconColor = neutral ? kTextDim : accent;
    final borderColor = neutral
        ? kBorder
        : accent.withValues(alpha: alert ? 0.50 : 0.28);
    final footerBg = alert
        ? Color.lerp(kSurface, accent, 0.10)!
        : (!neutral && footerColor == accent
            ? Color.lerp(kSurface, accent, 0.06)!
            : kSurface);

    return Material(
      color: kCard,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderColor),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(height: 4, color: accent),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Icon(icon, size: 16, color: iconColor),
                            const SizedBox(width: 6),
                            // Titolo di una sola parola: si riduce su 320 px
                            // invece di spezzarsi a metà parola.
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  title,
                                  softWrap: false,
                                  style: const TextStyle(
                                    color: kText,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      value,
                                      softWrap: false,
                                      style: TextStyle(
                                        color: valueColor,
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800,
                                        height: 1.05,
                                        letterSpacing: -0.5,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (unit != null) ...[
                                    const SizedBox(height: 2),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        unit!,
                                        softWrap: false,
                                        style: const TextStyle(
                                          color: kTextDim,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            HomeRingGauge(
                              progress: progress,
                              color: iconColor,
                              trackColor: neutral ? kBorder : null,
                              size: 38,
                              strokeWidth: 4.5,
                              center: ringCenter,
                            ),
                          ],
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            detail,
                            style: TextStyle(
                              color: detailSecondary != null ? kText : kTextDim,
                              fontSize: 11.5,
                              fontWeight: detailSecondary != null
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              height: 1.25,
                            ),
                          ),
                          if (detailSecondary != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              detailSecondary!,
                              style: const TextStyle(
                                color: kTextDim,
                                fontSize: 11,
                                height: 1.25,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, thickness: 1, color: kBorder),
            Container(
              color: footerBg,
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      footer,
                      style: TextStyle(
                        color: footerColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 17,
                    color: alert ? accent : kTextDim,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fascia informativa DAAA (Modulo 10), mostrata solo agli istruttori con data
/// DAAA valorizzata. Non cliccabile (nessuna freccia).
class InstructorDaaStrip extends StatelessWidget {
  const InstructorDaaStrip({
    super.key,
    required this.expiry,
    required this.ok,
  });

  final DateTime expiry;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final accent = ok ? kAccent : kWarning;
    final dateText = DateFormat('dd/MM/yyyy').format(expiry);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: kCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: ok ? kBorder : kWarning.withValues(alpha: 0.45),
        ),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: accent),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(
                      ok
                          ? Icons.verified_outlined
                          : Icons.warning_amber_rounded,
                      size: 18,
                      color: accent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'DAAA · Modulo 10',
                            style: TextStyle(
                              color: kText,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            ok
                                ? 'Valida fino al $dateText'
                                : 'Scaduta il $dateText',
                            style: TextStyle(
                              color: ok ? kTextDim : kWarning,
                              fontSize: 12,
                              fontWeight:
                                  ok ? FontWeight.w400 : FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sezione Currency della home istruttore: intestazione con stato GO / NO GO a
/// destra, nota di stato se presente, due box affiancati cliccabili
/// (Insegnamento e Aggiornamento) ed eventuale fascia DAAA (M10).
class InstructorCurrencySection extends StatelessWidget {
  const InstructorCurrencySection({
    super.key,
    required this.overallGo,
    required this.statusColor,
    this.statusNote,
    required this.teachHours,
    this.teachRequired = 6,
    required this.teachOk,
    this.teachGrace = false,
    this.teachUntil,
    required this.onTapTeach,
    required this.profHours,
    this.profRequired = 35,
    required this.profOk,
    this.profGrace = false,
    this.profUntil,
    required this.onTapProf,
    this.daaExpiry,
    this.daaOk = true,
  });

  final bool overallGo;
  final Color statusColor;
  final String? statusNote;
  final double teachHours;
  final double teachRequired;
  final bool teachOk;
  final bool teachGrace;
  final DateTime? teachUntil;
  final VoidCallback onTapTeach;
  final double profHours;
  final double profRequired;
  final bool profOk;
  final bool profGrace;
  final DateTime? profUntil;
  final VoidCallback onTapProf;
  final DateTime? daaExpiry;
  final bool daaOk;

  static String _fmt(double h) =>
      h == h.roundToDouble() ? h.toStringAsFixed(0) : h.toStringAsFixed(1);

  Widget _tile({
    required String title,
    required String period,
    required IconData icon,
    required double hours,
    required double required,
    required bool ok,
    required bool grace,
    required DateTime? validUntil,
    required VoidCallback onTap,
  }) {
    final graceActive = grace && hours < required;
    final accent = ok ? kAccent : kError;
    final String footer;
    final Color footerColor;
    if (!ok) {
      footer = 'Mancano ${_fmt(required - hours)} h';
      footerColor = kError;
    } else if (graceActive) {
      footer = validUntil == null
          ? 'Deroga OJT attiva'
          : 'Deroga al ${DateFormat('dd/MM/yy').format(validUntil)}';
      footerColor = kAccent;
    } else if (validUntil == null) {
      footer = 'GO manuale';
      footerColor = kAccent;
    } else {
      footer = 'Fino al ${DateFormat('dd/MM/yy').format(validUntil)}';
      footerColor = kText;
    }

    return HomeMetricTile(
      title: title,
      icon: icon,
      value: '${_fmt(hours)} h',
      unit: 'min ${_fmt(required)} h',
      detail: period,
      footer: footer,
      accent: accent,
      valueColor: ok ? kText : kError,
      footerColor: footerColor,
      alert: !ok,
      progress: required > 0 ? hours / required : 0,
      ringCenter: Icon(
        !ok
            ? Icons.priority_high_rounded
            : graceActive
                ? Icons.verified_outlined
                : Icons.check_rounded,
        size: graceActive && ok ? 15 : 16,
        color: accent,
      ),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final statusIcon = !overallGo
        ? Icons.cancel_rounded
        : statusColor == kWarning
            ? Icons.warning_rounded
            : Icons.check_circle_rounded;
    final noteIcon = !overallGo
        ? Icons.error_outline_rounded
        : statusColor == kWarning
            ? Icons.warning_amber_rounded
            : Icons.verified_outlined;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HomeSectionHeader(
          title: 'Currency',
          statusLabel: overallGo ? 'GO' : 'NO GO',
          statusColor: statusColor,
          statusIcon: statusIcon,
          prominentStatus: true,
        ),
        if (statusNote != null) ...[
          const SizedBox(height: 8),
          HomeStatusNote(
            text: statusNote!,
            color: statusColor,
            icon: noteIcon,
          ),
        ],
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _tile(
                  title: 'Insegnamento',
                  period: 'Ultimi 12 mesi',
                  icon: Icons.school_outlined,
                  hours: teachHours,
                  required: teachRequired,
                  ok: teachOk,
                  grace: teachGrace,
                  validUntil: teachUntil,
                  onTap: onTapTeach,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _tile(
                  title: 'Aggiornamento',
                  period: 'Ultimi 2 anni',
                  icon: Icons.auto_stories_outlined,
                  hours: profHours,
                  required: profRequired,
                  ok: profOk,
                  grace: profGrace,
                  validUntil: profUntil,
                  onTap: onTapProf,
                ),
              ),
            ],
          ),
        ),
        if (daaExpiry != null) ...[
          const SizedBox(height: 10),
          InstructorDaaStrip(expiry: daaExpiry!, ok: daaOk),
        ],
      ],
    );
  }
}

/// Blocco dedicato ad assenze e recuperi nella home frequentatore: compare solo
/// quando esistono ore da recuperare ([toRecover] > 0). Arancione per recuperi
/// di sola pratica contenuti, rosso se si supera la soglia di teoria o 6+ ore.
class AttendeeRecoveryCard extends StatelessWidget {
  const AttendeeRecoveryCard({
    super.key,
    required this.toRecover,
    required this.toRecoverP,
    required this.toRecoverT,
    required this.confirmed,
    required this.present,
    required this.absent,
    required this.recovered,
    required this.onTap,
  });

  final int toRecover;
  final int toRecoverP;
  final int toRecoverT;
  final int confirmed;
  final int present;
  final int absent;
  final int recovered;
  final VoidCallback onTap;

  /// Rosso se superata la soglia teoria o debito >= 6 h, arancione altrimenti.
  static Color colorFor({required int toRecover, required int toRecoverT}) =>
      (toRecoverT > 0 || toRecover >= 6) ? kError : kWarning;

  Widget _statCell(String value, String label, Color valueColor) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  softWrap: false,
                  style: TextStyle(
                    color: valueColor,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  softWrap: false,
                  style: const TextStyle(color: kTextDim, fontSize: 11),
                ),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final color = colorFor(toRecover: toRecover, toRecoverT: toRecoverT);
    final breakdown = [
      if (toRecoverP > 0) '$toRecoverP h pratica',
      if (toRecoverT > 0) '$toRecoverT h teoria',
    ].join(' · ');
    final attendanceText =
        confirmed > 0 ? '${(present * 100 / confirmed).round()}%' : '—';

    return Material(
      color: kCard,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: color.withValues(alpha: 0.50)),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(height: 4, color: color),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          Icons.event_busy_outlined,
                          size: 17,
                          color: color,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Assenze da recuperare',
                              style: TextStyle(
                                color: kText,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (breakdown.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                breakdown,
                                style: TextStyle(
                                  color: color,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '$toRecover h',
                        style: TextStyle(
                          color: color,
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          height: 1.0,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: kBorder),
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        children: [
                          _statCell(attendanceText, 'Presenze', kText),
                          const VerticalDivider(
                            width: 1,
                            thickness: 1,
                            color: kBorder,
                          ),
                          _statCell('$absent h', 'Assenze', color),
                          const VerticalDivider(
                            width: 1,
                            thickness: 1,
                            color: kBorder,
                          ),
                          _statCell(
                            '$recovered h',
                            'Recuperate',
                            recovered > 0 ? kPrimary : kTextDim,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (confirmed > 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      '$present h presenti su $confirmed h svolte',
                      style: const TextStyle(color: kTextDim, fontSize: 11.5),
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1, thickness: 1, color: kBorder),
            Container(
              color: Color.lerp(kSurface, color, 0.10),
              padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      'Apri presenze e recuperi',
                      style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, size: 18, color: color),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sezione Situazione della home frequentatore: distingue chiaramente
/// Avanzamento corso (ore svolte / previste, sempre verde) e Presenze (ore
/// presenti / svolte), affianca la card Voti e aggiunge il blocco Assenze da
/// recuperare (arancione o rosso) solo quando [toRecover] > 0.
class AttendeeSituationSection extends StatelessWidget {
  const AttendeeSituationSection({
    super.key,
    required this.confirmed,
    required this.planned,
    required this.completion,
    required this.present,
    required this.absent,
    required this.recovered,
    required this.toRecover,
    required this.toRecoverP,
    required this.toRecoverT,
    required this.hasGrades,
    required this.avg,
    required this.rank,
    required this.totalAttendees,
    required this.onTapAttendance,
    required this.onTapGrades,
  });

  final int confirmed;
  final int planned;
  final double completion;
  final int present;
  final int absent;
  final int recovered;
  final int toRecover;
  final int toRecoverP;
  final int toRecoverT;
  final bool hasGrades;
  final double avg;
  final int rank;
  final int totalAttendees;
  final VoidCallback onTapAttendance;
  final VoidCallback onTapGrades;

  @override
  Widget build(BuildContext context) {
    final hasRecovery = toRecover > 0;
    final recoveryColor = AttendeeRecoveryCard.colorFor(
      toRecover: toRecover,
      toRecoverT: toRecoverT,
    );
    final attendancePct =
        confirmed > 0 ? (present * 100 / confirmed).round() : null;

    final String progressDetail;
    final String? progressSecondary;
    final String progressFooter;
    final Color progressFooterColor;
    if (hasRecovery) {
      progressDetail = 'Avanzamento corso';
      progressSecondary = 'Ore svolte su previste';
      progressFooter = 'Registro presenze';
      progressFooterColor = kText;
    } else if (confirmed == 0) {
      progressDetail = 'Avanzamento corso';
      progressSecondary = 'Nessuna lezione svolta';
      progressFooter = 'Registro presenze';
      progressFooterColor = kTextDim;
    } else {
      progressDetail = 'Presenze $attendancePct%';
      progressSecondary = absent == 0
          ? '0 assenze su $confirmed h'
          : '$absent h assenze su $confirmed h';
      progressFooter = 'Nessun recupero';
      progressFooterColor = kAccent;
    }

    final gradesOk = !hasGrades || avg >= 22.5;
    final gradesAccent = !hasGrades ? kBorder : (gradesOk ? kAccent : kError);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HomeSectionHeader(
          title: 'Situazione',
          statusLabel: hasRecovery
              ? 'RECUPERI'
              : (confirmed > 0 ? 'IN REGOLA' : null),
          statusColor: hasRecovery ? recoveryColor : kAccent,
          statusIcon:
              hasRecovery ? Icons.warning_rounded : Icons.check_circle_rounded,
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: HomeMetricTile(
                  title: 'Avanzamento',
                  icon: Icons.trending_up_rounded,
                  value: '${(completion * 100).round()}%',
                  unit: planned > 0 ? '$confirmed / $planned h' : '$confirmed h',
                  detail: progressDetail,
                  detailSecondary: progressSecondary,
                  footer: progressFooter,
                  accent: kAccent,
                  valueColor: kText,
                  footerColor: progressFooterColor,
                  progress: completion,
                  ringCenter: completion >= 1.0
                      ? const Icon(Icons.check_rounded, size: 16, color: kAccent)
                      : null,
                  onTap: onTapAttendance,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: HomeMetricTile(
                  title: 'Voti',
                  icon: Icons.emoji_events_outlined,
                  value: hasGrades ? avg.toStringAsFixed(2) : '—',
                  unit: 'su 30',
                  detail: 'Media graduatoria',
                  detailSecondary: !hasGrades
                      ? 'In attesa di voti'
                      : (gradesOk ? 'Minimo 22.5' : 'Sotto 22.5'),
                  footer: hasGrades && rank > 0
                      ? '$rank° su $totalAttendees'
                      : (hasGrades ? 'Vedi voti' : 'Nessun voto'),
                  accent: gradesAccent,
                  valueColor: !hasGrades
                      ? kTextDim
                      : (gradesOk ? kText : kError),
                  footerColor: !hasGrades
                      ? kTextDim
                      : (gradesOk ? kText : kError),
                  alert: hasGrades && !gradesOk,
                  progress: hasGrades ? avg / 30 : 0,
                  ringCenter: hasGrades && !gradesOk
                      ? const Icon(
                          Icons.priority_high_rounded,
                          size: 16,
                          color: kError,
                        )
                      : null,
                  onTap: onTapGrades,
                ),
              ),
            ],
          ),
        ),
        if (hasRecovery) ...[
          const SizedBox(height: 12),
          AttendeeRecoveryCard(
            toRecover: toRecover,
            toRecoverP: toRecoverP,
            toRecoverT: toRecoverT,
            confirmed: confirmed,
            present: present,
            absent: absent,
            recovered: recovered,
            onTap: onTapAttendance,
          ),
        ],
      ],
    );
  }
}
