import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../models/course_models.dart';
import '../../models/user_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/gh_db_service.dart';
import '../../services/kpi_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/reference_service.dart';
import '../../services/schedule_service.dart';
import '../../theme.dart';
import '../../utils/snackbar.dart';
import 'questionnaire_kpi_card.dart';

/// Analisi corsi (MTOE 3.3): indicatori a..d sul complesso dei corsi o sul
/// singolo corso, nelle fasce del MTOE-QU-01, con dettaglio e stampa.
class KpiCourseTab extends ConsumerStatefulWidget {
  final String? directorUserId;
  final bool showAllCourses;

  const KpiCourseTab({super.key, this.directorUserId, this.showAllCourses = false});

  @override
  ConsumerState<KpiCourseTab> createState() => _KpiCourseTabState();
}

Color _bandColor(KpiBand? b) => switch (b) {
      KpiBand.nonAccettabile => kError,
      KpiBand.buono => kWarning,
      KpiBand.ottimo => kAccent,
      null => kTextDim,
    };

String _shortTitle(KpiIndicator k) => switch (k) {
      KpiIndicator.a => 'Scostamento lezioni',
      KpiIndicator.b => 'Qualità percepita',
      KpiIndicator.c => 'Media voti',
      KpiIndicator.d => 'Insufficienze esami',
    };

IconData _indicatorIcon(KpiIndicator k) => switch (k) {
      KpiIndicator.a => Icons.event_busy_outlined,
      KpiIndicator.b => Icons.sentiment_satisfied_outlined,
      KpiIndicator.c => Icons.school_outlined,
      KpiIndicator.d => Icons.report_outlined,
    };

String _thresholdText(KpiIndicator k, KpiBand b) => switch (k) {
      KpiIndicator.a => '${k.threshold(b)} gg',
      KpiIndicator.d => '${k.threshold(b)}%',
      _ => k.threshold(b),
    };

class _AttentionItem {
  final int severity; // 0 = Non accettabile, 1 = Buono, 2 = Da compilare
  final double score; // più alto = più critico a parità di fascia
  final Color color;
  final String text;
  final String? detail;
  final Course course;
  final bool missingDelay;

  const _AttentionItem({
    required this.severity,
    required this.score,
    required this.color,
    required this.text,
    this.detail,
    required this.course,
    this.missingDelay = false,
  });
}

class _KpiCourseTabState extends ConsumerState<KpiCourseTab> {
  final _kpi = KpiService();
  final _schedule = ScheduleService();
  final _fmt = DateFormat('dd/MM/yyyy');
  List<Course> _courses = [];
  Course? _selected; // null = tutti i corsi
  List<AppUser> _attendees = [];
  Set<String>? _attendeeFilter;
  DateTime? _from;
  DateTime? _to;
  KpiAnalysis _an = KpiAnalysis(const []);

  static bool _open(Course c) =>
      c.courseStatus == CourseStatus.planning || c.courseStatus == CourseStatus.active;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final s = KpiService.semesterBounds(now.year, now.month <= 6 ? 1 : 2);
    _from = s.$1;
    _to = s.$2;
    _load();
  }

  void _load() {
    _courses = [
      ..._kpi.coursesForUser(
        directorId: widget.showAllCourses ? null : widget.directorUserId,
        allIfAdmin: widget.showAllCourses,
      )
    ]..sort((a, b) => (b.startDate ?? DateTime(2000)).compareTo(a.startDate ?? DateTime(2000)));
    if (_selected != null) {
      _selected = _courses.where((c) => c.id == _selected!.id).firstOrNull;
    }
    _syncAttendees();
    _recalc();
  }

  void _syncAttendees() {
    _attendees = _selected == null ? [] : _kpi.attendeesForCourse(_selected!);
    final ids = _attendees.map((u) => u.id).toSet();
    if (_attendeeFilter != null) {
      _attendeeFilter = _attendeeFilter!.intersection(ids);
      if (_attendeeFilter!.isEmpty || _attendeeFilter!.length == ids.length) {
        _attendeeFilter = null;
      }
    }
  }

  KpiAnalysis _analyzeScope(DateTime? from, DateTime? to) {
    if (_selected != null) {
      return _kpi.analyze([_selected!], from: from, to: to, attendeeIds: _attendeeFilter);
    }
    // Vista globale: corsi con dati nel periodo, più quelli ancora aperti.
    final all = _kpi.analyze(_courses, from: from, to: to);
    return KpiAnalysis(
        all.courses.where((k) => k.modules.isNotEmpty || _open(k.course)).toList());
  }

  void _recalc() {
    setState(() {
      _an = _analyzeScope(_from, _to);
    });
  }

  Future<void> _reload() async {
    await ref.read(authProvider).reloadDb();
    if (mounted) _load();
  }

  void _select(Course? c) {
    _selected = c;
    _attendeeFilter = null;
    _syncAttendees();
    _recalc();
  }

  void _setPeriod(DateTime? from, DateTime? to) {
    _from = from;
    _to = to;
    _recalc();
  }

  Future<void> _pickDate(bool from) async {
    final d = await showDatePicker(
      context: context,
      initialDate: (from ? _from : _to) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (d == null) return;
    if (from) {
      _from = d;
    } else {
      _to = d;
    }
    _recalc();
  }

  static bool _sameDay(DateTime? a, DateTime b) =>
      a != null && a.year == b.year && a.month == b.month && a.day == b.day;

  static List<(int, int)> _last4Semesters() {
    final now = DateTime.now();
    var y = now.year;
    var h = now.month <= 6 ? 1 : 2;
    final out = <(int, int)>[];
    for (var i = 0; i < 4; i++) {
      out.add((y, h));
      if (h == 2) {
        h = 1;
      } else {
        y -= 1;
        h = 2;
      }
    }
    return out.reversed.toList();
  }

  Course? _worstCourseFor(KpiIndicator k) {
    switch (k) {
      case KpiIndicator.a:
        return _an.maxDelay?.course;
      case KpiIndicator.b:
        return _an.lowestIq?.$1.course;
      case KpiIndicator.c:
        KpiCourse? low;
        for (final kc in _an.courses) {
          if (kc.avg != null && (low == null || kc.avg! < low.avg!)) low = kc;
        }
        return low?.course;
      case KpiIndicator.d:
        return _an.worst?.$1.course;
    }
  }

  List<_AttentionItem> _buildAttentionItems() {
    final items = <_AttentionItem>[];
    for (final kc in _an.courses) {
      final bandA = KpiIndicator.a.band(kc.delayDays);
      if (bandA == KpiBand.nonAccettabile || bandA == KpiBand.buono) {
        final note = kc.course.delayNote?.trim();
        items.add(_AttentionItem(
          severity: bandA == KpiBand.nonAccettabile ? 0 : 1,
          score: (kc.delayDays ?? 0) / 30.0,
          color: _bandColor(bandA),
          text: '${kc.course.title}: scostamento ${kc.delayDays} gg',
          detail: note != null && note.isNotEmpty ? note : null,
          course: kc.course,
        ));
      } else if (_open(kc.course) && kc.delayDays == null) {
        items.add(_AttentionItem(
          severity: 2,
          score: 0,
          color: kPrimary,
          text: '${kc.course.title}: scostamento lezioni da compilare',
          course: kc.course,
          missingDelay: true,
        ));
      }

      for (final m in kc.modules) {
        final prefix = _selected != null
            ? '${m.code} · ${m.info.name}'
            : '${m.code} · ${kc.course.title}';

        final bandB = KpiIndicator.b.band(m.iq);
        if (bandB == KpiBand.nonAccettabile || bandB == KpiBand.buono) {
          items.add(_AttentionItem(
            severity: bandB == KpiBand.nonAccettabile ? 0 : 1,
            score: (3.0 - m.iq!) / 2.0,
            color: _bandColor(bandB),
            text: '$prefix: qualità ${itNum(m.iq!, 2)} (${m.responses.length} quest.)',
            course: kc.course,
          ));
        }

        final bandC = KpiIndicator.c.band(m.avg);
        if (bandC == KpiBand.nonAccettabile || bandC == KpiBand.buono) {
          items.add(_AttentionItem(
            severity: bandC == KpiBand.nonAccettabile ? 0 : 1,
            score: (30.0 - m.avg!) / 12.0,
            color: _bandColor(bandC),
            text: '$prefix: media voti ${itNum(m.avg!, 2)} (${m.scores.length == 1 ? '1 voto' : '${m.scores.length} voti'})',
            course: kc.course,
          ));
        }

        final bandD = KpiIndicator.d.band(m.failPct);
        if (bandD == KpiBand.nonAccettabile || bandD == KpiBand.buono) {
          items.add(_AttentionItem(
            severity: bandD == KpiBand.nonAccettabile ? 0 : 1,
            score: m.failPct! / 100.0,
            color: _bandColor(bandD),
            text: '$prefix: insufficienze ${itNum(m.failPct!, 1)}% (${m.fails}/${m.exams} esami)',
            course: kc.course,
          ));
        }
      }
    }
    items.sort((a, b) {
      final sev = a.severity.compareTo(b.severity);
      if (sev != 0) return sev;
      return b.score.compareTo(a.score);
    });
    return items;
  }

  Future<void> _editDelay(Course course) async {
    final plannerDays = _kpi.plannerDelay(course);
    DateTime? lastLesson;
    for (final l in _schedule.getLessonsForCourse(course.id)) {
      if (lastLesson == null || l.date.isAfter(lastLesson)) lastLesson = l.date;
    }
    final daysCtrl = TextEditingController(text: course.delayDays?.toString() ?? '');
    final noteCtrl = TextEditingController(text: course.delayNote ?? '');
    var saving = false;
    String? errorMsg;

    Widget fieldLabel(String t) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(t,
              style: const TextStyle(color: kTextDim, fontSize: 12, fontWeight: FontWeight.w600)),
        );

    String missingPlannerMsg() {
      if (course.endDate == null && lastLesson == null) {
        return 'Stima dal planner non disponibile (mancano fine pianificata e lezioni in calendario).';
      }
      if (course.endDate == null) {
        return 'Stima dal planner non disponibile (manca fine pianificata; ultima lezione ${_fmt.format(lastLesson!)}).';
      }
      return 'Stima dal planner non disponibile (nessuna lezione in calendario; fine pianificata ${_fmt.format(course.endDate!)}).';
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDlg) {
        final rawDays = daysCtrl.text.trim();
        final manualDays = rawDays.isEmpty ? null : int.tryParse(rawDays);
        final psDays = course.delayWeeks == null ? null : course.delayWeeks! * 7;
        final effectiveDays = manualDays ?? psDays;
        final previewBand = KpiIndicator.a.band(effectiveDays);

        return AlertDialog(
          backgroundColor: kSurface,
          title: Text('Scostamento lezioni - ${course.title}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: kText, fontSize: 16, fontWeight: FontWeight.w600)),
          content: SizedBox(
            width: wideDialogW(context, 560),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: kCard,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kBorder),
                    ),
                    child: plannerDays != null
                        ? Row(children: [
                            const Icon(Icons.event_available_outlined, size: 18, color: kPrimary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Stima dal planner: $plannerDays gg',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: kText, fontSize: 13, fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Ultima lezione: ${_fmt.format(lastLesson!)} · Fine pianificata: ${_fmt.format(course.endDate!)}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: kTextDim, fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: saving
                                  ? null
                                  : () => setDlg(() => daysCtrl.text = '$plannerDays'),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              ),
                              child: const Text('Usa la stima'),
                            ),
                          ])
                        : Row(children: [
                            const Icon(Icons.info_outline, size: 18, color: kTextDim),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(missingPlannerMsg(),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: kTextDim, fontSize: 12)),
                            ),
                          ]),
                  ),
                  if (course.delayWeeks != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: kCard,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: kBorder),
                      ),
                      child: Row(children: [
                        const Icon(Icons.description_outlined, size: 16, color: kTextDim),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Ritardo sul PS: ${course.delayWeeks} ${course.delayWeeks == 1 ? 'settimana' : 'settimane'} ($psDays gg)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: kTextDim, fontSize: 12),
                          ),
                        ),
                        if (rawDays.isNotEmpty)
                          TextButton(
                            onPressed: saving ? null : () => setDlg(daysCtrl.clear),
                            child: const Text('Usa PS'),
                          ),
                      ]),
                    ),
                  ],
                  const SizedBox(height: 16),
                  fieldLabel('Giorni di scostamento (vuoto = torna al ritardo del PS)'),
                  TextField(
                    controller: daysCtrl,
                    enabled: !saving,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: const TextStyle(color: kText, fontSize: 13),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: psDays != null
                          ? 'Vuoto = usa ritardo PS ($psDays gg)'
                          : 'Es. 0, 5, 14',
                      suffixIcon: rawDays.isNotEmpty
                          ? IconButton(
                              tooltip: 'Svuota campo',
                              icon: const Icon(Icons.clear, size: 18, color: kTextDim),
                              onPressed: saving ? null : () => setDlg(daysCtrl.clear),
                            )
                          : null,
                    ),
                    onChanged: (_) => setDlg(() {}),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: kCard,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Anteprima fascia (indicatore a)',
                            style: TextStyle(
                                color: kTextDim, fontSize: 11, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        Row(children: [
                          Flexible(
                            child: Text(
                              effectiveDays == null
                                  ? 'Non rilevato'
                                  : '$effectiveDays gg${manualDays == null && psDays != null ? ' (da PS)' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: effectiveDays == null ? kTextDim : kText,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (previewBand != null) ...[
                            const SizedBox(width: 10),
                            Flexible(child: _bandPill(previewBand)),
                          ],
                        ]),
                        const SizedBox(height: 6),
                        Text(
                          'Ottimo ${_thresholdText(KpiIndicator.a, KpiBand.ottimo)} · '
                          'Buono ${_thresholdText(KpiIndicator.a, KpiBand.buono)} · '
                          'Non accettabile ${_thresholdText(KpiIndicator.a, KpiBand.nonAccettabile)}',
                          style: const TextStyle(color: kTextDim, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  fieldLabel('Causa dello scostamento'),
                  TextField(
                    controller: noteCtrl,
                    enabled: !saving,
                    minLines: 3,
                    maxLines: 5,
                    style: const TextStyle(color: kText, fontSize: 13),
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'Motivo dello scostamento o note esplicative (facoltativo)',
                    ),
                  ),
                  if (errorMsg != null) ...[
                    const SizedBox(height: 12),
                    Text(errorMsg!, style: const TextStyle(color: kError, fontSize: 12)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx, false),
              child: const Text('Annulla'),
            ),
            ElevatedButton.icon(
              onPressed: saving
                  ? null
                  : () async {
                      final t = daysCtrl.text.trim();
                      final parsed = t.isEmpty ? null : int.tryParse(t);
                      if (t.isNotEmpty && parsed == null) {
                        setDlg(() => errorMsg = 'Inserisci un numero intero valido.');
                        return;
                      }
                      setDlg(() {
                        saving = true;
                        errorMsg = null;
                      });
                      try {
                        await _kpi.saveDelay(course, parsed, noteCtrl.text);
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        if (ctx.mounted) {
                          setDlg(() {
                            saving = false;
                            errorMsg = 'Salvataggio non riuscito: $e';
                          });
                        }
                      }
                    },
              icon: saving
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.save_outlined, size: 16),
              label: Text(saving ? 'Salvataggio...' : 'Salva'),
            ),
          ],
        );
      }),
    );

    daysCtrl.dispose();
    noteCtrl.dispose();

    if (ok == true && mounted) {
      _load();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Scostamento aggiornato per ${course.title}')),
      );
    }
  }

  // ── Stampa MTOE-QU-01 ───────────────────────────────────────────────────

  Future<void> _printQu01() async {
    final db = GhDbService();
    final confFirme = db.amcData['conferimento_firme'] as Map? ?? const {};
    final quFirme = db.amcData['qu01_firme'] as Map? ?? const {};
    final courses = [..._courses]
      ..sort((a, b) => (_open(a) ? 0 : 1).compareTo(_open(b) ? 0 : 1));
    final delayCtrls = {
      for (final c in courses)
        c.id: TextEditingController(text: KpiService.delayOf(c)?.toString() ?? '')
    };
    final semCtrl = TextEditingController(text: KpiService.semesterLabel(_from, _to));
    final anaCtrl = TextEditingController(text: _savedAnalysis());
    final tmCtrl = TextEditingController(
        text: (quFirme['tm'] as String?) ?? (confFirme['tm'] as String?) ?? '');
    final emCtrl = TextEditingController(text: (quFirme['em'] as String?) ?? '');
    final qmCtrl = TextEditingController(text: (quFirme['qm'] as String?) ?? '');
    final initFirme = (tmCtrl.text.trim(), emCtrl.text.trim(), qmCtrl.text.trim());
    final sel = <String>{
      if (_selected != null) _selected!.id else ..._an.courses.map((k) => k.course.id)
    };
    if (sel.isEmpty) sel.add(courses.first.id);

    KpiQu01Data compose() {
      final scelti = courses.where((c) => sel.contains(c.id)).toList();
      return KpiQu01Data(
        semestre: semCtrl.text.trim(),
        analysis: _kpi.analyze(
          scelti,
          from: _from,
          to: _to,
          attendeeIds:
              scelti.length == 1 && scelti.first.id == _selected?.id ? _attendeeFilter : null,
          delayDays: {
            for (final c in scelti) c.id: int.tryParse(delayCtrls[c.id]!.text.trim())
          },
        ),
        analisiAzioni: anaCtrl.text.trim(),
        firmaTm: tmCtrl.text.trim(),
        firmaEm: emCtrl.text.trim(),
        firmaQm: qmCtrl.text.trim(),
      );
    }

    const fs = TextStyle(color: kText, fontSize: 13);
    InputDecoration dec(String hint) => InputDecoration(hintText: hint, isDense: true);
    Widget label(String t) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(t,
              style: const TextStyle(color: kTextDim, fontSize: 12, fontWeight: FontWeight.w600)),
        );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDlg) {
        final an = compose().analysis!;
        final anyNa = KpiIndicator.values.any((k) => an.result(k).band == KpiBand.nonAccettabile);
        return AlertDialog(
          backgroundColor: kSurface,
          title: const Text('Stampa MTOE-QU-01 (Indicatori di prestazione)',
              style: TextStyle(color: kText, fontSize: 16)),
          content: SizedBox(
            width: wideDialogW(context, 680),
            height: 560,
            child: ListView(children: [
              label('Semestre e anno'),
              TextField(controller: semCtrl, style: fs, decoration: dec('Es. 2° semestre 2026')),
              const SizedBox(height: 14),
              Row(children: [
                const Expanded(
                  child: Text('Corsi considerati e scostamento lezioni (giorni, indicatore a)',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: kTextDim, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
                TextButton(
                  onPressed: () => setDlg(() => sel.addAll(courses.map((c) => c.id))),
                  child: const Text('Tutti'),
                ),
              ]),
              for (final c in courses)
                Row(children: [
                  Checkbox(
                    value: sel.contains(c.id),
                    activeColor: kAccent,
                    onChanged: (v) => setDlg(() {
                      if (v == true) {
                        sel.add(c.id);
                      } else if (sel.length > 1) {
                        sel.remove(c.id);
                      }
                    }),
                  ),
                  Expanded(
                    child: Text('${c.title} · ${c.courseStatus.label}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: sel.contains(c.id) ? kText : kTextDim, fontSize: 13)),
                  ),
                  SizedBox(
                    width: 96,
                    child: TextField(
                      controller: delayCtrls[c.id],
                      enabled: sel.contains(c.id),
                      keyboardType: TextInputType.number,
                      style: fs,
                      decoration: dec('gg'),
                      onChanged: (_) => setDlg(() {}),
                    ),
                  ),
                ]),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: kCard,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: kBorder),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Esito calcolato',
                      style: TextStyle(color: kText, fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  for (final k in KpiIndicator.values)
                    () {
                      final r = an.result(k);
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(children: [
                          SizedBox(
                            width: 190,
                            child: Text('${k.name}) ${_shortTitle(k)}',
                                style: const TextStyle(color: kTextDim, fontSize: 12)),
                          ),
                          Text(r.text,
                              style: const TextStyle(
                                  color: kText, fontSize: 12, fontWeight: FontWeight.w600)),
                          if (r.band != null) ...[const SizedBox(width: 8), _bandPill(r.band!)],
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(r.note,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: kTextDim, fontSize: 11)),
                          ),
                        ]),
                      );
                    }(),
                ]),
              ),
              const SizedBox(height: 14),
              label(anyNa
                  ? 'Analisi e azioni proposte: obbligatoria, c\'è un valore non accettabile (MTOE 3.4)'
                  : 'Analisi e azioni proposte'),
              TextField(
                controller: anaCtrl,
                minLines: 3,
                maxLines: 6,
                style: fs,
                decoration: dec('Cause e azioni correttive o preventive: si può scrivere anche dopo, nel PDF scaricato'),
              ),
              const SizedBox(height: 14),
              label('Firme sul modulo (vuoto = solo la carica)'),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final (i, (l, ctl)) in [
                  ('Training Manager', tmCtrl),
                  ('Examination Manager', emCtrl),
                  ('Quality Manager', qmCtrl),
                ].indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(l, style: const TextStyle(color: kTextDim, fontSize: 10)),
                      const SizedBox(height: 4),
                      TextField(
                        controller: ctl,
                        minLines: 2,
                        maxLines: 3,
                        style: const TextStyle(color: kText, fontSize: 11),
                        decoration: dec('Nome e cognome'),
                      ),
                    ]),
                  ),
                ],
              ]),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
            ElevatedButton.icon(
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
              label: const Text('Scarica PDF MTOE-QU-01'),
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        );
      }),
    );

    if (ok == true) {
      final data = compose();
      final cur = (tmCtrl.text.trim(), emCtrl.text.trim(), qmCtrl.text.trim());
      if (cur != initFirme) {
        try {
          await db.saveAmc(Map<String, dynamic>.from(db.amcData)
            ..['qu01_firme'] = {'tm': cur.$1, 'em': cur.$2, 'qm': cur.$3});
        } catch (_) {}
      }
      if (widget.showAllCourses && anaCtrl.text.trim() != _savedAnalysis()) {
        await _saveAnalysis(anaCtrl.text);
      }
      await PdfExportService.downloadQu01(data);
    }
    for (final c in [semCtrl, anaCtrl, tmCtrl, emCtrl, qmCtrl, ...delayCtrls.values]) {
      c.dispose();
    }
  }

  // ── Filtro frequentatori (solo voti: i questionari sono anonimi) ─────────

  String _attendeeFilterLabel() => _attendeeFilter == null
      ? 'Tutti i frequentatori'
      : '${_attendeeFilter!.length} / ${_attendees.length} frequentatori';

  Future<void> _pickAttendees() async {
    final draft = Set<String>.from(_attendeeFilter ?? _attendees.map((u) => u.id));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: kSurface,
          title: const Text('Frequentatori (filtra i voti)',
              style: TextStyle(color: kText, fontSize: 16)),
          content: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                TextButton(
                  onPressed: () => setDlg(() => draft.addAll(_attendees.map((u) => u.id))),
                  child: const Text('Tutti'),
                ),
                TextButton(onPressed: () => setDlg(draft.clear), child: const Text('Nessuno')),
              ]),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView(shrinkWrap: true, children: [
                  for (final u in _attendees)
                    CheckboxListTile(
                      dense: true,
                      value: draft.contains(u.id),
                      activeColor: kAccent,
                      title: Text(u.fullName, style: const TextStyle(color: kText, fontSize: 13)),
                      onChanged: (v) =>
                          setDlg(() => v == true ? draft.add(u.id) : draft.remove(u.id)),
                    ),
                ]),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
            ElevatedButton(
              onPressed: draft.isEmpty ? null : () => Navigator.pop(ctx, true),
              child: const Text('Applica'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    _attendeeFilter = draft.length == _attendees.length ? null : Set.from(draft);
    _recalc();
  }

  // ── Pagina ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_courses.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.school_outlined, size: 36, color: kTextDim),
            const SizedBox(height: 12),
            const Text('Nessun corso disponibile',
                style: TextStyle(color: kText, fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _reload,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Ricarica dati'),
            ),
          ]),
        ),
      );
    }
    final c = _selected;
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 1100;
      // Istogramma sotto la tabella corsi (corta), a destra sotto i moduli (lunga).
      final left = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        c == null ? _coursesTable() : _modulesTable(),
        if (c == null) ...[const SizedBox(height: 16), _histogram()],
      ]);
      final right = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _attentionCard(),
        const SizedBox(height: 16),
        _semesterTrendCard(),
        if (c != null) ...[const SizedBox(height: 16), _histogram()],
      ]);
      return ListView(padding: const EdgeInsets.fromLTRB(24, 20, 24, 32), children: [
        _header(c),
        const SizedBox(height: 16),
        _filtersCard(c),
        const SizedBox(height: 16),
        _stepsCard(wide),
        _heading('Indicatori del periodo',
            'I quattro indicatori del MTOE 3.3 nelle fasce del MTOE-QU-01'),
        _tiles(),
        _heading(c == null ? 'Dettaglio per corso' : 'Dettaglio per modulo',
            c == null
                ? 'Valori per corso, cosa analizzare e andamento negli ultimi semestri'
                : 'Torna a «Tutti i corsi» in Ambito per il quadro complessivo'),
        _pair(wide, left, right),
        if (c != null) ...[
          const SizedBox(height: 16),
          QuestionnaireKpiCard(
            key: ValueKey('${c.id}|$_from|$_to'),
            course: c,
            modules: ReferenceService()
                    .getEffectiveCourseType(
                        c.courseTypeId, c.extensionTypeId, c.mamlCombinationId)
                    ?.modules ??
                const [],
            from: _from,
            to: _to,
          ),
        ],
      ]);
    });
  }

  // ── Percorso del semestre: scostamenti → analisi e azioni → stampa ──────

  String get _semKey => KpiService.semesterLabel(_from, _to);

  String _savedAnalysis() =>
      ((GhDbService().amcData['qu01_analisi'] as Map?)?[_semKey] as String?) ?? '';

  Future<void> _saveAnalysis(String text) async {
    final db = GhDbService();
    final all = Map<String, dynamic>.from(db.amcData['qu01_analisi'] as Map? ?? const {});
    if (text.trim().isEmpty) {
      all.remove(_semKey);
    } else {
      all[_semKey] = text.trim();
    }
    try {
      await db.saveAmc(Map<String, dynamic>.from(db.amcData)..['qu01_analisi'] = all);
    } catch (_) {
      showAppError('Salvataggio dell\'analisi non riuscito. Riprova.');
    }
    if (mounted) setState(() {});
  }

  Future<void> _editAnalysis() async {
    final items = _buildAttentionItems().where((i) => !i.missingDelay).toList();
    final ctrl = TextEditingController(text: _savedAnalysis());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kSurface,
        title: Text('Analisi e azioni proposte · $_semKey',
            style: const TextStyle(color: kText, fontSize: 16)),
        content: SizedBox(
          width: wideDialogW(context, 640),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                items.isEmpty
                    ? 'Tutti i valori sono in fascia Ottimo: l\'analisi è facoltativa.'
                    : 'Valori da spiegare (cause e azioni correttive o preventive):',
                style: const TextStyle(color: kTextDim, fontSize: 12)),
            const SizedBox(height: 6),
            for (final it in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: it.color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(it.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kText, fontSize: 12)),
                  ),
                ]),
              ),
            const SizedBox(height: 12),
            const Text('Testo che va sul MTOE-QU-01',
                style: TextStyle(color: kTextDim, fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            TextField(
              controller: ctrl,
              autofocus: true,
              minLines: 6,
              maxLines: 12,
              style: const TextStyle(color: kText, fontSize: 13),
              decoration: const InputDecoration(
                  hintText: 'Es. M10: media sotto 27 su un solo voto, si verifica al prossimo accertamento.'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salva')),
        ],
      ),
    );
    if (ok == true) await _saveAnalysis(ctrl.text);
    ctrl.dispose();
  }

  Widget _heading(String title, String sub) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 22, 2, 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(title,
              style: const TextStyle(color: kText, fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: kTextDim, fontSize: 12)),
          ),
        ]),
      );

  /// Un passo: numero (spunta se fatto), titolo, stato, azione.
  Widget _step(int n, String title, String status, Color statusColor, bool done, Widget? action) =>
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? kAccent.withValues(alpha: 0.18) : kPrimary.withValues(alpha: 0.18),
            border: Border.all(color: done ? kAccent : kPrimary),
          ),
          child: done
              ? const Icon(Icons.check, size: 16, color: kAccent)
              : Text('$n',
                  style: const TextStyle(color: kText, fontSize: 13, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: const TextStyle(color: kText, fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Text(status, style: TextStyle(color: statusColor, fontSize: 12)),
            if (action != null) ...[const SizedBox(height: 8), action],
          ]),
        ),
      ]);

  Widget _stepsCard(bool wide) {
    final courses = _an.courses;
    final missing = courses.where((k) => k.delayDays == null).toList();
    final values = _buildAttentionItems().where((i) => !i.missingDelay).toList();
    final red = values.where((i) => i.color == kError).length;
    final saved = _savedAnalysis();
    final isTm = widget.showAllCourses;

    final delayAction = courses.isEmpty
        ? null
        : PopupMenuButton<Course>(
            tooltip: 'Scegli il corso',
            color: kSurface,
            onSelected: _editDelay,
            itemBuilder: (_) => [
              for (final k in courses)
                PopupMenuItem(
                  value: k.course,
                  child: Text(
                      '${k.course.title} · ${k.delayDays == null ? 'da compilare' : '${k.delayDays} gg'}',
                      style: TextStyle(color: k.delayDays == null ? kWarning : kText, fontSize: 13)),
                ),
            ],
            child: IgnorePointer(
              child: OutlinedButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.edit_calendar_outlined, size: 16),
                label: Text(missing.isEmpty ? 'Modifica' : 'Compila'),
              ),
            ),
          );

    final steps = [
      _step(
        1,
        'Scostamento lezioni',
        courses.isEmpty
            ? 'Nessun corso nel periodo'
            : missing.isEmpty
                ? 'Compilato per ${courses.length == 1 ? 'il corso' : 'tutti i ${courses.length} corsi'}'
                : 'Da compilare: ${missing.map((k) => k.course.title).join(', ')}',
        missing.isEmpty ? kTextDim : kWarning,
        courses.isNotEmpty && missing.isEmpty,
        delayAction,
      ),
      _step(
        2,
        'Analisi e azioni',
        saved.isNotEmpty
            ? 'Scritta: ${saved.replaceAll('\n', ' ')}'
            : red > 0
                ? 'Obbligatoria: $red ${red == 1 ? 'valore non accettabile' : 'valori non accettabili'}'
                : values.isNotEmpty
                    ? 'Consigliata: ${values.length} ${values.length == 1 ? 'valore' : 'valori'} in fascia Buono'
                    : 'Facoltativa: tutto in fascia Ottimo',
        saved.isEmpty && red > 0 ? kError : kTextDim,
        saved.isNotEmpty,
        isTm
            ? OutlinedButton.icon(
                onPressed: _editAnalysis,
                icon: const Icon(Icons.edit_note, size: 18),
                label: Text(saved.isEmpty ? 'Scrivi' : 'Modifica'),
              )
            : const Text('A cura del Training Manager',
                style: TextStyle(color: kTextDim, fontSize: 11)),
      ),
      _step(
        3,
        'Stampa MTOE-QU-01',
        'PDF con indicatori, scostamenti e analisi, da firmare',
        kTextDim,
        false,
        ElevatedButton.icon(
          onPressed: _printQu01,
          icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
          label: const Text('Stampa'),
        ),
      ),
    ];
    return _card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Chiusura del periodo · $_semKey',
            style: const TextStyle(color: kText, fontSize: 15, fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        const Text('Ogni semestre, in quest\'ordine: i dati di qualità e voti arrivano da soli, '
            'lo scostamento e l\'analisi si scrivono qui.',
            style: TextStyle(color: kTextDim, fontSize: 12)),
        const SizedBox(height: 14),
        if (wide)
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, st) in steps.indexed) ...[
                if (i > 0) const VerticalDivider(width: 32, color: kBorder),
                Expanded(child: st),
              ],
            ]),
          )
        else
          for (final (i, st) in steps.indexed) ...[
            if (i > 0) const Divider(height: 24, color: kBorder),
            st,
          ],
      ]),
    );
  }

  Widget _header(Course? c) {
    final period = _from == null && _to == null
        ? 'intero periodo'
        : '${_from == null ? '...' : _fmt.format(_from!)} - ${_to == null ? '...' : _fmt.format(_to!)}';
    final n = _an.courses.length;
    final scope = c?.title ?? (n == 1 ? '1 corso' : '$n corsi');
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Analisi corsi',
              style: TextStyle(color: kText, fontSize: 20, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('$scope · $period',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: kTextDim, fontSize: 12)),
        ]),
      ),
      const SizedBox(width: 12),
      IconButton(
        tooltip: 'Ricarica dati',
        onPressed: _reload,
        icon: const Icon(Icons.refresh, color: kTextDim),
      ),
    ]);
  }

  Widget _filtersCard(Course? c) => _card(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _scopeBar(),
          const Divider(height: 16, color: kBorder),
          _periodBar(c),
        ]),
      );

  Widget _choice(String label, bool selected, VoidCallback onTap) => ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onTap(),
        selectedColor: kPrimary.withValues(alpha: 0.22),
        side: BorderSide(color: selected ? kPrimary : kBorder),
        labelStyle: TextStyle(color: selected ? kText : kTextDim, fontSize: 13),
      );

  Widget _rowLabel(String t) => SizedBox(
        width: 64,
        child: Text(t,
            style: const TextStyle(color: kTextDim, fontSize: 12, fontWeight: FontWeight.w600)),
      );

  Widget _scopeBar() {
    final open = _courses.where(_open).toList();
    final closed = _courses.where((c) => !_open(c)).toList();
    final sel = _selected;
    return Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      _rowLabel('Ambito'),
      _choice('Tutti i corsi', sel == null, () => _select(null)),
      for (final c in open) _choice(c.title, sel?.id == c.id, () => _select(c)),
      if (sel != null && !_open(sel)) _choice(sel.title, true, () {}),
      if (closed.isNotEmpty)
        PopupMenuButton<Course>(
          tooltip: 'Corsi conclusi',
          onSelected: _select,
          itemBuilder: (_) => [
            for (final c in closed)
              PopupMenuItem(value: c, child: Text('${c.title} · ${c.courseStatus.label}')),
          ],
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            decoration: BoxDecoration(
              border: Border.all(color: kBorder),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: Text('Conclusi (${closed.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kTextDim, fontSize: 13)),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.arrow_drop_down, size: 18, color: kTextDim),
            ]),
          ),
        ),
    ]);
  }

  Widget _periodBar(Course? c) {
    final sems = _last4Semesters();
    Widget dateChip(String l, DateTime? d, VoidCallback onTap) => ActionChip(
          avatar: const Icon(Icons.event, size: 16, color: kTextDim),
          label: Text('$l ${d == null ? '-' : _fmt.format(d)}',
              style: const TextStyle(color: kTextDim, fontSize: 13)),
          side: const BorderSide(color: kBorder),
          onPressed: onTap,
        );
    return Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      _rowLabel('Periodo'),
      for (final (yy, h) in sems)
        () {
          final b = KpiService.semesterBounds(yy, h);
          return _choice('$h° sem. $yy', _sameDay(_from, b.$1) && _sameDay(_to, b.$2),
              () => _setPeriod(b.$1, b.$2));
        }(),
      _choice('Intero periodo', _from == null && _to == null, () => _setPeriod(null, null)),
      dateChip('Da', _from, () => _pickDate(true)),
      dateChip('A', _to, () => _pickDate(false)),
      if (c != null && _attendees.isNotEmpty)
        Tooltip(
          message: 'Filtra solo i voti: i questionari sono anonimi',
          child: ActionChip(
            avatar: Icon(Icons.people_outline,
                size: 16, color: _attendeeFilter == null ? kTextDim : kPrimary),
            label: Text(_attendeeFilterLabel(),
                style: TextStyle(
                    color: _attendeeFilter == null ? kTextDim : kText, fontSize: 13)),
            side: BorderSide(color: _attendeeFilter == null ? kBorder : kPrimary),
            onPressed: _pickAttendees,
          ),
        ),
    ]);
  }

  Widget _card({required Widget child, EdgeInsets padding = const EdgeInsets.all(16)}) =>
      Material(
        color: kCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: kBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      );

  Widget _section(IconData icon, String title, String sub, Widget child) => _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 16, color: kTextDim),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kText, fontSize: 14, fontWeight: FontWeight.w600)),
            ),
          ]),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(sub, style: const TextStyle(color: kTextDim, fontSize: 11)),
          ],
          const SizedBox(height: 12),
          child,
        ]),
      );

  Widget _pair(bool wide, Widget a, Widget b) => wide
      ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 3, child: a),
          const SizedBox(width: 16),
          Expanded(flex: 2, child: b),
        ])
      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          a,
          const SizedBox(height: 16),
          b,
        ]);

  Widget _bandPill(KpiBand b) {
    final col = _bandColor(b);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 160),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: col.withValues(alpha: 0.16),
          border: Border.all(color: col.withValues(alpha: 0.6)),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(
            switch (b) {
              KpiBand.ottimo => Icons.check_circle_outline,
              KpiBand.buono => Icons.adjust,
              KpiBand.nonAccettabile => Icons.warning_amber_rounded,
            },
            size: 13,
            color: col,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(b.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: kText, fontSize: 11, fontWeight: FontWeight.w600)),
          ),
        ]),
      ),
    );
  }

  // ── Indicatori a..d ─────────────────────────────────────────────────────

  Widget _tiles() => LayoutBuilder(builder: (context, box) {
        final tiles = [for (final k in KpiIndicator.values) _tile(k)];
        if (box.maxWidth >= 900) {
          return IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, t) in tiles.indexed) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(child: t),
              ],
            ]),
          );
        }
        if (box.maxWidth < 560) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, t) in tiles.indexed) ...[
              if (i > 0) const SizedBox(height: 12),
              t,
            ],
          ]);
        }
        final w = (box.maxWidth - 12) / 2;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final t in tiles) SizedBox(width: w, child: t),
        ]);
      });

  Widget _tile(KpiIndicator k) {
    final r = _an.result(k);
    final sel = _selected;
    final canEditDelay = sel != null && k == KpiIndicator.a;
    final worstCourse = sel == null ? _worstCourseFor(k) : null;
    final VoidCallback? onTap = canEditDelay
        ? () => _editDelay(sel)
        : (worstCourse != null ? () => _select(worstCourse) : null);

    final delayNote = sel?.delayNote?.trim() ?? '';
    final missingOpen = sel != null && k == KpiIndicator.a && r.band == null && _open(sel);
    final fromPs = sel != null &&
        k == KpiIndicator.a &&
        sel.delayDays == null &&
        sel.delayWeeks != null;

    return _card(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        hoverColor: kPrimary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Tooltip(
                  message: '${k.name}) ${k.title}',
                  child: Row(children: [
                    Icon(_indicatorIcon(k),
                        size: 16, color: r.band == null ? kTextDim : _bandColor(r.band)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('${k.name}) ${_shortTitle(k)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: kTextDim, fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                  ]),
                ),
              ),
              if (canEditDelay) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Modifica scostamento lezioni',
                  icon: Icon(Icons.edit_outlined,
                      size: 16, color: missingOpen ? kPrimary : kTextDim),
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: const EdgeInsets.all(4),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _editDelay(sel),
                ),
              ] else if (worstCourse != null) ...[
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Seleziona il corso peggiore (${worstCourse.title})',
                  child: const Icon(Icons.north_east, size: 14, color: kTextDim),
                ),
              ],
            ]),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Flexible(
                child: Text(r.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: r.band == null ? kTextDim : kText,
                      fontSize: r.band == null ? 18 : 26,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    )),
              ),
              if (r.band != null) ...[
                const SizedBox(width: 8),
                Flexible(child: _bandPill(r.band!)),
              ],
            ]),
            const SizedBox(height: 12),
            Tooltip(
              message: 'Ottimo: ${_thresholdText(k, KpiBand.ottimo)} · '
                  'Buono: ${_thresholdText(k, KpiBand.buono)} · '
                  'Non accettabile: ${_thresholdText(k, KpiBand.nonAccettabile)}',
              child: SizedBox(
                height: 36,
                width: double.infinity,
                child: CustomPaint(painter: _BulletPainter(k, r.v, true)),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              r.band != null
                  ? 'Soglia ${r.band!.label}: ${_thresholdText(k, r.band!)}'
                  : 'Target Ottimo: ${_thresholdText(k, KpiBand.ottimo)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: r.band != null ? _bandColor(r.band) : kTextDim,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            if (canEditDelay && delayNote.isNotEmpty)
              Tooltip(
                message: delayNote,
                child: Text('Causa: $delayNote',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kText, fontSize: 11)),
              )
            else if (missingOpen)
              const Row(children: [
                Icon(Icons.edit_note_outlined, size: 14, color: kPrimary),
                SizedBox(width: 4),
                Expanded(
                  child: Text('Da compilare · clicca per inserire',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: kPrimary, fontSize: 11, fontWeight: FontWeight.w500)),
                ),
              ])
            else if (fromPs)
              Text('Calcolato da PS (${sel.delayWeeks} sett.)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kTextDim, fontSize: 11))
            else
              Text(r.note.isEmpty ? ' ' : r.note,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kTextDim, fontSize: 11)),
          ]),
        ),
      ),
    );
  }

  /// Cella di tabella: valore, fascia scritta e mini barra a fasce.
  Widget _metric(KpiIndicator k, double? v, String value, String sub) {
    final b = k.band(v);
    final line = b?.label ?? '';
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(
              TextSpan(text: value, children: [
                if (sub.isNotEmpty)
                  TextSpan(
                      text: '  $sub',
                      style: const TextStyle(
                          color: kTextDim, fontSize: 11, fontWeight: FontWeight.w400)),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: b == null ? kTextDim : kText,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()])),
          if (line.isNotEmpty) ...[
            const SizedBox(height: 2),
            Row(children: [
              if (b != null) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: _bandColor(b), shape: BoxShape.circle),
                ),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kTextDim, fontSize: 11)),
              ),
            ]),
          ],
          if (v != null) ...[
            const SizedBox(height: 4),
            SizedBox(
              height: 14,
              width: double.infinity,
              child: CustomPaint(painter: _BulletPainter(k, v, false)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _delayCell(KpiCourse kc) {
    final c = kc.course;
    final d = kc.delayDays;
    final b = KpiIndicator.a.band(d);
    final note = c.delayNote?.trim() ?? '';
    final missingOpen = d == null && _open(c);
    final fromPs = c.delayDays == null && c.delayWeeks != null;

    final tipParts = <String>[
      if (note.isNotEmpty) 'Causa: $note',
      if (fromPs) 'Valore calcolato dal PS (${c.delayWeeks} sett.)',
      if (missingOpen) 'Scostamento non compilato · clicca la matita per inserire',
    ];

    final content = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (missingOpen)
              const Text('da compilare',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: kPrimary,
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      fontWeight: FontWeight.w500))
            else
              Text.rich(
                TextSpan(text: d == null ? '-' : '$d gg', children: [
                  if (fromPs)
                    const TextSpan(
                        text: '  PS',
                        style: TextStyle(
                            color: kTextDim, fontSize: 10, fontWeight: FontWeight.w400)),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: b == null ? kTextDim : kText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            if (b != null) ...[
              const SizedBox(height: 2),
              Row(children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: _bandColor(b), shape: BoxShape.circle),
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(b.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kTextDim, fontSize: 11)),
                ),
              ]),
            ],
            if (note.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kTextDim, fontSize: 11)),
            ],
            if (d != null) ...[
              const SizedBox(height: 4),
              SizedBox(
                height: 14,
                width: double.infinity,
                child: CustomPaint(painter: _BulletPainter(KpiIndicator.a, d.toDouble(), false)),
              ),
            ],
          ],
        ),
      ),
      IconButton(
        tooltip: 'Modifica scostamento',
        icon: Icon(Icons.edit_outlined, size: 16, color: missingOpen ? kPrimary : kTextDim),
        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
        padding: const EdgeInsets.all(4),
        visualDensity: VisualDensity.compact,
        onPressed: () => _editDelay(c),
      ),
    ]);

    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: tipParts.isEmpty
          ? content
          : Tooltip(message: tipParts.join(' · '), child: content),
    );
  }

  Widget _headRow(List<(String, int)> cols) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          for (final (t, f) in cols)
            Expanded(
              flex: f,
              child: Text(t,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: kTextDim, fontSize: 11, fontWeight: FontWeight.w600)),
            ),
        ]),
      );

  Widget _emptyState() {
    final hasPeriod = _from != null || _to != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.inbox_outlined, size: 32, color: kTextDim),
          const SizedBox(height: 8),
          const Text('Nessun dato nel periodo',
              style: TextStyle(color: kText, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
            hasPeriod
                ? 'Prova a selezionare un altro semestre oppure imposta "Intero periodo".'
                : 'Nessun questionario, voto o esame registrato per questo ambito.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: kTextDim, fontSize: 12),
          ),
          if (hasPeriod) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _setPeriod(null, null),
              icon: const Icon(Icons.date_range_outlined, size: 16),
              label: const Text('Mostra intero periodo'),
            ),
          ],
        ]),
      ),
    );
  }

  String _num(double? v) => v == null ? '-' : itNum(v, 2);
  String _pct(double? v) => v == null ? '-' : '${itNum(v, 1)}%';

  Widget _coursesTable() {
    final rows = _an.courses;
    return _section(
      Icons.table_chart_outlined,
      'Corsi nel periodo',
      'Clic su un corso per il dettaglio per modulo · matita su a) per modificare lo scostamento',
      rows.isEmpty
          ? _emptyState()
          : Column(children: [
              _headRow(const [
                ('Corso', 12),
                ('a) Scostamento', 11),
                ('b) Qualità', 8),
                ('c) Media voti', 8),
                ('d) Insufficienze', 8),
              ]),
              for (final k in rows) ...[
                const Divider(height: 1, color: kBorder),
                InkWell(
                  onTap: () => _select(k.course),
                  hoverColor: kPrimary.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                    child: Row(children: [
                      Expanded(
                        flex: 12,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(k.course.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: kText, fontSize: 13, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text(
                                '${k.course.courseStatus.label} · ${k.modules.length == 1 ? '1 modulo' : '${k.modules.length} moduli'} con dati',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: kTextDim, fontSize: 11)),
                          ]),
                        ),
                      ),
                      Expanded(flex: 11, child: _delayCell(k)),
                      Expanded(
                        flex: 8,
                        child: _metric(KpiIndicator.b, k.iq, _num(k.iq),
                            k.responses.isEmpty ? '' : '${k.responses.length} quest.'),
                      ),
                      Expanded(
                        flex: 8,
                        child: _metric(KpiIndicator.c, k.avg, _num(k.avg),
                            k.scores.isEmpty ? '' : '${k.scores.length} voti'),
                      ),
                      Expanded(
                        flex: 8,
                        child: _metric(KpiIndicator.d, k.failPct, _pct(k.failPct),
                            k.exams == 0 ? '' : '${k.fails}/${k.exams} esami'),
                      ),
                    ]),
                  ),
                ),
              ],
            ]),
    );
  }

  Widget _modulesTable() {
    final mods = _an.courses.firstOrNull?.modules ?? const <KpiModule>[];
    return _section(
      Icons.view_list_outlined,
      'Moduli',
      'Solo i moduli con questionari, voti o esami nel periodo',
      mods.isEmpty
          ? _emptyState()
          : Column(children: [
              _headRow(const [
                ('Modulo', 3),
                ('b) Qualità percepita', 2),
                ('c) Media voti', 2),
                ('d) Insufficienze esami', 2),
              ]),
              for (final m in mods) ...[
                const Divider(height: 1, color: kBorder),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(children: [
                    Expanded(
                      flex: 3,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Text('${m.code}  ${m.info.name}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: kText, fontSize: 13)),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: _metric(KpiIndicator.b, m.iq, _num(m.iq),
                          m.responses.isEmpty ? '' : '${m.responses.length} quest.'),
                    ),
                    Expanded(
                      flex: 2,
                      child: _metric(KpiIndicator.c, m.avg, _num(m.avg),
                          m.scores.isEmpty ? '' : '${m.scores.length} voti'),
                    ),
                    Expanded(
                      flex: 2,
                      child: _metric(KpiIndicator.d, m.failPct, _pct(m.failPct),
                          m.exams == 0 ? '' : '${m.fails}/${m.exams} esami'),
                    ),
                  ]),
                ),
              ],
            ]),
    );
  }

  Widget _attentionCard() {
    final items = _buildAttentionItems().where((i) => !i.missingDelay).toList();
    final hasMeasured = KpiIndicator.values.any((k) => _an.result(k).band != null);
    return _section(
      Icons.assignment_late_outlined,
      'Da analizzare',
      'Valori fuori dalla fascia Ottimo: le cause vanno in «Analisi e azioni» (MTOE 3.4)',
      items.isEmpty
          ? (hasMeasured
              ? const Row(children: [
                  Icon(Icons.check_circle_outline, size: 18, color: kAccent),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text('Tutti gli indicatori in fascia Ottimo',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: kAccent, fontSize: 13, fontWeight: FontWeight.w500)),
                  ),
                ])
              : const Row(children: [
                  Icon(Icons.info_outline, size: 18, color: kTextDim),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text('Nessun dato rilevato nel periodo',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: kTextDim, fontSize: 12)),
                  ),
                ]))
          : Column(children: [
              for (final (i, it) in items.indexed) ...[
                if (i > 0) const Divider(height: 1, color: kBorder),
                InkWell(
                  onTap: _selected == null
                      ? () => _select(it.course)
                      : (it.missingDelay ? () => _editDelay(it.course) : null),
                  hoverColor: kPrimary.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    child: Row(children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(color: it.color, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(it.text,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: kText, fontSize: 12)),
                            if (it.detail != null) ...[
                              const SizedBox(height: 2),
                              Text('Causa: ${it.detail}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: kTextDim, fontSize: 11)),
                            ],
                          ],
                        ),
                      ),
                      if (_selected == null || it.missingDelay) ...[
                        const SizedBox(width: 8),
                        Icon(
                          _selected == null ? Icons.chevron_right : Icons.edit_outlined,
                          size: 16,
                          color: kTextDim,
                        ),
                      ],
                    ]),
                  ),
                ),
              ],
            ]),
    );
  }

  Widget _semesterTrendCard() {
    final sems = _last4Semesters();
    final now = DateTime.now();
    final curY = now.year;
    final curH = now.month <= 6 ? 1 : 2;
    final scopeSub = _selected == null
        ? 'tutti i corsi'
        : '${_selected!.title}${_attendeeFilter == null ? '' : ' (filtrato)'}';

    return _section(
      Icons.timeline_outlined,
      'Andamento per semestre',
      'Ultimi 4 semestri · $scopeSub · clic per impostare il periodo',
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, (yy, hh)) in sems.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            () {
              final b = KpiService.semesterBounds(yy, hh);
              final an = _analyzeScope(b.$1, b.$2);
              final isCurrent = yy == curY && hh == curH;
              final isSelected = _sameDay(_from, b.$1) && _sameDay(_to, b.$2);
              final tip = [
                for (final k in KpiIndicator.values)
                  () {
                    final r = an.result(k);
                    return '${k.name}) ${r.text}${r.band == null ? '' : ' (${r.band!.label})'}';
                  }()
              ].join('\n');

              return Expanded(
                child: Tooltip(
                  message: '$hh° semestre $yy\n$tip',
                  child: Material(
                    color: isSelected
                        ? kPrimary.withValues(alpha: 0.12)
                        : (isCurrent ? kAccent.withValues(alpha: 0.06) : kSurface),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: BorderSide(
                        color: isSelected
                            ? kPrimary
                            : (isCurrent ? kAccent.withValues(alpha: 0.55) : kBorder),
                        width: isSelected ? 1.5 : 1.0,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _setPeriod(b.$1, b.$2),
                      hoverColor: kPrimary.withValues(alpha: 0.06),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('$hh° sem. $yy',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isSelected ? kText : (isCurrent ? kAccent : kTextDim),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                )),
                            const SizedBox(height: 4),
                            Text(
                              isCurrent ? 'Corrente' : (isSelected ? 'Attivo' : ' '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isCurrent ? kAccent : kPrimary,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            for (final k in KpiIndicator.values)
                              () {
                                final r = an.result(k);
                                final valStr = r.band == null ? '-' : r.text;
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 2),
                                  child: Row(children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: r.band == null ? kBorder : _bandColor(r.band),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text('${k.name}) ${switch (k) {
                                            KpiIndicator.a => 'Scost.',
                                            KpiIndicator.b => 'Qualità',
                                            KpiIndicator.c => 'Voti',
                                            KpiIndicator.d => 'Insuff.',
                                          }}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              color: kTextDim,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600)),
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      flex: 4,
                                      child: Text(valStr,
                                          textAlign: TextAlign.right,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: r.band == null ? kTextDim : kText,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          )),
                                    ),
                                  ]),
                                );
                              }(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }(),
          ],
        ]),
      ),
    );
  }

  Widget _histogram() {
    const edges = [18.0, 20.0, 22.5, 25.0, 27.5];
    const labels = ['< 18', '18-20', '20-22,5', '22,5-25', '25-27,5', '27,5-30'];
    final counts = List.filled(labels.length, 0);
    for (final s in _an.scores) {
      var i = 0;
      while (i < edges.length && s >= edges[i]) {
        i++;
      }
      counts[i]++;
    }
    final total = _an.scores.length;
    final top = counts.fold(0, max);
    Widget legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(t,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: kTextDim, fontSize: 11)),
          ),
        ]);
    return _section(
      Icons.bar_chart_rounded,
      'Distribuzione dei voti',
      total == 0
          ? 'Nessun voto nel periodo'
          : '$total voti · media ${itNum(_an.avg!, 2)} · sufficienza da 22,5',
      total == 0
          ? const Row(children: [
              Icon(Icons.bar_chart_outlined, size: 18, color: kTextDim),
              SizedBox(width: 8),
              Expanded(
                child: Text('Nessun voto registrato nel periodo selezionato',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: kTextDim, fontSize: 12)),
              ),
            ])
          : Column(children: [
              SizedBox(
                height: 160,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (var i = 0; i < labels.length; i++)
                    Expanded(
                      child: Tooltip(
                        message:
                            '${labels[i]}: ${counts[i]} voti (${itNum(counts[i] * 100 / total, 1)}%)',
                        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                          Text('${counts[i]}',
                              style: const TextStyle(
                                color: kText,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              )),
                          const SizedBox(height: 4),
                          Container(
                            width: 28,
                            height: top == 0 ? 0 : 128 * counts[i] / top,
                            decoration: BoxDecoration(
                              color: i < 3 ? kError : kPrimary,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                            ),
                          ),
                        ]),
                      ),
                    ),
                ]),
              ),
              Container(height: 1, color: kBorder),
              const SizedBox(height: 4),
              Row(children: [
                for (final l in labels)
                  Expanded(
                    child: Text(l,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kTextDim, fontSize: 10)),
                  ),
              ]),
              const SizedBox(height: 12),
              Wrap(spacing: 16, runSpacing: 8, children: [
                legend(kError, 'Insufficiente (sotto 22,5)'),
                legend(kPrimary, 'Sufficiente'),
              ]),
            ]),
    );
  }
}

/// Barra a tre fasce (Non accettabile / Buono / Ottimo) con il valore come
/// marcatore a triangolo; con [ticks] scrive le soglie leggibili sotto la barra.
class _BulletPainter extends CustomPainter {
  final KpiIndicator k;
  final double? v;
  final bool ticks;

  _BulletPainter(this.k, this.v, this.ticks);

  static (double, double, List<(double, KpiBand)>) _scale(KpiIndicator k) => switch (k) {
        KpiIndicator.a => (0, 30, [(10, KpiBand.ottimo), (20, KpiBand.buono), (30, KpiBand.nonAccettabile)]),
        KpiIndicator.b => (1, 3, [(1.8, KpiBand.nonAccettabile), (2.5, KpiBand.buono), (3, KpiBand.ottimo)]),
        KpiIndicator.c => (18, 30, [(22, KpiBand.nonAccettabile), (27, KpiBand.buono), (30, KpiBand.ottimo)]),
        KpiIndicator.d => (0, 100, [(30, KpiBand.ottimo), (50, KpiBand.buono), (100, KpiBand.nonAccettabile)]),
      };

  static String _tick(KpiIndicator k, double t) => switch (k) {
        KpiIndicator.b => itNum(t, 2),
        KpiIndicator.d => '${t.round()}%',
        _ => '${t.round()}',
      };

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    final (lo, hi, segs) = _scale(k);
    final barH = ticks ? 8.0 : 5.0;
    final top = ticks ? 8.0 : 5.0;
    double x(double t) => ((t - lo) / (hi - lo)).clamp(0.0, 1.0) * size.width;

    void paintLabel(String text, double centerX, {double alpha = 1.0}) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: kTextDim.withValues(alpha: alpha),
            fontSize: 10,
            fontWeight: alpha == 1.0 ? FontWeight.w500 : FontWeight.w400,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = (centerX - tp.width / 2).clamp(0.0, max(0.0, size.width - tp.width)).toDouble();
      tp.paint(canvas, Offset(dx, top + barH + 5));
    }

    var start = lo;
    final internalXs = <double>[];
    for (final (end, band) in segs) {
      final left = x(start) + (start == lo ? 0 : 1);
      final right = x(end) - (end == hi ? 0 : 1);
      if (right > left) {
        final r = Rect.fromLTRB(left, top, right, top + barH);
        canvas.drawRRect(
          RRect.fromRectAndRadius(r, const Radius.circular(3)),
          Paint()..color = _bandColor(band).withValues(alpha: 0.36),
        );
      }
      if (ticks && end != hi) {
        final tx = x(end);
        internalXs.add(tx);
        canvas.drawLine(
          Offset(tx, top + barH + 1),
          Offset(tx, top + barH + 4),
          Paint()
            ..color = kTextDim.withValues(alpha: 0.5)
            ..strokeWidth = 1,
        );
        paintLabel(_tick(k, end), tx);
      }
      start = end;
    }

    if (ticks && internalXs.isNotEmpty) {
      if (internalXs.first > 28) {
        paintLabel(_tick(k, lo), 0, alpha: 0.65);
      }
      if (size.width - internalXs.last > 28) {
        paintLabel('${_tick(k, hi)}${k == KpiIndicator.a ? '+' : ''}', size.width, alpha: 0.65);
      }
    }

    if (v != null) {
      final triW = ticks ? 4.5 : 3.0;
      final triH = ticks ? 5.5 : 3.5;
      final cx = x(v!).clamp(triW, max(triW, size.width - triW)).toDouble();
      final tri = Path()
        ..moveTo(cx - triW, top - triH - 1)
        ..lineTo(cx + triW, top - triH - 1)
        ..lineTo(cx, top - 1)
        ..close();
      final halo = Paint()
        ..color = kCard
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round;
      final fill = Paint()..color = kText;
      canvas.drawPath(tri, halo);
      canvas.drawPath(tri, fill);

      final barMarker = RRect.fromRectAndRadius(
        Rect.fromLTRB(cx - 1.5, top - 1, cx + 1.5, top + barH + 1),
        const Radius.circular(1.5),
      );
      canvas.drawRRect(barMarker, Paint()..color = kCard);
      canvas.drawRRect(barMarker, fill);
    }
  }

  @override
  bool shouldRepaint(_BulletPainter o) => o.v != v || o.k != k || o.ticks != ticks;
}
