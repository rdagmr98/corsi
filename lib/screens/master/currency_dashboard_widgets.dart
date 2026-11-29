import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/user_models.dart';
import '../../services/currency_loss_service.dart';
import '../../theme.dart';

/// Colore viola per sospensione da mancata presa visione MTOE (stile PTA di AVES Tecnici).
const kMtoePurple = Color(0xFFAB68D8);

/// Colore attenuato per NO-GO con perdita currency già validata.
const kLossMuted = Color(0xFFC96F6F);

/// Dati calcolati di un istruttore per la vista Stati di servizio.
class CurrencyRowData {
  const CurrencyRowData({
    required this.instr,
    required this.teachH,
    required this.profH,
    required this.goT,
    required this.goP,
    required this.goDaa,
    required this.mtoeAcked,
    required this.go,
    required this.expiringSoon,
    required this.lossPending,
    required this.bucket,
    this.amendmentNumber,
  });

  final AppUser instr;
  final double teachH;
  final double profH;
  final bool goT;
  final bool goP;
  final bool goDaa;
  final bool mtoeAcked;
  final bool go;
  final bool expiringSoon;
  final bool lossPending;
  final int bucket;
  final int? amendmentNumber;

  bool get needsAttention => !go || expiringSoon || !goDaa || lossPending;
}

/// Esito della classificazione di un istruttore per il pannello «Richiedono attenzione».
class AttentionClassification {
  const AttentionClassification({
    required this.key,
    required this.title,
    required this.icon,
    required this.color,
    required this.severity,
    required this.detail,
    required this.badge,
    required this.badgeColor,
  });

  final String key;
  final String title;
  final IconData icon;
  final Color color;

  /// 0 = NO-GO urgente/attivo, 1 = in scadenza o DAAA M10, 2 = NO-GO storico validato.
  final int severity;
  final String detail;
  final String badge;
  final Color badgeColor;
}

class AttentionItem {
  const AttentionItem({
    required this.row,
    required this.detail,
    required this.badge,
    required this.badgeColor,
  });

  final CurrencyRowData row;
  final String detail;
  final String badge;
  final Color badgeColor;
}

class AttentionGroup {
  const AttentionGroup({
    required this.key,
    required this.title,
    required this.icon,
    required this.color,
    required this.severity,
    required this.items,
  });

  final String key;
  final String title;
  final IconData icon;
  final Color color;
  final int severity;
  final List<AttentionItem> items;
}

String _fmtH(double h) =>
    h == h.roundToDouble() ? h.toStringAsFixed(0) : h.toStringAsFixed(1);

/// Iniziali (es. «MR» per Mario Rossi) per gli avatar nei quadrati e nelle liste.
String initialsOf(String nome, String cognome) {
  final n = nome.trim();
  final c = cognome.trim();
  if (n.isNotEmpty && c.isNotEmpty) {
    return '${n[0]}${c[0]}'.toUpperCase();
  }
  final full = '$n $c'.trim();
  if (full.isEmpty) return '?';
  return full.substring(0, full.length >= 2 ? 2 : 1).toUpperCase();
}

/// Classifica un istruttore nel motivo principale di attenzione, o `null` se
/// pienamente operativo (GO, non in scadenza e DAAA valido).
AttentionClassification? classifyInstructorAttention(CurrencyRowData r) {
  final instr = r.instr;
  final df = DateFormat('dd/MM/yyyy');
  final dfShort = DateFormat('dd/MM/yy');
  final teachStr = _fmtH(r.teachH);
  final profStr = _fmtH(r.profH);

  // 1. Perdita rilevata automaticamente in attesa di validazione
  if (r.lossPending) {
    final extra = [
      if (!r.mtoeAcked && r.amendmentNumber != null) 'Emend. ${r.amendmentNumber}',
      'Lez. $teachStr/6 h · Agg. $profStr/35 h',
    ].join(' · ');
    return AttentionClassification(
      key: 'loss_pending',
      title: 'Perdita currency da validare',
      icon: Icons.gavel_outlined,
      color: kError,
      severity: 0,
      detail: extra,
      badge: 'Da validare',
      badgeColor: kError,
    );
  }

  // 2. Bloccato solo dalla mancata presa visione dell'ultimo emendamento MTOE
  if (!r.go && !r.mtoeAcked && r.goT && r.goP) {
    final n = r.amendmentNumber;
    return AttentionClassification(
      key: 'mtoe_unacked',
      title: n != null
          ? 'Emendamento $n MTOE non visionato'
          : 'Emendamento MTOE non visionato',
      icon: Icons.menu_book_outlined,
      color: kMtoePurple,
      severity: 0,
      detail: 'Ore in regola ($teachStr/6 h · $profStr/35 h) · manca presa visione',
      badge: 'MTOE',
      badgeColor: kMtoePurple,
    );
  }

  // 3. NO-GO attivo senza perdita già validata
  if (!r.go && instr.currencyLostAt == null) {
    final mtoeNote = (!r.mtoeAcked && r.amendmentNumber != null)
        ? ' · Emend. ${r.amendmentNumber}'
        : '';

    if (!r.goT && !r.goP) {
      return AttentionClassification(
        key: 'missing_both',
        title: 'Ore lezione e aggiornamento insufficienti',
        icon: Icons.event_busy_outlined,
        color: kError,
        severity: 0,
        detail: 'Lez. $teachStr/6 h · Agg. $profStr/35 h$mtoeNote',
        badge: 'NO-GO',
        badgeColor: kError,
      );
    }
    if (!r.goT) {
      final miss = _fmtH((6 - r.teachH).clamp(0, 6));
      return AttentionClassification(
        key: 'missing_teach',
        title: 'Ore insegnamento insufficienti (< 6 h)',
        icon: Icons.school_outlined,
        color: kError,
        severity: 0,
        detail: 'Lez. $teachStr/6 h (365 gg) · Agg. $profStr/35 h$mtoeNote',
        badge: '-$miss h lez.',
        badgeColor: kError,
      );
    }
    final miss = _fmtH((35 - r.profH).clamp(0, 35));
    return AttentionClassification(
      key: 'missing_prof',
      title: 'Aggiornamento professionale insufficiente (< 35 h)',
      icon: Icons.update_outlined,
      color: kError,
      severity: 0,
      detail: 'Agg. $profStr/35 h (2 anni) · Lez. $teachStr/6 h$mtoeNote',
      badge: '-$miss h agg.',
      badgeColor: kError,
    );
  }

  // 4. GO prossimo alla scadenza entro 90 giorni
  if (r.go && r.expiringSoon) {
    final parts = <String>[
      if (instr.goOverride) AppUser.ojtKindLabel(instr.ojtKind) ?? 'Affiancamento',
      'Lez. $teachStr/6 h · Agg. $profStr/35 h',
      if (!r.goDaa && instr.daaExpiry != null) 'DAAA scad.',
    ];
    return AttentionClassification(
      key: 'expiring_soon',
      title: 'GO in scadenza (entro $expiringSoonDays gg)',
      icon: Icons.schedule_outlined,
      color: kWarning,
      severity: 1,
      detail: parts.join(' · '),
      badge: '≤ $expiringSoonDays gg',
      badgeColor: kWarning,
    );
  }

  // 5. GO sugli altri moduli ma DAAA (Modulo 10) scaduto
  if (r.go && !r.goDaa) {
    final exp = instr.daaExpiry != null ? dfShort.format(instr.daaExpiry!) : '—';
    return AttentionClassification(
      key: 'daa_expired',
      title: 'DAAA scaduto (solo Modulo 10)',
      icon: Icons.verified_user_outlined,
      color: kWarning,
      severity: 1,
      detail: 'GO altri moduli · DAAA scaduto il $exp',
      badge: 'Solo M10',
      badgeColor: kWarning,
    );
  }

  // 6. NO-GO storico con perdita currency già validata
  if (!r.go && instr.currencyLostAt != null) {
    final lost = df.format(instr.currencyLostAt!);
    final extra = (!r.mtoeAcked && r.amendmentNumber != null)
        ? ' · Emend. ${r.amendmentNumber}'
        : '';
    return AttentionClassification(
      key: 'loss_validated',
      title: 'NO-GO · perdita currency validata',
      icon: Icons.history_toggle_off,
      color: kLossMuted,
      severity: 2,
      detail: 'Persa il $lost · Lez. $teachStr/6 h · Agg. $profStr/35 h$extra',
      badge: 'Persa',
      badgeColor: kLossMuted,
    );
  }

  return null;
}

/// Raggruppa gli istruttori con attenzione richiesta per motivo: prima i più
/// gravi (severity 0 → 1 → 2) e, a parità di gravità, i gruppi più numerosi.
List<AttentionGroup> groupAttentionRows(Iterable<CurrencyRowData> rows) {
  final byKey = <String, ({
    String title,
    IconData icon,
    Color color,
    int severity,
    List<AttentionItem> items,
  })>{};

  final sortedRows = rows.toList()
    ..sort((a, b) => a.instr.cognome
        .toLowerCase()
        .compareTo(b.instr.cognome.toLowerCase()));

  for (final row in sortedRows) {
    final info = classifyInstructorAttention(row);
    if (info == null) continue;
    final group = byKey.putIfAbsent(
      info.key,
      () => (
        title: info.title,
        icon: info.icon,
        color: info.color,
        severity: info.severity,
        items: <AttentionItem>[],
      ),
    );
    group.items.add(AttentionItem(
      row: row,
      detail: info.detail,
      badge: info.badge,
      badgeColor: info.badgeColor,
    ));
  }

  final groups = [
    for (final e in byKey.entries)
      AttentionGroup(
        key: e.key,
        title: e.value.title,
        icon: e.value.icon,
        color: e.value.color,
        severity: e.value.severity,
        items: e.value.items,
      ),
  ]..sort((a, b) {
      final sev = a.severity.compareTo(b.severity);
      if (sev != 0) return sev;
      final cnt = b.items.length.compareTo(a.items.length);
      if (cnt != 0) return cnt;
      return a.title.compareTo(b.title);
    });

  return groups;
}

/// Card KPI compatta del cruscotto (modello `_StatCard` di AVES Tecnici).
class CurrencyKpiCard extends StatelessWidget {
  const CurrencyKpiCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.accent,
    this.subtitle,
    this.selected = false,
    this.onTap,
  });

  final String title;
  final String value;
  final String? subtitle;
  final IconData icon;
  final Color accent;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? accent.withValues(alpha: 0.14) : kSurface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? accent : kBorder,
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: accent, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kTextDim, fontSize: 10),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                value,
                style: TextStyle(
                  color: accent,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pillola filtro compatta (modello `FilterPill` di AVES Tecnici).
class CurrencyFilterPill extends StatelessWidget {
  const CurrencyFilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? color.withValues(alpha: 0.24) : kSurface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? color : kBorder,
              width: selected ? 1.4 : 1.0,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: selected ? Colors.white : kTextDim,
              fontSize: 11,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// Quadrato istruttore ad alto contrasto (modello `_buildUserGrid` di AVES Tecnici).
class CurrencyStatusGridTile extends StatelessWidget {
  const CurrencyStatusGridTile({
    super.key,
    required this.row,
    required this.onTap,
  });

  final CurrencyRowData row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final instr = row.instr;
    final (Color bg, Color border, Color accent) = switch (row.bucket) {
      0 => (const Color(0xFF3A0E12), const Color(0xFFDF4040), kError),
      1 => (const Color(0xFF3A290B), const Color(0xFFE68A1E), kWarning),
      2 => (const Color(0xFF133322), const Color(0xFF27AE60), kAccent),
      _ => (const Color(0xFF24161A), const Color(0xFF8C3B3E), kLossMuted),
    };

    // Etichetta sintetica in basso al quadrato
    final String sub;
    if (row.lossPending) {
      sub = 'da validare';
    } else if (!row.mtoeAcked && row.goT && row.goP) {
      sub = 'Emend. MTOE';
    } else if (instr.goOverride) {
      sub = AppUser.ojtKindLabel(instr.ojtKind) ?? 'Affiancamento';
    } else if (instr.currencyLostAt != null && !row.go) {
      sub = 'persa ${DateFormat('dd/MM/yy').format(instr.currencyLostAt!)}';
    } else {
      sub = '${_fmtH(row.teachH)}h · ${_fmtH(row.profH)}h';
    }

    // Eventuale badge discreto in alto a destra per stati speciali
    final (String, Color)? cornerTag = !row.mtoeAcked && row.goT && row.goP
        ? ('MTOE', kMtoePurple)
        : instr.goOverride
            ? ('AFF.', kWarning)
            : (row.go && !row.goDaa)
                ? ('M10', kWarning)
                : null;

    final tooltipLines = <String>[
      instr.fullName,
      'Stato: ${row.go ? 'GO' : 'NO-GO'}${row.expiringSoon ? ' (in scadenza entro $expiringSoonDays gg)' : ''}',
      'Lezioni 365 gg: ${_fmtH(row.teachH)} / 6 h · Aggiorn. 2 anni: ${_fmtH(row.profH)} / 35 h',
      if (instr.goOverride) AppUser.ojtKindLabel(instr.ojtKind) ?? 'Affiancamento attivo',
      if (!row.mtoeAcked && row.amendmentNumber != null)
        'Emendamento ${row.amendmentNumber} MTOE non visionato',
      if (!row.goDaa && instr.daaExpiry != null)
        'DAAA (M10) scaduto il ${DateFormat('dd/MM/yyyy').format(instr.daaExpiry!)}',
    ];

    return Tooltip(
      message: tooltipLines.join('\n'),
      waitDuration: const Duration(milliseconds: 450),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border, width: 1.5),
            ),
            padding: const EdgeInsets.all(6),
            child: Stack(
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Center(
                        child: LayoutBuilder(
                          builder: (_, c) {
                            final d =
                                (c.maxHeight < c.maxWidth ? c.maxHeight : c.maxWidth)
                                    .clamp(22.0, 40.0);
                            return Container(
                              width: d,
                              height: d,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.24),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: accent.withValues(alpha: 0.7),
                                  width: 1.2,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Padding(
                                  padding: const EdgeInsets.all(3),
                                  child: Text(
                                    initialsOf(instr.nome, instr.cognome),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        instr.nome,
                        maxLines: 1,
                        style: const TextStyle(color: kText, fontSize: 11),
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        instr.cognome,
                        maxLines: 1,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        sub,
                        maxLines: 1,
                        style: TextStyle(
                          color: accent,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                if (cornerTag != null)
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: cornerTag.$2.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: cornerTag.$2, width: 0.8),
                      ),
                      child: Text(
                        cornerTag.$1,
                        style: TextStyle(
                          color: cornerTag.$2,
                          fontSize: 8,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Gruppo collassabile per motivo nel pannello «Richiedono attenzione»
/// (modello `_buildAttentionGroupCard` di AVES Tecnici).
class CurrencyAttentionGroupCard extends StatefulWidget {
  const CurrencyAttentionGroupCard({
    super.key,
    required this.group,
    required this.onSelect,
    this.initiallyExpanded = true,
  });

  final AttentionGroup group;
  final ValueChanged<AppUser> onSelect;
  final bool initiallyExpanded;

  @override
  State<CurrencyAttentionGroupCard> createState() =>
      _CurrencyAttentionGroupCardState();
}

class _CurrencyAttentionGroupCardState
    extends State<CurrencyAttentionGroupCard> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final g = widget.group;
    return Container(
      decoration: BoxDecoration(
        color: kBg.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: g.color.withValues(alpha: 0.45)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: g.color.withValues(alpha: 0.16),
            child: InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  border: _expanded
                      ? Border(
                          bottom: BorderSide(
                            color: g.color.withValues(alpha: 0.3),
                          ),
                        )
                      : null,
                ),
                child: Row(
                  children: [
                    Icon(g.icon, size: 15, color: g.color),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        g.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kText,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: g.color,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${g.items.length}',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                      size: 16,
                      color: kTextDim,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_expanded)
            for (var i = 0; i < g.items.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  color: kBorder.withValues(alpha: 0.55),
                ),
              _AttentionUserRow(
                item: g.items[i],
                groupColor: g.color,
                onTap: () => widget.onSelect(g.items[i].row.instr),
              ),
            ],
        ],
      ),
    );
  }
}

class _AttentionUserRow extends StatelessWidget {
  const _AttentionUserRow({
    required this.item,
    required this.groupColor,
    required this.onTap,
  });

  final AttentionItem item;
  final Color groupColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final instr = item.row.instr;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: groupColor.withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                initialsOf(instr.nome, instr.cognome),
                style: TextStyle(
                  color: groupColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    instr.fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    item.detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kTextDim,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 104),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: item.badgeColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: item.badgeColor.withValues(alpha: 0.55),
                  ),
                ),
                child: Text(
                  item.badge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: item.badgeColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
