import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/grade_models.dart';
import '../../models/user_models.dart';
import '../../models/reference_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/currency_loss_service.dart';
import '../../services/gh_db_service.dart';
import '../../services/grade_service.dart';
import '../../services/maml_scan_service.dart';
import '../../services/notification_service.dart';
import '../../services/reference_service.dart';
import '../../services/user_service.dart';
import '../../theme.dart';
import '../../utils/snackbar.dart';
import '../../widgets/instructor_lessons_by_course.dart';
import '../../widgets/maml_scan_panel.dart';
import '../../widgets/maml_viewer.dart';
import '../../widgets/ojt_periods_panel.dart';
import '../../services/pdf_export_service.dart';

class CurrencyTab extends ConsumerStatefulWidget {
  const CurrencyTab({super.key});
  @override
  ConsumerState<CurrencyTab> createState() => _CurrencyTabState();
}

class _CurrencyTabState extends ConsumerState<CurrencyTab> {
  final _userService   = UserService();
  final _gradeService  = GradeService();
  final _notifService  = NotificationService();
  final _refService    = ReferenceService();
  final _db            = GhDbService();
  List<AppUser> _instructors = [];
  bool? _filterGo; // null=tutti, true=GO, false=NO-GO
  _SortMode _sortMode = _SortMode.priority;
  bool _gridView = true; // quadrati di default, elenco con il toggle
  final _lossService = CurrencyLossService();

  @override
  void initState() {
    super.initState();
    _load();
    _autoDecayOjt().then((_) => _autoSync());
  }

  void _load() {
    setState(() {
      _instructors = _userService.getInstructors();
    });
  }

  Future<void> _reload() async {
    await ref.read(authProvider).reloadDb();
    _load();
    await _autoDecayOjt();
    await _autoSync();
  }

  // Registra le perdite di currency non ancora a registro: quelle già NO-GO
  // all'import iniziale sono validate in automatico, le altre restano
  // "da validare" finché l'admin non le conferma.
  Future<void> _autoSync() async {
    try {
      if (await _lossService.sync() && mounted) _load();
    } catch (e) {
      showAppError('Rilevamento perdite currency non riuscito: $e');
    }
  }

  // L'OJT (GO manuale) finisce da solo quando l'istruttore raggiunge le 6 ore
  // di lezione annuali: fine OJT datata al giorno della 6ª ora e registrata
  // nello stato di servizio.
  Future<void> _autoDecayOjt() async {
    final decaying = _instructors.where((i) =>
        i.goOverride && _gradeService.getTeachingHoursRollingYear(i.id) >= 6).toList();
    if (decaying.isEmpty) return;
    for (final i in decaying) {
      var end = _gradeService.dateTeachingHoursReached(i.id, 6) ?? DateTime.now();
      if (i.ojtAt != null && end.isBefore(i.ojtAt!)) end = i.ojtAt!;
      await _userService.setGoOverride(i.id, false, ojtEndAt: end);
      await _gradeService.addUpdate(
        instructorId: i.id,
        type: 'ojt',
        hours: 0,
        description: 'Fine affiancamento (6 ore di lezione annuali raggiunte)',
        date: end,
      );
    }
    _load();
  }

  // ── AMC helpers ───────────────────────────────────────────────────────────
  List<String> _theoryMods(String uid) {
    final grid = _db.amcData['theoryGrid'] as Map<String, dynamic>? ?? {};
    return grid.entries
        .where((e) => (e.value as List).contains(uid))
        .map((e) => e.key)
        .toList()..sort();
  }

  List<String> _practiceMods(String uid) {
    final grid = _db.amcData['practiceGrid'] as Map<String, dynamic>? ?? {};
    return grid.entries
        .where((e) => (e.value as List).contains(uid))
        .map((e) => e.key)
        .toList()..sort();
  }

  // ── Ore confermate per istruttore (lezioni confirmed + recuperi) ─────────
  Map<String, int> _confirmedHoursMap(bool theory) {
    final result = <String, int>{};
    for (final raw in _db.schedules) {
      final instr = raw['instructor_id'] as String?;
      if (instr == null) continue;
      if (raw['confirmed'] != true) continue;
      if ((raw['time_slot'] as int? ?? 0) <= 0) continue;
      final isT = raw['type'] != 'pratica';
      if (isT == theory) result[instr] = (result[instr] ?? 0) + 1;
    }
    // I recuperi confermati contano come ore di lezione per l'istruttore (teoria)
    if (theory) {
      for (final raw in _db.records) {
        if (raw['justification'] != 'recupero') continue;
        if (raw['present'] != true) continue;
        if (raw['validated'] == false) continue;
        final instr = raw['confirmed_by'] as String?;
        if (instr == null || instr.isEmpty) continue;
        result[instr] = (result[instr] ?? 0) + 1;
      }
    }
    return result;
  }

  // ── Ore insegnamento per anno (rolling) ───────────────────────────────────
  List<Map<String, dynamic>> _teachingByYear(String uid) {
    final byYear = <int, double>{};
    for (final u in _db.updates
        .where((u) => u['instructor_id'] == uid && u['type'] == 'teaching'
            && (u['status'] as String? ?? 'approved') == 'approved'
            && !GradeService.isBulkImportArtifact(u))) {
      final yr = DateTime.tryParse(u['date'] as String? ?? '')?.year ?? 0;
      byYear[yr] = (byYear[yr] ?? 0) + ((u['hours'] as num?)?.toDouble() ?? 0);
    }
    // Le lezioni validate/confermate a calendario contano 1h ciascuna,
    // come nel totale currency (GradeService.getTeachingHoursRollingYear).
    for (final raw in _db.schedules) {
      if (raw['instructor_id'] != uid) continue;
      if (raw['confirmed'] != true) continue;
      if ((raw['time_slot'] as int? ?? 0) <= 0) continue;
      final yr = DateTime.tryParse(raw['date'] as String? ?? '')?.year ?? 0;
      byYear[yr] = (byYear[yr] ?? 0) + 1;
    }
    return byYear.entries
        .map((e) => {'year': e.key, 'hours': e.value})
        .toList()
      ..sort((a, b) => (b['year'] as int).compareTo(a['year'] as int));
  }

  // ── Group update dialog ───────────────────────────────────────────────────
  Future<void> _addGroupUpdate() async {
    final hoursCtrl = TextEditingController();
    final descCtrl  = TextEditingController();
    String type = 'professional';
    DateTime date = DateTime.now();
    final selectedInstructors = <String>{};

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: kCard,
          title: const Text('Aggiornamento di gruppo', style: TextStyle(color: kText)),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                DropdownButtonFormField<String>(
                  value: type,
                  dropdownColor: kSurface,
                  style: const TextStyle(color: kText),
                  decoration: const InputDecoration(labelText: 'Tipo', isDense: true),
                  items: const [
                    DropdownMenuItem(value: 'teaching',     child: Text('Ore insegnamento')),
                    DropdownMenuItem(value: 'professional', child: Text('Aggiornamento professionale')),
                  ],
                  onChanged: (v) => setDlg(() => type = v ?? type),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: hoursCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(color: kText),
                  decoration: const InputDecoration(labelText: 'Ore', isDense: true),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  style: const TextStyle(color: kText),
                  decoration: const InputDecoration(labelText: 'Descrizione', isDense: true),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Text(DateFormat('dd/MM/yyyy').format(date),
                      style: const TextStyle(color: kText)),
                  const SizedBox(width: 12),
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: date,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2030),
                      );
                      if (d != null) setDlg(() => date = d);
                    },
                    child: const Text('Cambia'),
                  ),
                ]),
                const SizedBox(height: 12),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Istruttori:', style: TextStyle(color: kTextDim, fontSize: 12)),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: _instructors.map((i) {
                    final sel = selectedInstructors.contains(i.id);
                    return FilterChip(
                      label: Text(i.fullName,
                          style: TextStyle(
                              color: sel ? Colors.white : kTextDim,
                              fontSize: 11)),
                      selected: sel,
                      selectedColor: kPrimary.withOpacity(0.8),
                      backgroundColor: kSurface,
                      onSelected: (v) => setDlg(() {
                        if (v) selectedInstructors.add(i.id);
                        else selectedInstructors.remove(i.id);
                      }),
                    );
                  }).toList(),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annulla', style: TextStyle(color: kTextDim)),
            ),
            ElevatedButton(
              onPressed: () async {
                final hours = double.tryParse(hoursCtrl.text.trim()) ?? 0;
                if (hours <= 0 || selectedInstructors.isEmpty) return;
                Navigator.pop(ctx);
                for (final id in selectedInstructors) {
                  await _gradeService.addUpdate(
                    instructorId: id,
                    type: type,
                    hours: hours,
                    description: descCtrl.text.trim(),
                    date: date,
                  );
                }
                _reload();
              },
              child: Text('Aggiungi a ${selectedInstructors.length} istruttori'),
            ),
          ],
        ),
      ),
    );
  }

  // ── Emendamento MTOE: lo pubblica il Training Manager, ogni istruttore
  // ne prende visione dalla home per restare GO (sostituisce MTOE-F-1-3).
  Future<void> _publishAmendment() async {
    final latest = _refService.latestMtoeAmendment();
    final next = latest == null ? 1 : (latest['n'] as num).toInt() + 1;
    final nCtrl = TextEditingController(text: '$next');
    final descCtrl = TextEditingController();
    DateTime date = DateTime.now();
    String? err;
    Widget label(String t) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(t, style: const TextStyle(color: kTextDim, fontSize: 12)),
        );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: kCard,
          title: const Text('Emendamento MTOE', style: TextStyle(color: kText)),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (latest != null) ...[
                  Text('Ultimo pubblicato: ${latest['n']} del ${latest['date']}',
                      style: const TextStyle(color: kTextDim, fontSize: 12)),
                  const SizedBox(height: 12),
                ],
                label('Numero'),
                TextField(
                  controller: nCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: kText),
                  decoration: const InputDecoration(isDense: true),
                ),
                const SizedBox(height: 12),
                label('Cosa cambia'),
                TextField(
                  controller: descCtrl,
                  minLines: 1,
                  maxLines: 3,
                  style: const TextStyle(color: kText),
                  decoration: const InputDecoration(isDense: true),
                ),
                const SizedBox(height: 12),
                label('Data'),
                Row(children: [
                  Text(DateFormat('dd/MM/yyyy').format(date),
                      style: const TextStyle(color: kText)),
                  const SizedBox(width: 12),
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: date,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2035),
                      );
                      if (d != null) setDlg(() => date = d);
                    },
                    child: const Text('Cambia'),
                  ),
                ]),
                const SizedBox(height: 12),
                const Text(
                  'Ogni istruttore attivo riceve la notifica ed è NO GO finché '
                  'non ne prende visione dalla propria pagina iniziale.',
                  style: TextStyle(color: kTextDim, fontSize: 12),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!, style: const TextStyle(color: kError, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annulla', style: TextStyle(color: kTextDim)),
            ),
            ElevatedButton(
              onPressed: () {
                final n = int.tryParse(nCtrl.text.trim());
                if (n == null || n < next) {
                  setDlg(() => err = 'Il numero deve essere almeno $next');
                } else if (descCtrl.text.trim().isEmpty) {
                  setDlg(() => err = 'Scrivi cosa cambia');
                } else {
                  Navigator.pop(ctx, true);
                }
              },
              child: const Text('Pubblica e notifica'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final n = int.parse(nCtrl.text.trim());
    try {
      await _refService.addMtoeAmendment(n, date, descCtrl.text.trim());
      await _notifService.notifyMtoeAmendment(
        userIds: _instructors.where((i) => i.isActive).map((i) => i.id),
        n: n,
      );
      showAppInfo('Emendamento $n pubblicato e notificato agli istruttori');
    } catch (e) {
      showAppError('Pubblicazione emendamento non riuscita: $e');
    }
    _reload();
  }

  // ── Add update dialog ─────────────────────────────────────────────────────
  Future<void> _addUpdate(AppUser instr) async {
    final hoursCtrl = TextEditingController();
    final descCtrl  = TextEditingController();
    String type = 'professional';
    DateTime date = DateTime.now();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: kCard,
          title: Text('Aggiorna ore – ${instr.cognome}',
              style: const TextStyle(color: kText)),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                value: type,
                dropdownColor: kSurface,
                style: const TextStyle(color: kText),
                decoration: const InputDecoration(labelText: 'Tipo', isDense: true),
                items: const [
                  DropdownMenuItem(value: 'teaching',     child: Text('Ore insegnamento')),
                  DropdownMenuItem(value: 'professional', child: Text('Aggiornamento professionale')),
                ],
                onChanged: (v) => setDlg(() => type = v ?? type),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: hoursCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(color: kText),
                decoration: const InputDecoration(labelText: 'Ore', isDense: true),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                style: const TextStyle(color: kText),
                decoration: const InputDecoration(labelText: 'Descrizione', isDense: true),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Text(DateFormat('dd/MM/yyyy').format(date),
                    style: const TextStyle(color: kText)),
                const SizedBox(width: 12),
                TextButton(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: date,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2030),
                    );
                    if (d != null) setDlg(() => date = d);
                  },
                  child: const Text('Cambia'),
                ),
              ]),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annulla', style: TextStyle(color: kTextDim)),
            ),
            ElevatedButton(
              onPressed: () async {
                final hours = double.tryParse(hoursCtrl.text.trim()) ?? 0;
                if (hours <= 0) return;
                Navigator.pop(ctx);
                await _gradeService.addUpdate(
                  instructorId: instr.id,
                  type: type,
                  hours: hours,
                  description: descCtrl.text.trim(),
                  date: date,
                );
                _reload();
              },
              child: const Text('Aggiungi'),
            ),
          ],
        ),
      ),
    );
  }

  // ── Modifica generale di una voce (tipo, ore, descrizione, data) ──────────
  Future<void> _editUpdate(AppUser instr, InstructorUpdate u) async {
    Navigator.pop(context); // chiude il dettaglio, che si riapre aggiornato
    final hoursCtrl = TextEditingController(text: _fmtHours(u.hours));
    final descCtrl = TextEditingController(text: u.description);
    String type = u.type;
    DateTime date = u.date;

    Widget label(String t) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(t, style: const TextStyle(color: kTextDim, fontSize: 12)),
        );

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: kCard,
          title: Text('Modifica voce – ${instr.cognome}',
              style: const TextStyle(color: kText)),
          content: SizedBox(
            width: 380,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label('Tipo'),
                  DropdownButtonFormField<String>(
                    value: type,
                    dropdownColor: kSurface,
                    style: const TextStyle(color: kText),
                    decoration: const InputDecoration(isDense: true),
                    items: [
                      const DropdownMenuItem(
                          value: 'teaching', child: Text('Ore insegnamento')),
                      const DropdownMenuItem(
                          value: 'professional',
                          child: Text('Aggiornamento professionale')),
                      // tipi speciali: mostrati solo se la voce è già di quel tipo
                      if (type != 'teaching' && type != 'professional')
                        DropdownMenuItem(value: type, child: Text(type)),
                    ],
                    onChanged: (v) => setDlg(() => type = v ?? type),
                  ),
                  const SizedBox(height: 12),
                  label('Ore'),
                  TextField(
                    controller: hoursCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(color: kText),
                    decoration: const InputDecoration(isDense: true),
                  ),
                  const SizedBox(height: 12),
                  label('Descrizione / riferimento'),
                  TextField(
                    controller: descCtrl,
                    style: const TextStyle(color: kText),
                    decoration: const InputDecoration(isDense: true),
                  ),
                  const SizedBox(height: 12),
                  label('Data'),
                  Row(children: [
                    Text(DateFormat('dd/MM/yyyy').format(date),
                        style: const TextStyle(color: kText)),
                    const SizedBox(width: 12),
                    TextButton(
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: ctx,
                          initialDate: date,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2035),
                        );
                        if (d != null) setDlg(() => date = d);
                      },
                      child: const Text('Cambia'),
                    ),
                  ]),
                ]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annulla', style: TextStyle(color: kTextDim)),
            ),
            ElevatedButton(
              onPressed: () {
                final h =
                    double.tryParse(hoursCtrl.text.trim().replaceAll(',', '.'));
                if (h == null || h <= 0) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Salva'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      await _gradeService.editUpdate(
        u.id,
        u.instructorId,
        type: type,
        hours: double.parse(hoursCtrl.text.trim().replaceAll(',', '.')),
        description: descCtrl.text.trim(),
        date: date,
      );
      await _reload();
    }
    if (mounted) _showDetail(_userService.findById(instr.id) ?? instr);
  }

  // ── Eliminazione di una voce (con conferma) ───────────────────────────────
  Future<void> _deleteUpdate(AppUser instr, InstructorUpdate u) async {
    Navigator.pop(context); // chiude il dettaglio, che si riapre aggiornato
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Eliminare la voce?', style: TextStyle(color: kText)),
        content: Text(
          '${DateFormat('dd/MM/yyyy').format(u.date)} · ${_fmtHours(u.hours)}h · '
          '${u.description}\n\nL\'operazione non si può annullare.',
          style: const TextStyle(color: kTextDim, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla', style: TextStyle(color: kTextDim)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: kError),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _gradeService.deleteUpdate(u.id, u.instructorId);
      await _reload();
    }
    if (mounted) _showDetail(_userService.findById(instr.id) ?? instr);
  }

  /// 8 -> "8", 7.5 -> "7.5" (campo ore del dialog di modifica).
  String _fmtHours(double h) =>
      h == h.roundToDouble() ? h.toStringAsFixed(0) : h.toString();

  // ── DAAA expiry dialog ────────────────────────────────────────────────────
  Future<void> _editDaaExpiry(AppUser instr) async {
    DateTime? expiry = instr.daaExpiry;

    final confirmed = await showDialog<Object?>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: kCard,
          title: Text('Scadenza DAAA – ${instr.cognome}',
              style: const TextStyle(color: kText)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text(
              'Aggiornamento biennale istruttore NAM/DAAA (M10)',
              style: TextStyle(color: kTextDim, fontSize: 12),
            ),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: Text(
                  expiry != null
                      ? DateFormat('dd/MM/yyyy').format(expiry!)
                      : 'Non impostata',
                  style: TextStyle(
                    color: expiry == null
                        ? kTextDim
                        : expiry!.isBefore(DateTime.now())
                            ? kError
                            : kAccent,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: expiry ?? DateTime.now(),
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2035),
                  );
                  if (d != null) setDlg(() => expiry = d);
                },
                child: const Text('Cambia'),
              ),
              if (expiry != null)
                TextButton(
                  onPressed: () => setDlg(() => expiry = null),
                  child: const Text('Rimuovi', style: TextStyle(color: kError)),
                ),
            ]),
          ]),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annulla', style: TextStyle(color: kTextDim)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, expiry ?? const _RemoveDate()),
              child: const Text('Salva'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == null) return;
    final newExpiry = confirmed is _RemoveDate ? null : confirmed as DateTime;
    try {
      await _userService.setDaaExpiry(instr.id, newExpiry);
    } catch (_) {
      showAppError('Salvataggio scadenza DAA non riuscito. Riprova.');
    } finally {
      _reload();
    }
  }

  // ── GO override / OJT dialog ──────────────────────────────────────────────
  Future<void> _toggleGoOverride(AppUser instr) async {
    if (instr.goOverride) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: kCard,
          title: const Text('Chiudi affiancamento',
              style: TextStyle(color: kText)),
          content: Text(
            'Chiudere l\'affiancamento di ${instr.cognome} con data di fine oggi? '
            'Le deroghe di 1 anno (6 ore) e 2 anni (35 ore) dall\'inizio restano '
            'valide fino alla scadenza (resta lo storico).',
            style: const TextStyle(color: kTextDim),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annulla', style: TextStyle(color: kTextDim)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: kError),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Chiudi affiancamento'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
      try {
        await _userService.setGoOverride(instr.id, false);
        await _gradeService.addUpdate(
          instructorId: instr.id,
          type: 'ojt',
          hours: 0,
          description: 'Fine affiancamento (chiuso manualmente)',
        );
      } catch (_) {
        showAppError('Salvataggio GO manuale non riuscito. Riprova.');
      } finally {
        _reload();
      }
      return;
    }

    await _editOjt(instr, fresh: true);
  }

  // ── Stato di servizio OJT: tipo, inizio, fine, note ───────────────────────
  // fresh = nuovo OJT (inizio oggi, fine vuota); altrimenti modifica dei dati
  // registrati. Fine vuota = OJT in corso (GO attivo), fine valorizzata = chiuso.
  Future<void> _editOjt(AppUser instr, {bool fresh = false}) async {
    String kind = instr.ojtKind == 'ripristino' ? 'ripristino' : 'iniziale';
    // OJT legacy già chiuso (senza date proprie): parte dall'ultimo evento OJT
    // registrato, così il salvataggio non lo riapre.
    final legacyEnd = instr.ojtAt == null && !instr.goOverride
        ? _gradeService.lastOjtDate(instr.id)
        : null;
    DateTime start = fresh ? DateTime.now() : (instr.ojtAt ?? legacyEnd ?? DateTime.now());
    DateTime? end = fresh || instr.goOverride ? null : (instr.ojtEndAt ?? legacyEnd);
    final noteCtrl = TextEditingController(text: fresh ? '' : (instr.ojtNote ?? ''));
    final isNew = fresh || instr.ojtAt == null;
    final tutors = _instructors.where((u) => u.id != instr.id).toList()
      ..sort((a, b) => a.fullName.compareTo(b.fullName));
    String? tutorId = fresh ? null : instr.ojtTutorId;
    if (!tutors.any((u) => u.id == tutorId)) tutorId = null;

    Future<DateTime?> pick(BuildContext ctx, DateTime initial) => showDatePicker(
          context: ctx,
          initialDate: initial,
          firstDate: DateTime(2015),
          lastDate: DateTime.now().add(const Duration(days: 30)),
        );

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final invalid = end != null && end!.isBefore(start);
          return AlertDialog(
            backgroundColor: kCard,
            title: Text('Affiancamento – ${instr.cognome}',
                style: const TextStyle(color: kText)),
            content: SizedBox(
              width: 400,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text(
                    "L'affiancamento abilita (GO) anche senza ore: 1 anno per le 6 ore di "
                    'lezione, 2 anni per le 35 ore di aggiornamento. Scaduti senza '
                    'ore maturate, NO GO. Con fine vuota l\'affiancamento si chiude da solo '
                    'alle 6 ore di lezione annuali.',
                    style: TextStyle(color: kTextDim, fontSize: 12),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    value: kind,
                    dropdownColor: kSurface,
                    style: const TextStyle(color: kText, fontSize: 13),
                    decoration: const InputDecoration(
                      labelText: 'Tipo di affiancamento',
                      labelStyle: TextStyle(color: kTextDim),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'iniziale', child: Text('Integrale (istruttore nuovo)')),
                      DropdownMenuItem(
                          value: 'ripristino', child: Text('Ad hoc (NO GO, inattivo, esterno)')),
                    ],
                    onChanged: (v) => setDlg(() => kind = v!),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    value: tutorId,
                    isExpanded: true,
                    dropdownColor: kSurface,
                    style: const TextStyle(color: kText, fontSize: 13),
                    decoration: const InputDecoration(
                      labelText: 'Tutor',
                      labelStyle: TextStyle(color: kTextDim),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                          value: null, child: Text('— da assegnare —')),
                      for (final t in tutors)
                        DropdownMenuItem<String?>(
                          value: t.id,
                          child: Text(t.fullName, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setDlg(() => tutorId = v),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: Text('Inizio: ${DateFormat('dd/MM/yyyy').format(start)}',
                          style: const TextStyle(color: kText, fontSize: 13)),
                    ),
                    TextButton(
                      onPressed: () async {
                        final d = await pick(ctx, start);
                        if (d != null) setDlg(() => start = d);
                      },
                      child: const Text('Cambia'),
                    ),
                  ]),
                  Row(children: [
                    Expanded(
                      child: Text(
                        end == null
                            ? 'Fine: in corso'
                            : 'Fine: ${DateFormat('dd/MM/yyyy').format(end!)}',
                        style: TextStyle(
                            color: invalid ? kError : kText, fontSize: 13),
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        final d = await pick(ctx, end ?? DateTime.now());
                        if (d != null) setDlg(() => end = d);
                      },
                      child: Text(end == null ? 'Imposta' : 'Cambia'),
                    ),
                    if (end != null)
                      TextButton(
                        onPressed: () => setDlg(() => end = null),
                        child: const Text('Rimuovi',
                            style: TextStyle(color: kError)),
                      ),
                  ]),
                  if (invalid)
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text('La fine non può precedere l\'inizio',
                          style: TextStyle(color: kError, fontSize: 11)),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteCtrl,
                    minLines: 2,
                    maxLines: 4,
                    style: const TextStyle(color: kText, fontSize: 13),
                    decoration: const InputDecoration(
                      labelText: 'Note',
                      labelStyle: TextStyle(color: kTextDim),
                    ),
                  ),
                ]),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Annulla', style: TextStyle(color: kTextDim)),
              ),
              ElevatedButton(
                onPressed: invalid ? null : () => Navigator.pop(ctx, true),
                child: const Text('Salva'),
              ),
            ],
          );
        },
      ),
    );
    final note = noteCtrl.text;
    noteCtrl.dispose();
    if (confirm != true) return;
    try {
      await _userService.setOjt(instr.id,
          kind: kind, startAt: start, endAt: end, note: note,
          tutorId: tutorId, fresh: fresh);
      if (tutorId != null && tutorId != instr.ojtTutorId) {
        await _notifService.createNotification(
          userId: tutorId!,
          type: 'OJT_TUTOR',
          message: 'Sei tutor dell\'affiancamento di ${instr.fullName}: '
              'convalida i periodi dalla home.',
        );
      }
      if (isNew) {
        await _gradeService.addUpdate(
          instructorId: instr.id,
          type: 'ojt',
          hours: 0,
          description: AppUser.ojtKindLabel(kind) ?? 'Affiancamento',
          date: start,
        );
      }
    } catch (_) {
      showAppError('Salvataggio affiancamento non riuscito. Riprova.');
    } finally {
      _reload();
    }
  }

  // ── Perdita currency dialog ───────────────────────────────────────────────
  Future<void> _editCurrencyLost(AppUser instr) async {
    DateTime? lost = instr.currencyLostAt;
    final confirmed = await showDialog<Object?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: kCard,
          title: Text('Perdita currency – ${instr.cognome}',
              style: const TextStyle(color: kText)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text(
              'Data in cui l\'istruttore ha perso la currency '
              '(capacità didattiche).',
              style: TextStyle(color: kTextDim, fontSize: 12),
            ),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: Text(
                  lost != null
                      ? DateFormat('dd/MM/yyyy').format(lost!)
                      : 'Non registrata',
                  style: TextStyle(
                    color: lost == null ? kTextDim : kError,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: lost ?? DateTime.now(),
                    firstDate: DateTime(2015),
                    lastDate: DateTime.now(),
                  );
                  if (d != null) setDlg(() => lost = d);
                },
                child: const Text('Cambia'),
              ),
              if (lost != null)
                TextButton(
                  onPressed: () => setDlg(() => lost = null),
                  child:
                      const Text('Rimuovi', style: TextStyle(color: kError)),
                ),
            ]),
          ]),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annulla', style: TextStyle(color: kTextDim)),
            ),
            ElevatedButton(
              onPressed: () =>
                  Navigator.pop(ctx, lost ?? const _RemoveDate()),
              child: const Text('Salva'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == null) return;
    final newLost = confirmed is _RemoveDate ? null : confirmed as DateTime;
    try {
      final prev = instr.currencyLostAt;
      await _userService.setCurrencyLostAt(instr.id, newLost);
      if (newLost != null &&
          (prev == null ||
              prev.toIso8601String().substring(0, 10) !=
                  newLost.toIso8601String().substring(0, 10))) {
        await _gradeService.addUpdate(
          instructorId: instr.id,
          type: 'currency_loss',
          hours: 0,
          description: 'Perdita della currency',
          date: newLost,
        );
      } else if (newLost == null && prev != null) {
        await _gradeService.addUpdate(
          instructorId: instr.id,
          type: 'currency_loss',
          hours: 0,
          description: 'Currency ripristinata',
          date: DateTime.now(),
        );
      }
    } catch (_) {
      showAppError('Salvataggio perdita currency non riuscito. Riprova.');
    } finally {
      _reload();
    }
  }

  // ── Detail dialog ─────────────────────────────────────────────────────────
  void _showDetail(AppUser instr) {
    final teachH   = _gradeService.getTeachingHoursRollingYear(instr.id);
    final profH    = _gradeService.getProfessionalUpdateHoursLast2Years(instr.id);
    final theoryM  = _theoryMods(instr.id);
    final practM   = _practiceMods(instr.id);
    final byYear   = _teachingByYear(instr.id);
    final updates  = _gradeService.getUpdatesForInstructor(instr.id);
    final proposedLoss = _gradeService
        .getPendingUpdates()
        .where((u) => u.isCurrencyLoss && u.instructorId == instr.id)
        .firstOrNull;
    final profCutoff = DateTime.now().subtract(const Duration(days: 730));
    // Tutte le voci, anche fuori finestra (sbiadite): servono per correggerne la data.
    final profList = updates
        .where((u) => u.isProfessional)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final teachList2y = updates
        .where((u) => u.isTeaching && u.isApproved)
        .where((u) => u.date.isAfter(DateTime.now().subtract(const Duration(days: 730))))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final teachHours2y = teachList2y.fold<double>(0, (s, u) => s + u.hours) +
        _confirmedHoursLast2Years(instr.id);
    final grace    = _gradeService.ojtGrace(instr);
    final goTeach  = grace.teach || teachH >= 6;
    final goProf   = grace.prof || profH >= 35;
    final goDaa    = instr.daaExpiry == null || instr.goOverride ||
        instr.daaExpiry!.isAfter(DateTime.now());
    final go       = _gradeService.isGo(instr);
    final amend    = _refService.latestMtoeAmendment();
    final ackDate  = amend == null ? null : instr.mtoeAcks['${amend['n']}'];
    final qualMap = {
      for (final q in _refService.amcQualifications()) q.id: q,
    };
    final quals = (instr.qualifications ?? [])
        .map((id) => qualMap[id])
        .whereType<AmcQualification>()
        .toList();
    final lauree = quals
        .where((q) =>
            q.group.toLowerCase().contains('laurea') ||
            q.label.toLowerCase().contains('laurea'))
        .toList();
    final macchine = quals.where((q) => !lauree.contains(q)).toList();
    final users = {for (final u in _userService.getAllUsers()) u.id: u};
    final conf = (_db.amcData['conferimenti'] as Map?)?[instr.id] as Map?;
    final confAck = instr.confAcks['${conf?['decorrenza']}'];

    // Desktop (>= 1000 px): due colonne affiancate; mobile: una colonna.
    final screenSize = MediaQuery.of(context).size;
    final wide = screenSize.width >= 1000;
    final sAnag = <Widget>[
                      // ── Anagrafica ───────────────────────────────────────
                      _sectionTitle('Anagrafica / stato di servizio'),
                      const SizedBox(height: 8),
                      _kvRow('Nome', instr.fullName),
                      _kvRow('Grado / titolo', instr.titolo?.trim().isNotEmpty == true
                          ? instr.titolo! : '—'),
                      _kvRow('Licenza Part-66', instr.licenza?.trim().isNotEmpty == true
                          ? instr.licenza! : '—'),
                      _kvRow('Email', instr.email ?? '—'),
                      _kvRow('Username', instr.username ?? '—'),
                      _kvRow('Attivo', instr.isActive ? 'Sì' : 'No'),
                      _kvRow('Stato GO/NO-GO', go ? 'GO' : 'NO-GO'),
                      if (amend != null)
                        _kvRow(
                          'Emendamento ${amend['n']} MTOE',
                          ackDate != null
                              ? 'preso visione il ${DateFormat('dd/MM/yyyy').format(DateTime.parse(ackDate))}'
                              : 'non preso visione (NO GO)',
                        ),
                      _kvRow(
                        'Perdita currency',
                        instr.currencyLostAt != null
                            ? DateFormat('dd/MM/yyyy')
                                .format(instr.currencyLostAt!)
                            : proposedLoss != null
                                ? 'rilevata ${DateFormat('dd/MM/yyyy').format(proposedLoss.date)} — da validare'
                                : '—',
                      ),
                      _kvRow('Affiancamento', instr.ojtSummary ?? '—'),
                      if (instr.ojtNote?.trim().isNotEmpty == true)
                        _kvRow('Note affiancamento', instr.ojtNote!),
                      if (conf?['decorrenza'] != null)
                        _kvRow(
                          'Conferimento F-3-4',
                          confAck != null
                              ? 'preso visione il ${DateFormat('dd/MM/yyyy').format(DateTime.parse(confAck))}'
                              : 'non preso visione',
                        ),
                      if (instr.ojtTutorId != null)
                        _kvRow('Tutor', users[instr.ojtTutorId]?.fullName ?? '—'),
                      if (instr.ojtAt != null) ...[
                        const SizedBox(height: 8),
                        _sectionTitle('Periodi di affiancamento'),
                        OjtPeriodsPanel(
                          userId: instr.id,
                          viewerId: ref.read(authProvider).currentUser?.id ?? '',
                          fasi: const {'teoria', 'pratica'},
                          isAdmin: true,
                        ),
                      ],
                      const SizedBox(height: 8),
                      // Fascicolo: moduli MTOE compilati dai dati dell'app.
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        OutlinedButton.icon(
                          onPressed: () => PdfExportService.downloadServiceRecord(
                            u: instr,
                            gradeService: _gradeService,
                            quals: quals,
                            users: users,
                            conferimento: conf,
                          ),
                          icon: const Icon(Icons.print, size: 16),
                          label: const Text('Stampa F-3-2', style: TextStyle(fontSize: 12)),
                        ),
                        for (final rec in [
                          ...instr.ojtHistory,
                          if (instr.ojtAt != null) PdfExportService.currentOjt(instr),
                        ])
                          OutlinedButton.icon(
                            onPressed: () => PdfExportService.downloadOjtRecord(
                              u: instr,
                              rec: rec,
                              users: users,
                              conferimento: conf,
                            ),
                            icon: const Icon(Icons.print, size: 16),
                            label: Text(
                              'Stampa F-3-7 del ${DateFormat('dd/MM/yyyy').format(DateTime.parse('${rec['at']}'))}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                      ]),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          _editCurrencyLost(instr);
                        },
                        icon: const Icon(Icons.event_busy, size: 16,
                            color: kError),
                        label: Text(
                          instr.currencyLostAt == null
                              ? 'Registra perdita currency'
                              : 'Modifica perdita currency',
                          style: const TextStyle(color: kError, fontSize: 12),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: kError),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _sectionTitle('Scansione MAML'),
                      const SizedBox(height: 8),
                      MamlScanPanel(
                        userId: instr.id,
                        viewerId: ref.read(authProvider).currentUser?.id ?? '',
                        name: instr.fullName,
                        isAdmin: true,
                      ),
                      const SizedBox(height: 16),
    ];
    final sQuals = <Widget>[
                      // ── Qualifiche / abilitazioni ────────────────────────
                      _sectionTitle('Abilitazioni e lauree (AMC)'),
                      const SizedBox(height: 8),
                      if (quals.isEmpty)
                        const Text('Nessuna qualifica compilata',
                            style: TextStyle(color: kTextDim, fontSize: 12))
                      else ...[
                        if (lauree.isNotEmpty) ...[
                          const Text('Lauree / titoli',
                              style: TextStyle(color: kTextDim, fontSize: 11)),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 4, runSpacing: 4,
                            children: lauree
                                .map((q) => _chip(q.label, kWarning))
                                .toList(),
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (macchine.isNotEmpty) ...[
                          const Text('Abilitazioni macchine / categorie',
                              style: TextStyle(color: kTextDim, fontSize: 11)),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 4, runSpacing: 4,
                            children: macchine
                                .map((q) => _chip(
                                    q.group.isNotEmpty
                                        ? '${q.group}: ${q.label}'
                                        : q.label,
                                    kPrimary))
                                .toList(),
                          ),
                        ],
                      ],
                      const SizedBox(height: 20),
    ];
    final sCurr = <Widget>[
                      // ── Currency ─────────────────────────────────────────
                      _sectionTitle('Idoneità (Currency) — come schermo GO/NO-GO'),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(child: _currencyCard(
                          'Ore lezione (ultimi 365 giorni)',
                          teachH, 6, goTeach,
                          override: grace.teach && teachH < 6,
                        )),
                        const SizedBox(width: 12),
                        Expanded(child: _currencyCard(
                          'Ore aggiornamento professionale (2 anni)',
                          profH, 35, goProf,
                          override: grace.prof && profH < 35,
                        )),
                      ]),
                      const SizedBox(height: 8),
                      _daaCard(instr, goDaa),
                      const SizedBox(height: 12),
                      _sectionTitle('Ore lezione per corso (tocca per il dettaglio)'),
                      const SizedBox(height: 8),
                      InstructorLessonsByCourse(instructorId: instr.id),
                      const SizedBox(height: 4),
                      // OJT: nuovo / modifica / chiusura
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        OutlinedButton.icon(
                          onPressed: () async {
                            Navigator.pop(context);
                            await _editOjt(instr, fresh: true);
                          },
                          icon: const Icon(Icons.how_to_reg, size: 16, color: kWarning),
                          label: const Text('Disponi nuovo affiancamento',
                              style: TextStyle(color: kWarning, fontSize: 12)),
                          style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: kWarning),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6)),
                        ),
                        if (instr.ojtAt != null ||
                            _gradeService.lastOjtDate(instr.id) != null)
                          OutlinedButton.icon(
                            onPressed: () async {
                              Navigator.pop(context);
                              await _editOjt(instr);
                            },
                            icon: const Icon(Icons.edit, size: 16, color: kPrimary),
                            label: const Text('Modifica affiancamento',
                                style: TextStyle(color: kPrimary, fontSize: 12)),
                            style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: kPrimary),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 6)),
                          ),
                        if (instr.goOverride)
                          OutlinedButton.icon(
                            onPressed: () async {
                              Navigator.pop(context);
                              await _toggleGoOverride(instr);
                            },
                            icon: const Icon(Icons.lock_open, size: 16, color: kError),
                            label: const Text('Chiudi affiancamento',
                                style: TextStyle(color: kError, fontSize: 12)),
                            style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: kError),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 6)),
                          ),
                      ]),
                      const SizedBox(height: 20),
    ];
    final sHist = <Widget>[
                      // ── Storico perdita / OJT ────────────────────────────
                      Builder(builder: (_) {
                        final hist = updates
                            .where((u) => u.isCurrencyLoss || u.isOjt)
                            .toList()
                          ..sort((a, b) => b.date.compareTo(a.date));
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _sectionTitle(
                                'Storico perdita currency / affiancamento (${hist.length})'),
                            const SizedBox(height: 8),
                            if (hist.isEmpty)
                              const Text('Nessun evento registrato',
                                  style: TextStyle(
                                      color: kTextDim, fontSize: 12))
                            else
                              ...hist.map((u) => Padding(
                                    padding:
                                        const EdgeInsets.only(bottom: 4),
                                    child: Row(children: [
                                      SizedBox(
                                        width: 92,
                                        child: Text(
                                          DateFormat('dd/MM/yyyy')
                                              .format(u.date),
                                          softWrap: false,
                                          style: const TextStyle(
                                              color: kTextDim,
                                              fontSize: 11),
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          u.description,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: u.isCurrencyLoss
                                                ? kError
                                                : kWarning,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                    ]),
                                  )),
                            const SizedBox(height: 20),
                          ],
                        );
                      }),
    ];
    final sYears = <Widget>[
                      // ── Ore insegnamento 2 anni ──────────────────────────
                      _sectionTitle(
                          'Ore insegnamento ultimi 2 anni: '
                          '${teachHours2y.toStringAsFixed(0)}h'),
                      const SizedBox(height: 8),
                      _sectionTitle('Storico ore insegnamento per anno'),
                      const SizedBox(height: 8),
                      if (byYear.isEmpty)
                        const Text('Nessun dato',
                            style: TextStyle(color: kTextDim, fontSize: 12))
                      else
                        ...byYear.map((e) => Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(children: [
                            SizedBox(
                              width: 44,
                              child: Text('${e['year']}',
                                  style: const TextStyle(color: kTextDim,
                                      fontSize: 12, fontWeight: FontWeight.bold)),
                            ),
                            Expanded(child: LinearProgressIndicator(
                              value: ((e['hours'] as double) / 100).clamp(0.0, 1.0),
                              color: kPrimary,
                              backgroundColor: kSurface,
                              minHeight: 6,
                              borderRadius: BorderRadius.circular(3),
                            )),
                            const SizedBox(width: 8),
                            Text('${(e['hours'] as double).toStringAsFixed(0)}h',
                                style: const TextStyle(color: kText, fontSize: 12)),
                          ]),
                        )),
                      const SizedBox(height: 20),
    ];
    // Insegnamento esterno ai corsi 147 (es. altri enti), inserito dall'istruttore.
    final teachCutoff = DateTime.now().subtract(const Duration(days: 365));
    final teachList = updates.where((u) => u.isTeaching).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    Widget updRow(InstructorUpdate u, DateTime cutoff) => Opacity(
                          opacity: u.date.isAfter(cutoff) ? 1 : 0.45,
                          child: Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(children: [
                            SizedBox(
                              width: 92,
                              child: Text(
                                DateFormat('dd/MM/yyyy').format(u.date),
                                softWrap: false,
                                style: const TextStyle(color: kTextDim, fontSize: 11),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: kAccent.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text('${_fmtHours(u.hours)}h',
                                  style: const TextStyle(color: kAccent,
                                      fontSize: 11, fontWeight: FontWeight.bold)),
                            ),
                            const SizedBox(width: 8),
                            Expanded(child: Text(u.description,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: kTextDim, fontSize: 11))),
                            IconButton(
                              icon: const Icon(Icons.edit, color: kPrimary),
                              tooltip: 'Modifica voce',
                              iconSize: 16,
                              padding: const EdgeInsets.all(4),
                              constraints: const BoxConstraints(),
                              onPressed: () => _editUpdate(instr, u),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, color: kError),
                              tooltip: 'Elimina voce',
                              iconSize: 16,
                              padding: const EdgeInsets.all(4),
                              constraints: const BoxConstraints(),
                              onPressed: () => _deleteUpdate(instr, u),
                            ),
                          ]),
                        ));
    final sProf = <Widget>[
                      // ── Aggiornamenti professionali ──────────────────────
                      _sectionTitle(
                          'Aggiornamenti professionali svolti (ultimi 2 anni: '
                          '${profH.toStringAsFixed(0)}h / 35h)'),
                      const SizedBox(height: 8),
                      if (profList.isEmpty)
                        const Text('Nessun aggiornamento registrato',
                            style: TextStyle(color: kTextDim, fontSize: 12))
                      else
                        ...profList.map((u) => updRow(u, profCutoff)),
                      const SizedBox(height: 20),
                      _sectionTitle(
                          'Insegnamento esterno (ultimi 365 giorni: '
                          '${_fmtHours(_gradeService.getManualTeachingHoursRollingYear(instr.id))}h)'),
                      const SizedBox(height: 8),
                      if (teachList.isEmpty)
                        const Text('Nessuna ora di insegnamento esterno registrata',
                            style: TextStyle(color: kTextDim, fontSize: 12))
                      else
                        ...teachList.map((u) => updRow(u, teachCutoff)),
                      const SizedBox(height: 20),
    ];
    final sMat = <Widget>[
                      // ── Sottomoduli / materie assegnate ──────────────────
                      _sectionTitle('Materie assegnate (griglia AMC)'),
                      const SizedBox(height: 8),
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _sectionTitle('Teoria (${theoryM.length} sottomod.)'),
                            const SizedBox(height: 6),
                            theoryM.isEmpty
                                ? const Text('—',
                                    style: TextStyle(color: kTextDim, fontSize: 11))
                                : Wrap(
                                    spacing: 4, runSpacing: 4,
                                    children: theoryM
                                        .map((s) => _chip(s, kPrimary))
                                        .toList(),
                                  ),
                          ],
                        )),
                        const SizedBox(width: 16),
                        Expanded(child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _sectionTitle('Pratica (${practM.length} sottomod.)'),
                            const SizedBox(height: 6),
                            practM.isEmpty
                                ? const Text('—',
                                    style: TextStyle(color: kTextDim, fontSize: 11))
                                : Wrap(
                                    spacing: 4, runSpacing: 4,
                                    children: practM
                                        .map((s) => _chip(s, kAccent))
                                        .toList(),
                                  ),
                          ],
                        )),
                      ]),
    ];
    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setDlg) => Dialog(
          backgroundColor: kCard,
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: wide ? 1480 : 760,
              maxHeight: (screenSize.height - 48).clamp(420.0, 900.0),
            ),
            child: Column(children: [
              // Header
              Container(
                color: kSurface,
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
                child: Row(children: [
                  Expanded(child: Text(instr.fullName,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kText, fontSize: 18,
                          fontWeight: FontWeight.bold))),
                  if (instr.goOverride)
                    Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: kWarning.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: kWarning),
                      ),
                      child: Text(
                          AppUser.ojtKindLabel(instr.ojtKind) ?? 'Affiancamento',
                          style: const TextStyle(color: kWarning,
                              fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                  if (instr.currencyLostAt != null && !instr.goOverride)
                    Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: kError.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: kError),
                      ),
                      child: const Text('CURRENCY PERSA',
                          style: TextStyle(color: kError,
                              fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                  _goBadge(go),
                  const SizedBox(width: 4),
                  MamlButton(
                    userId: instr.id,
                    name: instr.fullName,
                    canPrint: true,
                  ),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline, color: kPrimary),
                    tooltip: 'Aggiungi ore',
                    onPressed: () {
                      Navigator.pop(context);
                      _addUpdate(instr);
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: kTextDim),
                    onPressed: () => Navigator.pop(context),
                  ),
                ]),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: wide
                        ? [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [...sAnag, ...sQuals, ...sHist, ...sYears],
                                  ),
                                ),
                                const SizedBox(width: 28),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [...sCurr, ...sProf, ...sMat],
                                  ),
                                ),
                              ],
                            ),
                          ]
                        : [
                            ...sAnag, ...sQuals, ...sCurr, ...sHist,
                            ...sYears, ...sProf, ...sMat,
                          ],
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  double _confirmedHoursLast2Years(String uid) {
    final cutoff = DateTime.now().subtract(const Duration(days: 730));
    var n = 0.0;
    for (final raw in _db.schedules) {
      if (raw['instructor_id'] != uid) continue;
      if (raw['confirmed'] != true) continue;
      if ((raw['time_slot'] as int? ?? 0) <= 0) continue;
      final d = DateTime.tryParse(raw['date'] as String? ?? '');
      if (d == null || !d.isAfter(cutoff)) continue;
      n += 1;
    }
    return n;
  }

  Widget _kvRow(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(children: [
          SizedBox(
            width: 140,
            child: Text(k,
                style: const TextStyle(color: kTextDim, fontSize: 12)),
          ),
          Expanded(
            child: Text(v,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: kText, fontSize: 12)),
          ),
        ]),
      );

  // ── Widget helpers ────────────────────────────────────────────────────────
  Widget _goBadge(bool go) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: (go ? kAccent : kError).withOpacity(0.15),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: go ? kAccent : kError),
    ),
    child: Text(go ? 'GO' : 'NO-GO',
        style: TextStyle(
            color: go ? kAccent : kError,
            fontWeight: FontWeight.bold,
            fontSize: 12)),
  );

  Widget _currencyCard(String label, double val, double req, bool ok,
      {bool override = false}) =>
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color: ok
                  ? (override ? kWarning.withOpacity(0.4) : kAccent.withOpacity(0.3))
                  : kError.withOpacity(0.3)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: kTextDim, fontSize: 11)),
          const SizedBox(height: 6),
          Row(children: [
            if (override)
              const Text('AFF.', style: TextStyle(color: kWarning,
                  fontSize: 22, fontWeight: FontWeight.bold))
            else
              Text(val.toStringAsFixed(0),
                  style: TextStyle(
                      color: ok ? kAccent : kError,
                      fontSize: 24,
                      fontWeight: FontWeight.bold)),
            Text(override ? '' : ' / ${req.toStringAsFixed(0)}h',
                style: const TextStyle(color: kTextDim, fontSize: 13)),
          ]),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: override ? 1.0 : (val / req).clamp(0.0, 1.0),
            color: override ? kWarning : (ok ? kAccent : kError),
            backgroundColor: kBg,
            minHeight: 5,
            borderRadius: BorderRadius.circular(3),
          ),
        ]),
      );

  Widget _daaCard(AppUser instr, bool ok) {
    final expiry = instr.daaExpiry;
    final color  = expiry == null ? kTextDim : (ok ? kAccent : kError);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(expiry == null ? 0.15 : 0.35)),
      ),
      child: Row(children: [
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Aggiornamento biennale DAAA (M10)',
                style: TextStyle(color: kTextDim, fontSize: 11)),
            const SizedBox(height: 4),
            Text(
              expiry == null
                  ? 'Non applicabile'
                  : 'Scade: ${DateFormat('dd/MM/yyyy').format(expiry)}',
              style: TextStyle(
                color: color,
                fontSize: 14,
                fontWeight: expiry != null ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        )),
        if (expiry != null && !ok)
          Container(
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: kError.withOpacity(0.12),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text('SCADUTA', style: TextStyle(color: kError, fontSize: 10, fontWeight: FontWeight.bold)),
          ),
        TextButton.icon(
          onPressed: () {
            Navigator.pop(context);
            _editDaaExpiry(instr);
          },
          icon: const Icon(Icons.edit_calendar, size: 14),
          label: Text(expiry == null ? 'Imposta' : 'Modifica',
              style: const TextStyle(fontSize: 11)),
          style: TextButton.styleFrom(
            foregroundColor: kPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          ),
        ),
      ]),
    );
  }

  Widget _sectionTitle(String t) => Text(t,
      style: const TextStyle(
          color: kText, fontSize: 13, fontWeight: FontWeight.bold));

  Widget _chip(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: color.withOpacity(0.1),
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: color.withOpacity(0.3)),
    ),
    child: Text(label, style: TextStyle(color: color, fontSize: 10)),
  );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final amend = _refService.latestMtoeAmendment();
    // Compute GO for each instructor
    final rows = _instructors.map<_Row>((instr) {
      final teachH = _gradeService.getTeachingHoursRollingYear(instr.id);
      final profH  = _gradeService.getProfessionalUpdateHoursLast2Years(instr.id);
      final grace = _gradeService.ojtGrace(instr, now: now);
      final goT  = grace.teach || teachH >= 6;
      final goP  = grace.prof || profH >= 35;
      final goDaa = instr.daaExpiry == null || instr.goOverride || instr.daaExpiry!.isAfter(now);
      final go  = _gradeService.isGo(instr, now: now);
      // "In scadenza": oggi GO ma NO-GO tra expiringSoonDays giorni (senza
      // contare ore future non ancora registrate).
      final ev = _gradeService.currencyEvents(instr.id);
      final expiring = go &&
          !goOn(DateTime(now.year, now.month, now.day + expiringSoonDays),
              teach: ev.teach,
              prof: ev.prof,
              user: instr,
              lastOjt: _gradeService.lastOjtDate(instr.id));
      final bucket = priorityBucket(
          go: go, lossValidated: instr.currencyLostAt != null, expiringSoon: expiring);
      return (instr: instr, teachH: teachH, profH: profH, goT: goT, goP: goP,
          goDaa: goDaa, go: go, bucket: bucket);
    }).toList();
    final pendingLossIds = _gradeService
        .getPendingUpdates()
        .where((u) => u.isCurrencyLoss)
        .map((u) => u.instructorId)
        .toSet();

    // Filter
    final filtered = _filterGo == null
        ? rows
        : rows.where((r) => r.go == _filterGo).toList();

    // Sort
    filtered.sort((a, b) => switch (_sortMode) {
      _SortMode.priority => a.bucket != b.bucket
          ? a.bucket.compareTo(b.bucket)
          : a.instr.cognome.compareTo(b.instr.cognome),
      _SortMode.name    => a.instr.cognome.compareTo(b.instr.cognome),
      _SortMode.goFirst => b.go ? 1 : (a.go ? -1 : a.instr.cognome.compareTo(b.instr.cognome)),
      _SortMode.noGoFirst => a.go ? 1 : (b.go ? -1 : a.instr.cognome.compareTo(b.instr.cognome)),
      _SortMode.teachH  => b.teachH.compareTo(a.teachH),
      _SortMode.profH   => b.profH.compareTo(a.profH),
    });

    final goCount   = rows.where((r) => r.go).length;
    final noGoCount = rows.length - goCount;

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
        child: Row(children: [
          Text('Stati di servizio (${_instructors.length})',
              style: Theme.of(context).textTheme.titleLarge),
          const Spacer(),
          OutlinedButton.icon(
            onPressed: _publishAmendment,
            icon: const Icon(Icons.menu_book, size: 16),
            label: const Text('Emendamento MTOE', style: TextStyle(fontSize: 12)),
            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: _addGroupUpdate,
            icon: const Icon(Icons.groups, size: 16),
            label: const Text('Aggiornamento di gruppo', style: TextStyle(fontSize: 12)),
            style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
          ),
          const SizedBox(width: 8),
          IconButton(
              icon: const Icon(Icons.refresh, color: kTextDim),
              onPressed: _reload),
        ]),
      ),
      // Filters + Sort bar
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Row(children: [
          // GO filter chips
          _filterChip('Tutti', _filterGo == null, kTextDim,
              () => setState(() => _filterGo = null)),
          const SizedBox(width: 6),
          _filterChip('GO ($goCount)', _filterGo == true, kAccent,
              () => setState(() => _filterGo = true)),
          const SizedBox(width: 6),
          _filterChip('NO-GO ($noGoCount)', _filterGo == false, kError,
              () => setState(() => _filterGo = false)),
          const Spacer(),
          IconButton(
            icon: Icon(_gridView ? Icons.view_list : Icons.grid_view,
                color: kTextDim, size: 20),
            tooltip: _gridView ? 'Vista elenco' : 'Vista a quadrati',
            onPressed: () => setState(() => _gridView = !_gridView),
          ),
          // Sort menu
          PopupMenuButton<_SortMode>(
            color: kSurface,
            tooltip: 'Ordina',
            icon: const Icon(Icons.sort, color: kTextDim, size: 20),
            onSelected: (m) => setState(() => _sortMode = m),
            itemBuilder: (_) => const [
              PopupMenuItem(value: _SortMode.priority, child: Text('Priorità', style: TextStyle(color: kText))),
              PopupMenuItem(value: _SortMode.name,     child: Text('A-Z', style: TextStyle(color: kText))),
              PopupMenuItem(value: _SortMode.goFirst,  child: Text('GO prima', style: TextStyle(color: kText))),
              PopupMenuItem(value: _SortMode.noGoFirst,child: Text('NO-GO prima', style: TextStyle(color: kText))),
              PopupMenuItem(value: _SortMode.teachH,   child: Text('Ore lezione ↓', style: TextStyle(color: kText))),
              PopupMenuItem(value: _SortMode.profH,    child: Text('Ore aggiorn. ↓', style: TextStyle(color: kText))),
            ],
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text(
            "GO se: ≥6h insegnamento (365gg) E ≥35h aggiorn. prof. (2 anni). L'affiancamento bypassa entrambi e decade automaticamente al raggiungimento di entrambi i requisiti.",
            style: TextStyle(color: kTextDim, fontSize: 11),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 14, runSpacing: 4, children: [
            _legendDot(kError, 'NO-GO, perdita da validare'),
            _legendDot(kWarning, 'GO in scadenza (entro $expiringSoonDays gg)'),
            _legendDot(kAccent, 'GO'),
            _legendDot(kError.withOpacity(0.4), 'NO-GO, perdita validata'),
          ]),
        ]),
      ),
      _PendingUpdatesSection(
        gradeService: _gradeService,
        notifService: _notifService,
        userService: _userService,
        onChanged: _load, // cache già aggiornata: niente rete
      ),
      _PendingMamlSection(
        userService: _userService,
        adminId: ref.read(authProvider).currentUser?.id ?? '',
      ),
      Expanded(
        child: Builder(builder: (context) {
          final theoryH  = _confirmedHoursMap(true);
          final practiceH = _confirmedHoursMap(false);
          if (_gridView) {
            return GridView.builder(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 130,
                childAspectRatio: 1.0,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: filtered.length,
              itemBuilder: (_, i) =>
                  _gridTile(filtered[i], pendingLossIds.contains(filtered[i].instr.id)),
            );
          }
          return ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          itemCount: filtered.length,
          itemBuilder: (_, i) {
            final r      = filtered[i];
            final instr  = r.instr;
            final teachH = r.teachH;
            final profH  = r.profH;
            final goT    = r.goT;
            final goP    = r.goP;
            final go     = r.go;
            final goDaa  = r.goDaa;

            return Card(
              color: kCard,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(
                    color: go
                        ? kAccent.withOpacity(0.2)
                        : kError.withOpacity(0.2)),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _showDetail(instr),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(children: [
                    _goBadge(go),
                    const SizedBox(width: 14),
                    // Nome
                    SizedBox(
                      width: 200,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(instr.fullName,
                              style: const TextStyle(color: kText,
                                  fontSize: 13, fontWeight: FontWeight.w600)),
                          if (instr.goOverride)
                            Text(
                              AppUser.ojtKindLabel(instr.ojtKind) ??
                                  'GO (affiancamento)',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: kWarning, fontSize: 10),
                            )
                          else if (instr.currencyLostAt != null)
                            Text(
                              'Currency persa ${DateFormat('dd/MM/yy').format(instr.currencyLostAt!)}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: kError, fontSize: 10),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    _miniStat('Lez. 365gg',
                        goT && teachH < 6 ? 'AFF.' : '${teachH.toStringAsFixed(0)}h / 6h',
                        goT),
                    const SizedBox(width: 16),
                    _miniStat('Aggiorn. 2 anni',
                        goP && profH < 35 ? 'AFF.' : '${profH.toStringAsFixed(0)}h / 35h',
                        goP),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Wrap(spacing: 4, runSpacing: 4, children: [
                        _chip('T: ${theoryH[instr.id] ?? 0}h', kPrimary),
                        _chip('P: ${practiceH[instr.id] ?? 0}h', kAccent),
                        if (instr.daaExpiry != null)
                          _chip(
                            'DAAA ${DateFormat('MM/yy').format(instr.daaExpiry!)}',
                            goDaa ? kAccent : kError,
                          ),
                        if (!GradeService.mtoeAcked(instr, amend))
                          _chip('Emendamento ${amend!['n']} da vedere', kError),
                      ]),
                    ),
                    MamlButton(
                      userId: instr.id,
                      name: instr.fullName,
                      canPrint: true,
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline,
                          color: kPrimary, size: 20),
                      tooltip: 'Aggiungi ore',
                      onPressed: () => _addUpdate(instr),
                    ),
                    const Icon(Icons.chevron_right, color: kTextDim, size: 18),
                  ]),
                ),
              ),
            );
          },
        );
        }),
      ),
    ]);
  }

  Widget _legendDot(Color c, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
      ),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(color: kTextDim, fontSize: 11)),
    ],
  );

  /// Tile della vista a quadrati; colore per priorità (0 NO-GO da validare,
  /// 1 GO in scadenza, 2 GO, 3 NO-GO con perdita validata).
  Widget _gridTile(_Row r, bool lossPending) {
    final instr = r.instr;
    final c = switch (r.bucket) {
      0 => kError,
      1 => kWarning,
      2 => kAccent,
      _ => kError.withOpacity(0.45),
    };
    final sub = lossPending
        ? 'perdita da validare'
        : instr.goOverride
            ? (AppUser.ojtKindLabel(instr.ojtKind) ?? 'Affiancamento')
            : instr.currencyLostAt != null
                ? 'persa ${DateFormat('dd/MM/yy').format(instr.currencyLostAt!)}'
                : '${r.teachH.toStringAsFixed(0)}h · ${r.profH.toStringAsFixed(0)}h';
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _showDetail(instr),
      child: Card(
        color: c.withOpacity(0.12),
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c, width: 1.5),
        ),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(r.go ? Icons.check_circle : Icons.cancel, color: c, size: 20),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(instr.nome,
                    maxLines: 1, style: const TextStyle(color: kText, fontSize: 13)),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(instr.cognome,
                    maxLines: 1,
                    style: const TextStyle(
                        color: kText, fontSize: 14, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(sub, maxLines: 1, style: TextStyle(color: c, fontSize: 10)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniStat(String label, String val, bool ok) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: kTextDim, fontSize: 10)),
      Text(val,
          style: TextStyle(
              color: ok ? kAccent : kError,
              fontSize: 12,
              fontWeight: FontWeight.bold)),
    ],
  );

  Widget _filterChip(String label, bool selected, Color color, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: selected ? color.withOpacity(0.15) : kSurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: selected ? color : kBorder),
          ),
          child: Text(label,
              style: TextStyle(
                  color: selected ? color : kTextDim,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal)),
        ),
      );
}

enum _SortMode { priority, name, goFirst, noGoFirst, teachH, profH }

typedef _Row = ({
  AppUser instr,
  double teachH,
  double profH,
  bool goT,
  bool goP,
  bool goDaa,
  bool go,
  int bucket,
});

class _PendingUpdatesSection extends StatefulWidget {
  final GradeService gradeService;
  final NotificationService notifService;
  final UserService userService;
  final VoidCallback onChanged;

  const _PendingUpdatesSection({
    required this.gradeService,
    required this.notifService,
    required this.userService,
    required this.onChanged,
  });

  @override
  State<_PendingUpdatesSection> createState() => _PendingUpdatesSectionState();
}

class _PendingUpdatesSectionState extends State<_PendingUpdatesSection> {
  // ponytail: un solo lock per tutta la lista (non per riga): dopo ogni azione
  // la lista si riordina e un secondo tap veloce colpirebbe un'altra riga.
  // Cooldown fisso 600 ms, nessuna coda di tap.
  String? _busyId;
  bool _cooldown = false;

  GradeService get gradeService => widget.gradeService;
  NotificationService get notifService => widget.notifService;
  UserService get userService => widget.userService;

  Future<void> _run(InstructorUpdate u, Future<void> Function() action) async {
    if (_busyId != null || _cooldown) return;
    setState(() => _busyId = u.id);
    try {
      await action();
      widget.onChanged();
    } catch (_) {
      showAppError('Operazione non riuscita. Riprova.');
    } finally {
      if (mounted) {
        setState(() {
          _busyId = null;
          _cooldown = true;
        });
      }
    }
    await Future.delayed(const Duration(milliseconds: 600));
    if (mounted) setState(() => _cooldown = false);
  }

  @override
  Widget build(BuildContext context) {
    final pending = gradeService.getPendingUpdates();
    if (pending.isEmpty) return const SizedBox.shrink();
    final locked = _busyId != null || _cooldown;

    return Container(
      margin: const EdgeInsets.fromLTRB(24, 0, 24, 12),
      decoration: BoxDecoration(
        color: kWarning.withOpacity(0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kWarning.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: Row(children: [
              const Icon(Icons.pending_actions, color: kWarning, size: 16),
              const SizedBox(width: 6),
              Text(
                'Aggiornamenti in attesa di validazione (${pending.length})',
                style: const TextStyle(color: kWarning, fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ]),
          ),
          const Divider(color: kBorder, height: 1),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: SingleChildScrollView(
              child: Column(children: pending.map((u) {
            final instr = userService.findById(u.instructorId);
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(children: [
                const Icon(Icons.update, color: kWarning, size: 16),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        instr?.fullName ?? u.instructorId,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kText, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        u.isCurrencyLoss
                            ? 'Perdita currency · ${DateFormat('dd/MM/yyyy').format(u.date)}'
                            : '${u.description} · ${u.hours.toStringAsFixed(0)}h · ${DateFormat('dd/MM/yyyy').format(u.date)}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kTextDim, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                if (_busyId == u.id)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 22, vertical: 6),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else ...[
                  TextButton(
                    onPressed: locked
                        ? null
                        : () => _run(u, () async {
                              if (u.isCurrencyLoss) {
                                await CurrencyLossService().validate(u);
                              } else {
                                await gradeService.approveUpdate(u.id, u.instructorId);
                                await notifService.notifyUpdateApproved(
                                  instructorId: u.instructorId,
                                  description: u.description,
                                );
                              }
                            }),
                    style: TextButton.styleFrom(
                      foregroundColor: kAccent,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    ),
                    child: Text(u.isCurrencyLoss ? 'Valida' : 'Approva',
                        style: const TextStyle(fontSize: 11)),
                  ),
                  TextButton(
                    onPressed: locked
                        ? null
                        : () => _run(u, () async {
                              if (u.isCurrencyLoss) {
                                await CurrencyLossService().reject(u);
                              } else {
                                await gradeService.deleteUpdate(u.id, u.instructorId);
                              }
                            }),
                    style: TextButton.styleFrom(
                      foregroundColor: kError,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    ),
                    child: const Text('Rifiuta', style: TextStyle(fontSize: 11)),
                  ),
                ],
              ]),
            );
          }).toList()),
            ),
          ),
        ],
      ),
    );
  }
}

class _PendingMamlSection extends StatefulWidget {
  final UserService userService;
  final String adminId;

  const _PendingMamlSection({
    required this.userService,
    required this.adminId,
  });

  @override
  State<_PendingMamlSection> createState() => _PendingMamlSectionState();
}

class _PendingMamlSectionState extends State<_PendingMamlSection> {
  final _service = MamlScanService();
  String? _busyId;

  Future<void> _run(String uid, Future<void> Function() job) async {
    if (_busyId != null) return;
    setState(() => _busyId = uid);
    try {
      await job();
    } catch (e) {
      showAppError('$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _reject(String uid) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Rifiuta scansione MAML', style: TextStyle(color: kText)),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: ctrl,
            style: const TextStyle(color: kText),
            decoration: const InputDecoration(
              hintText: 'Motivo per l\'istruttore (facoltativo)',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla', style: TextStyle(color: kTextDim)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kError),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Rifiuta'),
          ),
        ],
      ),
    );
    final reason = ctrl.text;
    ctrl.dispose();
    if (ok == true) {
      await _run(uid, () => _service.reject(uid, reason: reason));
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: GhDbService().changes,
    builder: (context, _, __) {
      final pending = _service.pendingRecords();
      if (pending.isEmpty) return const SizedBox.shrink();
      return Container(
        margin: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        decoration: BoxDecoration(
          color: kWarning.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kWarning.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: Row(children: [
                const Icon(Icons.badge_outlined, color: kWarning, size: 16),
                const SizedBox(width: 6),
                Text(
                  'Scansioni MAML da verificare (${pending.length})',
                  style: const TextStyle(
                      color: kWarning, fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ]),
            ),
            const Divider(color: kBorder, height: 1),
            for (final rec in pending) ...[
              Builder(builder: (context) {
                final uid = rec['id'] as String;
                final file = rec['pending'] as Map;
                final name = widget.userService.findById(uid)?.fullName ?? uid;
                final at = DateTime.tryParse(file['at'] as String? ?? '');
                final busy = _busyId != null;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(children: [
                    const Icon(Icons.badge_outlined, color: kWarning, size: 16),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: kText, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                          if (at != null)
                            Text(
                              'Caricata il ${DateFormat('dd/MM/yyyy').format(at)}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: kTextDim, fontSize: 11),
                            ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => showMamlViewer(
                                context,
                                file,
                                title: 'MAML · $name',
                                canPrint: true,
                              ),
                      style: TextButton.styleFrom(
                        foregroundColor: kPrimary,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      ),
                      child: const Text('Visualizza', style: TextStyle(fontSize: 11)),
                    ),
                    if (_busyId == uid)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    else ...[
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => _run(
                                uid, () => _service.approve(uid, widget.adminId)),
                        style: TextButton.styleFrom(
                          foregroundColor: kAccent,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        ),
                        child: const Text('Approva', style: TextStyle(fontSize: 11)),
                      ),
                      TextButton(
                        onPressed: busy ? null : () => _reject(uid),
                        style: TextButton.styleFrom(
                          foregroundColor: kError,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        ),
                        child: const Text('Rifiuta', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ]),
                );
              }),
            ],
          ],
        ),
      );
    },
  );
}

class _RemoveDate {
  const _RemoveDate();
}
