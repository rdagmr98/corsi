import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../models/course_models.dart';
import '../../models/reference_models.dart';
import '../../models/user_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/gh_db_service.dart';
import '../../services/kpi_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/questionnaire_service.dart';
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

/// Verifica che la firma contenga un nome oltre all'eventuale riga della carica.
bool _hasSignerName(String t) {
  final lines = t.trim().split('\n');
  final rest = (lines.first.toUpperCase().contains('MANAGER') ? lines.skip(1) : lines)
      .join('\n')
      .trim();
  return rest.isNotEmpty;
}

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

class _KpiCourseTabState extends ConsumerState<KpiCourseTab>
    with TickerProviderStateMixin {
  final _kpi = KpiService();
  final _schedule = ScheduleService();
  final _questionnaires = QuestionnaireService();
  final _fmt = DateFormat('dd/MM/yyyy');
  late TabController _tabCtrl;
  List<Course> _courses = [];
  Course? _selected; // null = tutti i corsi
  List<AppUser> _attendees = [];
  Set<String>? _attendeeFilter;
  DateTime? _from;
  DateTime? _to;
  KpiAnalysis _an = KpiAnalysis(const []);
  Map<String, KpiBand?> _courseWorstBands = const {};

  // Stato della scheda MTOE-QU-01 (solo TM)
  final _semCtrl = TextEditingController();
  final Map<KpiIndicator, TextEditingController> _anaCtrls = {
    for (final k in KpiIndicator.values) k: TextEditingController(),
  };
  final _tmCtrl = TextEditingController();
  final _emCtrl = TextEditingController();
  final _qmCtrl = TextEditingController();
  (String, String, String) _initFirme = ('', '', '');
  final Set<String> _qu01SelectedIds = {};
  bool _qu01Busy = false;

  int get _tabCount => widget.showAllCourses ? 3 : 2;

  static bool _open(Course c) =>
      c.courseStatus == CourseStatus.planning || c.courseStatus == CourseStatus.active;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: _tabCount, vsync: this);
    final now = DateTime.now();
    final s = KpiService.semesterBounds(now.year, now.month <= 6 ? 1 : 2);
    _from = s.$1;
    _to = s.$2;
    _load(syncQu01Fields: true, resetQu01Selection: true);
  }

  @override
  void didUpdateWidget(covariant KpiCourseTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showAllCourses != widget.showAllCourses) {
      final nextIndex = _tabCtrl.index.clamp(0, _tabCount - 1);
      _tabCtrl.dispose();
      _tabCtrl = TabController(length: _tabCount, initialIndex: nextIndex, vsync: this);
      _load(syncQu01Fields: true, resetQu01Selection: true);
    } else if (oldWidget.directorUserId != widget.directorUserId) {
      _load(syncQu01Fields: true, resetQu01Selection: true);
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _semCtrl.dispose();
    for (final c in _anaCtrls.values) {
      c.dispose();
    }
    _tmCtrl.dispose();
    _emCtrl.dispose();
    _qmCtrl.dispose();
    super.dispose();
  }

  void _load({bool syncQu01Fields = false, bool resetQu01Selection = false}) {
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
    if (syncQu01Fields) _loadQu01SavedFields();
    if (resetQu01Selection || _qu01SelectedIds.isEmpty) {
      _syncQu01SelectionToScope();
    } else {
      final valid = _courses.map((c) => c.id).toSet();
      _qu01SelectedIds.removeWhere((id) => !valid.contains(id));
      if (_qu01SelectedIds.isEmpty && _courses.isNotEmpty) {
        _syncQu01SelectionToScope();
      }
    }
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

  static KpiBand? _worstBandOf(KpiCourse kc) {
    if (!_open(kc.course) && kc.modules.isEmpty) return null;
    final single = KpiAnalysis([kc]);
    KpiBand? worst;
    for (final k in KpiIndicator.values) {
      final b = single.result(k).band;
      if (b != null && (worst == null || b.index < worst.index)) {
        worst = b;
      }
    }
    return worst;
  }

  void _recalc() {
    final all = _kpi.analyze(_courses, from: _from, to: _to);
    final bands = {
      for (final kc in all.courses) kc.course.id: _worstBandOf(kc),
    };
    setState(() {
      _an = _analyzeScope(_from, _to);
      _courseWorstBands = bands;
    });
  }

  Future<void> _reload() async {
    await ref.read(authProvider).reloadDb();
    if (mounted) _load(syncQu01Fields: true);
  }

  void _select(Course? c) {
    _selected = c;
    _attendeeFilter = null;
    _syncAttendees();
    _recalc();
    _syncQu01SelectionToScope();
  }

  void _setPeriod(DateTime? from, DateTime? to) {
    _from = from;
    _to = to;
    _recalc();
    _loadQu01AnalysisForSemester();
    if (_selected == null) _syncQu01SelectionToScope();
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
    _loadQu01AnalysisForSemester();
    if (_selected == null) _syncQu01SelectionToScope();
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

  // ── Scheda MTOE-QU-01 (solo TM) ─────────────────────────────────────────

  String get _semKey => KpiService.semesterLabel(_from, _to);

  String _courseTypeCode(Course c) {
    final base = ReferenceService()
            .getEffectiveCourseType(c.courseTypeId, c.extensionTypeId, c.mamlCombinationId)
            ?.code ??
        c.courseTypeId.toUpperCase();
    return c.extensionTypeId != null ? '$base+MIL' : base;
  }

  List<ModuleInfo> _modulesFor(Course c) =>
      ReferenceService()
          .getEffectiveCourseType(c.courseTypeId, c.extensionTypeId, c.mamlCombinationId)
          ?.modules ??
      const [];

  List<Course> _qu01Courses() => [..._courses]
    ..sort((a, b) => (_open(a) ? 0 : 1).compareTo(_open(b) ? 0 : 1));

  void _syncQu01SelectionToScope() {
    _qu01SelectedIds.clear();
    if (_selected != null) {
      _qu01SelectedIds.add(_selected!.id);
    } else {
      _qu01SelectedIds.addAll(_an.courses.map((k) => k.course.id));
      if (_qu01SelectedIds.isEmpty && _courses.isNotEmpty) {
        _qu01SelectedIds.add(_qu01Courses().first.id);
      }
    }
  }

  Map<String, String> _savedQu01AnalysisMap() {
    final rawAll = GhDbService().amcData['qu01_analisi'];
    final rawSem = rawAll is Map ? rawAll[_semKey] : null;
    if (rawSem is! Map) return const {};
    return {
      for (final k in KpiIndicator.values)
        k.name: rawSem[k.name] is String ? (rawSem[k.name] as String) : '',
    };
  }

  void _loadQu01AnalysisForSemester() {
    _semCtrl.text = KpiService.semesterLabel(_from, _to);
    final saved = _savedQu01AnalysisMap();
    for (final k in KpiIndicator.values) {
      _anaCtrls[k]!.text = saved[k.name] ?? '';
    }
  }

  void _loadQu01SavedFields() {
    final db = GhDbService();
    final confFirme = db.amcData['conferimento_firme'] as Map? ?? const {};
    final quFirme = db.amcData['qu01_firme'] as Map? ?? const {};
    _tmCtrl.text = (quFirme['tm'] as String?) ?? (confFirme['tm'] as String?) ?? '';
    _emCtrl.text = (quFirme['em'] as String?) ?? '';
    _qmCtrl.text = (quFirme['qm'] as String?) ?? '';
    _initFirme = (_tmCtrl.text.trim(), _emCtrl.text.trim(), _qmCtrl.text.trim());
    _loadQu01AnalysisForSemester();
  }

  Map<String, String> _currentQu01AnalysisMap() => {
        for (final k in KpiIndicator.values) k.name: _anaCtrls[k]!.text.trim(),
      };

  Map<String, dynamic> _withUpdatedQu01Analysis(Map<String, dynamic> amc) {
    final all = Map<String, dynamic>.from(amc['qu01_analisi'] as Map? ?? const {});
    final cur = _currentQu01AnalysisMap();
    if (cur.values.every((v) => v.isEmpty)) {
      all.remove(_semKey);
    } else {
      all[_semKey] = cur;
    }
    return Map<String, dynamic>.from(amc)..['qu01_analisi'] = all;
  }

  (List<Course>, KpiAnalysis) _composeQu01Analysis() {
    final scelti = _qu01Courses().where((c) => _qu01SelectedIds.contains(c.id)).toList();
    final an = _kpi.analyze(
      scelti,
      from: _from,
      to: _to,
      attendeeIds:
          scelti.length == 1 && scelti.first.id == _selected?.id ? _attendeeFilter : null,
      delayDays: {for (final c in scelti) c.id: KpiService.delayOf(c)},
    );
    return (scelti, an);
  }

  List<String> _qu01Missing(List<Course> scelti, KpiAnalysis an) {
    final missing = <String>[];
    if (_semCtrl.text.trim().isEmpty) {
      missing.add('Semestre e anno');
    }
    if (scelti.isEmpty) {
      missing.add('Almeno un corso considerato');
    }
    for (final c in scelti) {
      if (KpiService.delayOf(c) == null) {
        missing.add('Scostamento: ${c.title}');
      }
    }
    for (final k in KpiIndicator.values) {
      final b = an.result(k).band;
      if (b == KpiBand.nonAccettabile &&
          _anaCtrls[k]!.text.trim().isEmpty) {
        missing.add('Analisi indicatore ${k.name}) ${_shortTitle(k)} (fascia ${b!.label})');
      }
    }
    if (!_hasSignerName(_tmCtrl.text)) missing.add('Firma Training Manager');
    if (!_hasSignerName(_emCtrl.text)) missing.add('Firma Examination Manager');
    if (!_hasSignerName(_qmCtrl.text)) missing.add('Firma Quality Manager');
    return missing;
  }

  Future<void> _saveQu01Draft() async {
    if (_qu01Busy) return;
    setState(() => _qu01Busy = true);
    try {
      final db = GhDbService();
      await db.saveAmc(_withUpdatedQu01Analysis(db.amcData));
      if (mounted) showAppInfo('Bozza MTOE-QU-01 salvata ($_semKey)');
    } catch (_) {
      showAppError('Salvataggio della bozza non riuscito. Riprova.');
    } finally {
      if (mounted) setState(() => _qu01Busy = false);
    }
  }

  Future<void> _downloadQu01() async {
    if (_qu01Busy) return;
    final (scelti, an) = _composeQu01Analysis();
    if (_qu01Missing(scelti, an).isNotEmpty) return;
    setState(() => _qu01Busy = true);
    try {
      final db = GhDbService();
      final curFirme = (_tmCtrl.text.trim(), _emCtrl.text.trim(), _qmCtrl.text.trim());
      final firmeChanged = curFirme != _initFirme;
      final savedAna = _savedQu01AnalysisMap();
      final curAna = _currentQu01AnalysisMap();
      final anaChanged =
          KpiIndicator.values.any((k) => (savedAna[k.name] ?? '') != curAna[k.name]);
      if (firmeChanged || anaChanged) {
        var next = Map<String, dynamic>.from(db.amcData);
        if (firmeChanged) {
          next['qu01_firme'] = {'tm': curFirme.$1, 'em': curFirme.$2, 'qm': curFirme.$3};
        }
        if (anaChanged) {
          next = _withUpdatedQu01Analysis(next);
        }
        try {
          await db.saveAmc(next);
          if (firmeChanged) _initFirme = curFirme;
        } catch (_) {
          showAppError('Salvataggio dei dati MTOE-QU-01 non riuscito. Riprova.');
        }
      }
      final analisiAzioni = [
        for (final k in KpiIndicator.values)
          if (curAna[k.name]!.isNotEmpty) '${k.name}) ${_shortTitle(k)}: ${curAna[k.name]}',
      ].join('\n');
      final data = KpiQu01Data(
        semestre: _semCtrl.text.trim(),
        analysis: an,
        analisiAzioni: analisiAzioni,
        firmaTm: curFirme.$1,
        firmaEm: curFirme.$2,
        firmaQm: curFirme.$3,
      );
      await PdfExportService.downloadQu01(data);
    } catch (e) {
      showAppError('Generazione del PDF non riuscita: $e');
    } finally {
      if (mounted) setState(() => _qu01Busy = false);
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
            width: wideDialogW(context, 360),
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
      final content = Padding(
        padding: EdgeInsets.fromLTRB(wide ? 20 : 16, 16, wide ? 20 : 16, 16),
        child: wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(width: 260, child: _sidebar(c)),
                const SizedBox(width: 16),
                Expanded(child: _rightPane(c, wide: true)),
              ])
            : _rightPane(c, wide: false),
      );
      return box.hasBoundedHeight ? content : SizedBox(height: 760, child: content);
    });
  }

  Widget _sidebar(Course? sel) {
    final open = _courses.where(_open).toList();
    final closed = _courses.where((c) => !_open(c)).toList();

    Widget item({
      required bool selected,
      required VoidCallback onTap,
      required Widget leading,
      required String title,
      required String sub,
    }) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: InkWell(
            onTap: onTap,
            hoverColor: kPrimary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: selected ? kPrimary.withValues(alpha: 0.18) : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: selected ? kPrimary : Colors.transparent),
              ),
              child: Row(children: [
                leading,
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: kText,
                        fontSize: 13,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kTextDim, fontSize: 11),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
        );

    Widget sectionLabel(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(6, 12, 6, 6),
          child: Text(
            t,
            style: const TextStyle(color: kTextDim, fontSize: 11, fontWeight: FontWeight.w700),
          ),
        );

    Widget courseItem(Course c) {
      final band = _courseWorstBands[c.id];
      return item(
        selected: sel?.id == c.id,
        onTap: () => _select(c),
        leading: Tooltip(
          message: band == null
              ? 'Nessun dato nel periodo'
              : 'Fascia peggiore nel periodo: ${band.label}',
          child: Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: _bandColor(band), shape: BoxShape.circle),
          ),
        ),
        title: c.title,
        sub: '${_courseTypeCode(c)} · ${c.courseStatus.label}',
      );
    }

    return _card(
      padding: EdgeInsets.zero,
      child: ListView(
        padding: const EdgeInsets.all(10),
        children: [
          item(
            selected: sel == null,
            onTap: () => _select(null),
            leading: Icon(Icons.apps_rounded, size: 17, color: sel == null ? kPrimary : kTextDim),
            title: 'Tutti i corsi',
            sub: '${open.length} in corso · ${closed.length} conclusi',
          ),
          if (open.isNotEmpty) ...[
            sectionLabel('In corso (${open.length})'),
            for (final c in open) courseItem(c),
          ],
          if (closed.isNotEmpty) ...[
            sectionLabel('Conclusi (${closed.length})'),
            for (final c in closed) courseItem(c),
          ],
        ],
      ),
    );
  }

  Widget _scopeDropdown(Course? sel) {
    final open = _courses.where(_open).toList();
    final closed = _courses.where((c) => !_open(c)).toList();
    return _card(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Row(children: [
        _rowLabel('Ambito'),
        Expanded(
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: sel?.id ?? '__all__',
              isExpanded: true,
              dropdownColor: kCard,
              iconEnabledColor: kTextDim,
              onChanged: (v) => _select(
                v == null || v == '__all__' ? null : _courses.where((c) => c.id == v).firstOrNull,
              ),
              items: [
                DropdownMenuItem(
                  value: '__all__',
                  child: Row(children: [
                    const Icon(Icons.apps_rounded, size: 16, color: kPrimary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Tutti i corsi (${_courses.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: kText, fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ]),
                ),
                for (final c in [...open, ...closed])
                  DropdownMenuItem(
                    value: c.id,
                    child: Row(children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _bandColor(_courseWorstBands[c.id]),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${c.title} · ${_courseTypeCode(c)} · ${c.courseStatus.label}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: kText, fontSize: 13),
                        ),
                      ),
                    ]),
                  ),
              ],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _rightPane(Course? c, {required bool wide}) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!wide) ...[
            _scopeDropdown(c),
            const SizedBox(height: 12),
          ],
          _header(c),
          const SizedBox(height: 12),
          _periodCard(c),
          const SizedBox(height: 12),
          _tabBar(),
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                _indicatorsTab(c),
                _questionnairesTab(c),
                if (widget.showAllCourses) _qu01Tab(),
              ],
            ),
          ),
        ],
      );

  Widget _tabBar() => Container(
        decoration: BoxDecoration(
          color: kCard,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kBorder),
        ),
        padding: const EdgeInsets.all(4),
        child: TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          dividerColor: Colors.transparent,
          indicatorSize: TabBarIndicatorSize.tab,
          indicator: BoxDecoration(
            color: kPrimary.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: kPrimary),
          ),
          splashBorderRadius: BorderRadius.circular(7),
          labelColor: kText,
          unselectedLabelColor: kTextDim,
          labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          unselectedLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          tabs: [
            _tabItem(Icons.analytics_outlined, 'Indicatori'),
            _tabItem(Icons.quiz_outlined, 'Questionari'),
            if (widget.showAllCourses) _tabItem(Icons.assignment_outlined, 'Modulo QU-01'),
          ],
        ),
      );

  Tab _tabItem(IconData icon, String label) => Tab(
        height: 36,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 16),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ]),
        ),
      );

  Widget _indicatorsTab(Course? c) => LayoutBuilder(builder: (context, box) {
        final widePair = box.maxWidth >= 1150;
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
        return ListView(padding: const EdgeInsets.only(top: 14, bottom: 24), children: [
          _tiles(),
          const SizedBox(height: 16),
          if (widePair)
            _pair(true, left, right)
          else ...[
            c == null ? _coursesTable() : _modulesTable(),
            const SizedBox(height: 16),
            _attentionCard(),
            const SizedBox(height: 16),
            _semesterTrendCard(),
            const SizedBox(height: 16),
            _histogram(),
          ],
        ]);
      });

  Widget _questionnairesTab(Course? c) {
    final openCourses = _courses.where(_open).toList();
    return ListView(
      padding: const EdgeInsets.only(top: 14, bottom: 24),
      children: [
        _card(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: const Row(children: [
            Icon(Icons.info_outline, size: 16, color: kTextDim),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Apri il questionario di un modulo per farlo compilare ai frequentatori; chiudilo a fine modulo.',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: kTextDim, fontSize: 12),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        if (c != null)
          QuestionnaireKpiCard(
            key: ValueKey('${c.id}|$_from|$_to'),
            course: c,
            modules: _modulesFor(c),
            from: _from,
            to: _to,
          )
        else if (openCourses.isEmpty)
          _card(
            child: const Row(children: [
              Icon(Icons.inbox_outlined, size: 18, color: kTextDim),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Nessun corso aperto in pianificazione o attivo.',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: kTextDim, fontSize: 13),
                ),
              ),
            ]),
          )
        else
          for (final oc in openCourses) ...[
            _openCourseQuestionnaireTile(oc, initiallyExpanded: openCourses.length == 1),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _openCourseQuestionnaireTile(Course oc, {required bool initiallyExpanded}) {
    final mods = _modulesFor(oc);
    final openCount =
        mods.where((m) => _questionnaires.session(oc.id, m.number)?.open == true).length;
    return Material(
      color: kSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: kBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: initiallyExpanded,
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
          iconColor: kTextDim,
          collapsedIconColor: kTextDim,
          title: Row(children: [
            Expanded(
              child: Text(
                oc.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: kText, fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
            if (openCount > 0) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: kAccent.withValues(alpha: 0.16),
                    border: Border.all(color: kAccent.withValues(alpha: 0.6)),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$openCount ${openCount == 1 ? 'aperto' : 'aperti'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: kAccent, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ]),
          subtitle: Text(
            '${_courseTypeCode(oc)} · ${oc.courseStatus.label} · ${mods.length} ${mods.length == 1 ? 'modulo' : 'moduli'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: kTextDim, fontSize: 11),
          ),
          children: [
            QuestionnaireKpiCard(
              key: ValueKey('${oc.id}|$_from|$_to'),
              course: oc,
              modules: mods,
              from: _from,
              to: _to,
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _qu01InputDec(String hint, {bool error = false}) => InputDecoration(
        hintText: hint,
        isDense: true,
        enabledBorder: error
            ? OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: kError, width: 1.4),
              )
            : null,
        focusedBorder: error
            ? OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: kError, width: 1.6),
              )
            : null,
      );

  Widget _qu01Tab() {
    final courses = _qu01Courses();
    final (scelti, an) = _composeQu01Analysis();
    final missing = _qu01Missing(scelti, an);
    final semMissing = _semCtrl.text.trim().isEmpty;

    Widget signatureField(String roleLabel, TextEditingController ctrl) {
      final err = !_hasSignerName(ctrl.text);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          err ? '$roleLabel (obbligatoria)' : roleLabel,
          style: TextStyle(
            color: err ? kError : kTextDim,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          minLines: 2,
          maxLines: 3,
          style: const TextStyle(color: kText, fontSize: 13),
          decoration: _qu01InputDec('Nome e cognome', error: err),
          onChanged: (_) => setState(() {}),
        ),
      ]);
    }

    return LayoutBuilder(builder: (context, box) {
      final wideSignatures = box.maxWidth >= 720;
      final wideOutcomeRow = box.maxWidth >= 600;
      return ListView(
        padding: const EdgeInsets.only(top: 14, bottom: 28),
        children: [
          _section(
            Icons.calendar_today_outlined,
            '1. Semestre e anno',
            'Periodo riportato nell\'intestazione del modulo MTOE-QU-01',
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                semMissing ? 'Semestre e anno (obbligatorio)' : 'Semestre e anno',
                style: TextStyle(
                  color: semMissing ? kError : kTextDim,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _semCtrl,
                style: const TextStyle(color: kText, fontSize: 13),
                decoration: _qu01InputDec('Es. 2° semestre 2026', error: semMissing),
                onChanged: (_) => setState(() {}),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          _card(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.fact_check_outlined, size: 16, color: kTextDim),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '2. Corsi considerati',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: kText, fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      setState(() => _qu01SelectedIds.addAll(courses.map((c) => c.id))),
                  child: const Text('Tutti'),
                ),
              ]),
              const SizedBox(height: 4),
              const Text(
                'Seleziona i corsi da includere nel modulo; per ciascun corso selezionato è obbligatorio lo scostamento lezioni (indicatore a).',
                style: TextStyle(color: kTextDim, fontSize: 11),
              ),
              const SizedBox(height: 12),
              for (final (i, c) in courses.indexed)
                () {
                  final sel = _qu01SelectedIds.contains(c.id);
                  final delay = KpiService.delayOf(c);
                  final band = KpiIndicator.a.band(delay);
                  final fromPs = c.delayDays == null && c.delayWeeks != null;
                  return Column(children: [
                    if (i > 0) const Divider(height: 1, color: kBorder),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        Checkbox(
                          value: sel,
                          activeColor: kAccent,
                          onChanged: (v) => setState(() {
                            if (v == true) {
                              _qu01SelectedIds.add(c.id);
                            } else {
                              _qu01SelectedIds.remove(c.id);
                            }
                          }),
                        ),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(
                              '${c.title} · ${_courseTypeCode(c)} · ${c.courseStatus.label}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: sel ? kText : kTextDim,
                                fontSize: 13,
                                fontWeight: sel ? FontWeight.w500 : FontWeight.w400,
                              ),
                            ),
                            if (sel && (c.delayNote?.trim().isNotEmpty ?? false))
                              Text(
                                'Causa: ${c.delayNote!.trim()}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: kTextDim, fontSize: 11),
                              ),
                          ]),
                        ),
                        const SizedBox(width: 8),
                        if (sel && delay != null)
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 160),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: _bandColor(band),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  '$delay gg${fromPs ? ' (PS)' : ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: kText,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              IconButton(
                                tooltip: 'Modifica scostamento',
                                icon: const Icon(Icons.edit_outlined, size: 16, color: kTextDim),
                                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                padding: const EdgeInsets.all(4),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _editDelay(c),
                              ),
                            ]),
                          )
                        else if (sel)
                          OutlinedButton.icon(
                            onPressed: () => _editDelay(c),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: kError,
                              side: const BorderSide(color: kError),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: const Icon(Icons.edit_outlined, size: 15),
                            label: const Text('Compila scostamento'),
                          )
                        else
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 100),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Flexible(
                                child: Text(
                                  delay == null ? '—' : '$delay gg',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: kTextDim, fontSize: 12),
                                ),
                              ),
                            ]),
                          ),
                      ]),
                    ),
                  ]);
                }(),
            ]),
          ),
          const SizedBox(height: 16),
          _section(
            Icons.insights_outlined,
            '3. Esito degli indicatori',
            'Un indicatore fuori soglia (Non accettabile) apre un\'azione correttiva: analisi e azioni obbligatorie (MTOE 3.3 e 3.4); per gli altri sono facoltative',
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, k) in KpiIndicator.values.indexed)
                () {
                  final r = an.result(k);
                  final required = r.band == KpiBand.nonAccettabile;
                  final ctrl = _anaCtrls[k]!;
                  final missingText = required && ctrl.text.trim().isEmpty;
                  final labelText = required
                      ? 'Analisi e azioni per l\'indicatore ${k.name}) · obbligatoria: fascia ${r.band!.label}'
                      : 'Analisi e azioni per l\'indicatore ${k.name}) (facoltativa)';
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (i > 0) const Divider(height: 24, color: kBorder),
                    Row(children: [
                      SizedBox(
                        width: wideOutcomeRow ? 195 : 160,
                        child: Row(children: [
                          Icon(_indicatorIcon(k),
                              size: 16, color: r.band == null ? kTextDim : _bandColor(r.band)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${k.name}) ${_shortTitle(k)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: kText, fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 130),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Flexible(
                            child: Text(
                              r.text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: r.band == null ? kTextDim : kText,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ]),
                      ),
                      if (r.band != null) ...[
                        const SizedBox(width: 8),
                        _bandPill(r.band!),
                      ],
                      if (wideOutcomeRow) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            r.note,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: kTextDim, fontSize: 11),
                          ),
                        ),
                      ],
                    ]),
                    if (!wideOutcomeRow && r.note.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        r.note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kTextDim, fontSize: 11),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      labelText,
                      style: TextStyle(
                        color: missingText ? kError : kTextDim,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: ctrl,
                      minLines: 2,
                      maxLines: 5,
                      style: const TextStyle(color: kText, fontSize: 13),
                      decoration: _qu01InputDec(
                        'Cause e azioni correttive o preventive per l\'indicatore ${k.name})',
                        error: missingText,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ]);
                }(),
            ]),
          ),
          const SizedBox(height: 16),
          _section(
            Icons.draw_outlined,
            '4. Firme',
            'Nome e cognome di tutte le figure previste sul modulo (salvate al download)',
            wideSignatures
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: signatureField('Training Manager', _tmCtrl)),
                    const SizedBox(width: 12),
                    Expanded(child: signatureField('Examination Manager', _emCtrl)),
                    const SizedBox(width: 12),
                    Expanded(child: signatureField('Quality Manager', _qmCtrl)),
                  ])
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    signatureField('Training Manager', _tmCtrl),
                    const SizedBox(height: 12),
                    signatureField('Examination Manager', _emCtrl),
                    const SizedBox(height: 12),
                    signatureField('Quality Manager', _qmCtrl),
                  ]),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: missing.isEmpty
                  ? kAccent.withValues(alpha: 0.12)
                  : kError.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: missing.isEmpty
                    ? kAccent.withValues(alpha: 0.65)
                    : kError.withValues(alpha: 0.65),
              ),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(
                  missing.isEmpty ? Icons.check_circle_outline : Icons.error_outline,
                  size: 18,
                  color: missing.isEmpty ? kAccent : kError,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    missing.isEmpty ? 'Modulo completo' : 'Mancano (${missing.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: missing.isEmpty ? kAccent : kError,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ]),
              if (missing.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final item in missing)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Container(
                          width: 5,
                          height: 5,
                          decoration: const BoxDecoration(color: kError, shape: BoxShape.circle),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          item,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: kText, fontSize: 12),
                        ),
                      ),
                    ]),
                  ),
              ],
            ]),
          ),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 12,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _qu01Busy ? null : _saveQu01Draft,
                icon: const Icon(Icons.save_outlined, size: 16),
                label: const Text('Salva bozza'),
              ),
              ElevatedButton.icon(
                onPressed: (missing.isEmpty && !_qu01Busy) ? _downloadQu01 : null,
                icon: _qu01Busy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.picture_as_pdf_outlined, size: 16),
                label: const Text('Scarica PDF MTOE-QU-01'),
              ),
            ],
          ),
        ],
      );
    });
  }

  Widget _header(Course? c) {
    final period = _from == null && _to == null
        ? 'Intero periodo'
        : '${_from == null ? '...' : _fmt.format(_from!)} - ${_to == null ? '...' : _fmt.format(_to!)}';
    final n = _an.courses.length;
    final sub = c == null
        ? '$period · ${n == 1 ? '1 corso' : '$n corsi'}'
        : '${_courseTypeCode(c)} · ${c.courseStatus.label} · $period';
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            c?.title ?? 'Tutti i corsi',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: kText, fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: kTextDim, fontSize: 12),
          ),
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

  Widget _periodCard(Course? c) => _card(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: _periodBar(c),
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
      'a) scostamento · b) qualità · c) media voti · d) insufficienze · $scopeSub · clic = imposta il periodo',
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
                                      child: Text('${k.name})',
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
