import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../theme.dart';
import 'status_card.dart';

/// Tono di stato (colori di Stati di servizio): [fill] pieno per la testata,
/// [bg] scuro per il corpo.
enum HomeTone {
  go(kGo, kGoBg),
  warn(kWarn, kWarnBg),
  noGo(kNoGo, kNoGoBg),
  neutral(kBorder, kCard);

  const HomeTone(this.fill, this.bg);
  final Color fill;
  final Color bg;
}

/// Una voce cliccabile del pannello (es. Insegnamento, Voti).
class HomeStatusCell {
  const HomeStatusCell({
    required this.title,
    required this.value,
    this.unit,
    this.foot,
    this.footAlert = false,
    required this.tone,
    required this.onTap,
  });

  final String title;
  final String value;
  final String? unit;
  final String? foot;
  final bool footAlert;
  final HomeTone tone;
  final VoidCallback onTap;
}

/// Pannello di stato unico: testata piena nel colore dello stato (titolo a
/// sinistra, stato grande con icona a destra, motivo sotto) che unisce le voci
/// affiancate, ognuna nel tono del proprio requisito.
class HomeStatusPanel extends StatelessWidget {
  const HomeStatusPanel({
    super.key,
    required this.title,
    this.label,
    this.icon,
    required this.tone,
    this.note,
    required this.cells,
  });

  final String title;
  final String? label;
  final IconData? icon;
  final HomeTone tone;
  final String? note;
  final List<HomeStatusCell> cells;

  static const _onFill = Colors.white;

  Widget _header() {
    final neutral = tone == HomeTone.neutral;
    final fg = neutral ? kText : _onFill;
    return Container(
      color: neutral ? kSurface : tone.fill,
      padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, c) => Row(
              children: [
                // Titolo al massimo il 45%; lo stato a destra si riduce se
                // non entra (320 px con testo 1.35).
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: c.maxWidth * 0.45),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      title,
                      softWrap: false,
                      style: TextStyle(
                        color: fg,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                if (label != null)
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label!,
                            softWrap: false,
                            style: TextStyle(
                              color: fg,
                              fontSize: 27,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5,
                              height: 1.0,
                            ),
                          ),
                          if (icon != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              width: 30,
                              height: 30,
                              decoration: const BoxDecoration(
                                color: _onFill,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(icon, size: 21, color: tone.fill),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (note != null) ...[
            const SizedBox(height: 5),
            Text(
              note!,
              style: TextStyle(
                color: fg,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.25,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _cell(HomeStatusCell c) {
    final dim = c.tone == HomeTone.neutral;
    return Material(
      color: kCard,
      child: InkWell(
        onTap: c.onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  // Titolo di una sola parola: si riduce invece di spezzarsi.
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        c.title,
                        softWrap: false,
                        style: const TextStyle(
                          color: kText,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: kTextDim,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  c.value,
                  softWrap: false,
                  style: TextStyle(
                    color: dim ? kTextDim : Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (c.unit != null) ...[
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    c.unit!,
                    softWrap: false,
                    style: const TextStyle(color: kTextDim, fontSize: 11.5),
                  ),
                ),
              ],
              if (c.foot != null) ...[
                const SizedBox(height: 6),
                Text(
                  c.foot!,
                  style: TextStyle(
                    color: c.footAlert
                        ? kNoGo
                        : (dim ? kTextDim : c.tone.fill),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final edge = tone == HomeTone.neutral ? kBorder : tone.fill;
    // Bordo in primo piano: sotto le celle opache spariva negli angoli in basso.
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: kCard,
        borderRadius: BorderRadius.circular(12),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: edge, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < cells.length; i++) ...[
                  if (i > 0) Container(width: 1, color: kBorder),
                  Expanded(child: _cell(cells[i])),
                ],
              ],
            ),
          ),
        ],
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
    final dateText = DateFormat('dd/MM/yyyy').format(expiry);
    return NoticeCard(
      icon: ok ? Icons.verified_outlined : Icons.warning_amber_rounded,
      color: ok ? kAccent : kWarning,
      title: 'DAAA · Modulo 10',
      text: ok ? 'Valida fino al $dateText' : 'Scaduta il $dateText',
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

  HomeStatusCell _tile({
    required String title,
    required String period,
    required double hours,
    required double required,
    required bool ok,
    required bool grace,
    required DateTime? validUntil,
    required VoidCallback onTap,
  }) {
    final graceActive = grace && hours < required;
    final String foot;
    if (!ok) {
      foot = 'Mancano ${_fmt(required - hours)} h';
    } else if (graceActive) {
      foot = validUntil == null
          ? 'Deroga OJT attiva'
          : 'Deroga al ${DateFormat('dd/MM/yy').format(validUntil)}';
    } else if (validUntil == null) {
      foot = 'GO manuale';
    } else {
      foot = 'Fino al ${DateFormat('dd/MM/yy').format(validUntil)}';
    }
    return HomeStatusCell(
      title: title,
      value: '${_fmt(hours)} h',
      unit: 'min ${_fmt(required)} h · $period',
      foot: foot,
      footAlert: !ok,
      tone: ok ? HomeTone.go : HomeTone.noGo,
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tone = !overallGo || statusColor == kError
        ? HomeTone.noGo
        : statusColor == kWarning
            ? HomeTone.warn
            : HomeTone.go;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HomeStatusPanel(
          title: 'Currency',
          label: overallGo ? 'GO' : 'NO GO',
          tone: tone,
          icon: switch (tone) {
            HomeTone.noGo => Icons.close_rounded,
            HomeTone.warn => Icons.priority_high_rounded,
            _ => Icons.check_rounded,
          },
          note: statusNote,
          cells: [
            _tile(
              title: 'Insegnamento',
              period: '12 mesi',
              hours: teachHours,
              required: teachRequired,
              ok: teachOk,
              grace: teachGrace,
              validUntil: teachUntil,
              onTap: onTapTeach,
            ),
            _tile(
              title: 'Aggiornamento',
              period: '2 anni',
              hours: profHours,
              required: profRequired,
              ok: profOk,
              grace: profGrace,
              validUntil: profUntil,
              onTap: onTapProf,
            ),
          ],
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
    required this.absent,
    required this.recovered,
    required this.onTap,
  });

  final int toRecover;
  final int toRecoverP;
  final int toRecoverT;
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
    final tone = color == kError ? HomeTone.noGo : HomeTone.warn;

    // Stessa superficie degli avvisi (NoticeCard) e piede delle card sopra.
    return Material(
      color: Color.lerp(kCard, tone.fill, 0.07),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: tone.fill.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(height: 4, color: tone.fill),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      noticeIcon(Icons.event_busy_outlined, color),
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
                      color: Colors.black.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                      border:
                          Border.all(color: tone.fill.withValues(alpha: 0.35)),
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        children: [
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
                ],
              ),
            ),
            Container(
              decoration: const BoxDecoration(
                color: kSurface,
                border: Border(top: BorderSide(color: kBorder)),
              ),
              padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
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
                  const Icon(Icons.chevron_right_rounded,
                      size: 18, color: kTextDim),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Card metrica della home frequentatore (variante Argon): barra in alto nel
/// colore dello stato, valore grande con anello, piede toccabile.
class HomeMetricCard extends StatelessWidget {
  const HomeMetricCard({
    super.key,
    required this.title,
    required this.icon,
    required this.value,
    this.detail,
    this.progress,
    required this.color,
    required this.foot,
    this.footColor = kTextDim,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final String value;
  final String? detail;
  final double? progress;
  final Color color;
  final String foot;
  final Color footColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neutral = color == kBorder;
    return Material(
      color: kCard,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: kBorder),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(height: 4, color: color),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      title,
                      softWrap: false,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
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
                                  color: neutral ? kTextDim : color,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                  height: 1.0,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ],
                                ),
                              ),
                            ),
                            if (detail != null) ...[
                              const SizedBox(height: 3),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  detail!,
                                  softWrap: false,
                                  style: const TextStyle(
                                      color: kTextDim, fontSize: 11.5),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox.square(
                        dimension: 36,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            SizedBox.expand(
                              child: CircularProgressIndicator(
                                value: (progress ?? 0).clamp(0.0, 1.0),
                                strokeWidth: 3.5,
                                strokeCap: StrokeCap.round,
                                color: color,
                                backgroundColor: kBorder,
                              ),
                            ),
                            Icon(icon,
                                size: 16, color: neutral ? kTextDim : color),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Spacer(),
            Container(
              decoration: const BoxDecoration(
                color: kSurface,
                border: Border(top: BorderSide(color: kBorder)),
              ),
              padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      foot,
                      style: TextStyle(
                        color: footColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded,
                      size: 18, color: kTextDim),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Parte alta della home frequentatore: Avanzamento e Voti affiancati e, solo
/// se ci sono ore da recuperare, il dettaglio dei recuperi. Niente testata:
/// lo stato lo dicono i colori delle card (richiesta 6/12).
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
    final gradesOk = !hasGrades || avg >= 22.5;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: HomeMetricCard(
                  title: 'Avanzamento',
                  icon: Icons.trending_up_rounded,
                  value: '${(completion * 100).round()}%',
                  detail:
                      planned > 0 ? '$confirmed / $planned h' : '$confirmed h',
                  progress: completion,
                  color: confirmed > 0 ? kGo : kBorder,
                  foot: confirmed == 0
                      ? 'Nessuna lezione'
                      : 'Presenze $attendancePct%',
                  footColor: confirmed == 0
                      ? kTextDim
                      : (hasRecovery ? recoveryColor : kGo),
                  onTap: onTapAttendance,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: HomeMetricCard(
                  title: 'Voti',
                  icon: Icons.emoji_events_outlined,
                  value: hasGrades ? avg.toStringAsFixed(2) : '—',
                  detail: 'su 30 · min 22.5',
                  progress: hasGrades ? avg / 30 : 0,
                  color: !hasGrades ? kBorder : (gradesOk ? kGo : kNoGo),
                  foot: hasGrades && rank > 0
                      ? '$rank° su $totalAttendees'
                      : (hasGrades ? 'Vedi voti' : 'Nessun voto'),
                  footColor: !hasGrades
                      ? kTextDim
                      : (gradesOk ? kText : kNoGo),
                  onTap: onTapGrades,
                ),
              ),
            ],
          ),
        ),
        if (hasRecovery) ...[
          const SizedBox(height: 10),
          AttendeeRecoveryCard(
            toRecover: toRecover,
            toRecoverP: toRecoverP,
            toRecoverT: toRecoverT,
            absent: absent,
            recovered: recovered,
            onTap: onTapAttendance,
          ),
        ],
      ],
    );
  }
}
