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
import 'currency_dashboard_widgets.dart';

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
  final _searchCtrl    = TextEditingController();
  List<AppUser> _instructors = [];
  _CurrencyFilter _filter = _CurrencyFilter.all;
  String _search = '';
  _SortMode _sortMode = _SortMode.priority;
  bool _gridView = true; // quadrati di default, elenco con il toggle
  bool _showAttentionPanel = true;
  bool _narrowAttentionTab = false;
  final _lossService = CurrencyLossService();

  @override
  void initState() {
    super.initState();
    _load();
    _autoDecayOjt().then((_) => _autoSync());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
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
  // ne prende visione dalla home per restare GO.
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
    final maml = [instr.mamlNumber, instr.licenza]
        .whereType<String>()
        .where((s) => s.trim().isNotEmpty)
        .join(' - ');
    final sAnag = <Widget>[
                      // ── Anagrafica ───────────────────────────────────────
                      _sectionTitle('Anagrafica / stato di servizio'),
                      const SizedBox(height: 8),
                      _kvRow('Nome', instr.fullName),
                      _kvRow('Licenza MAML', maml.isEmpty ? '—' : maml),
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
                          'Conferimento MTOE-IS-03',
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
                          label: const Text('Stampa MTOE-IS-04', style: TextStyle(fontSize: 12)),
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
                              'Stampa ${rec['kind'] == 'ripristino' ? 'MTOE-IS-02' : 'MTOE-IS-01'} del ${DateFormat('dd/MM/yyyy').format(DateTime.parse('${rec['at']}'))}',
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
    return ValueListenableBuilder<int>(
      valueListenable: GhDbService().changes,
      builder: (context, _, __) => _buildDashboard(context),
    );
  }

  Widget _buildDashboard(BuildContext context) {
    final now = DateTime.now();
    final amend = _refService.latestMtoeAmendment();
    final amendNum = (amend?['n'] as num?)?.toInt();
    final pendingUpdates = _gradeService.getPendingUpdates();
    final pendingLossIds = pendingUpdates
        .where((u) => u.isCurrencyLoss)
        .map((u) => u.instructorId)
        .toSet();
    final pendingMamlCount = MamlScanService().pendingRecords().length;
    final pendingTotal = pendingUpdates.length + pendingMamlCount;

    // Calcolo stato GO / scadenza / motivi per ciascun istruttore.
    final rows = _instructors.map<CurrencyRowData>((instr) {
      final teachH = _gradeService.getTeachingHoursRollingYear(instr.id);
      final profH = _gradeService.getProfessionalUpdateHoursLast2Years(instr.id);
      final grace = _gradeService.ojtGrace(instr, now: now);
      final goT = grace.teach || teachH >= 6;
      final goP = grace.prof || profH >= 35;
      final goDaa = instr.daaExpiry == null ||
          instr.goOverride ||
          instr.daaExpiry!.isAfter(now);
      final mtoeOk = GradeService.mtoeAcked(instr, amend);
      final go = _gradeService.isGo(instr, now: now);
      // "In scadenza": oggi GO ma NO-GO tra expiringSoonDays giorni.
      final ev = _gradeService.currencyEvents(instr.id);
      final expiring = go &&
          !goOn(
            DateTime(now.year, now.month, now.day + expiringSoonDays),
            teach: ev.teach,
            prof: ev.prof,
            user: instr,
            lastOjt: _gradeService.lastOjtDate(instr.id),
          );
      final bucket = priorityBucket(
        go: go,
        lossValidated: instr.currencyLostAt != null,
        expiringSoon: expiring,
      );
      return CurrencyRowData(
        instr: instr,
        teachH: teachH,
        profH: profH,
        goT: goT,
        goP: goP,
        goDaa: goDaa,
        mtoeAcked: mtoeOk,
        go: go,
        expiringSoon: expiring,
        lossPending: pendingLossIds.contains(instr.id),
        bucket: bucket,
        amendmentNumber: amendNum,
      );
    }).toList();

    final goCount = rows.where((r) => r.go).length;
    final noGoCount = rows.length - goCount;
    final expiringCount = rows.where((r) => r.expiringSoon).length;
    final ojtCount = rows.where((r) => r.instr.goOverride).length;
    final daaExpiredCount = rows.where((r) => r.go && !r.goDaa).length;
    final activeCount = rows.where((r) => r.instr.isActive).length;
    final attentionAllCount = rows.where((r) => r.needsAttention).length;
    final goPct = rows.isEmpty ? 0 : (goCount / rows.length * 100).round();

    final q = _search.trim().toLowerCase();
    bool matchesSearch(CurrencyRowData r) {
      if (q.isEmpty) return true;
      final u = r.instr;
      return '${u.cognome} ${u.nome} ${u.mamlNumber ?? ''} ${u.username ?? ''}'
          .toLowerCase()
          .contains(q);
    }

    final searched = rows.where(matchesSearch).toList();
    final filtered = searched.where((r) => switch (_filter) {
      _CurrencyFilter.all => true,
      _CurrencyFilter.go => r.go,
      _CurrencyFilter.noGo => !r.go,
      _CurrencyFilter.expiring => r.expiringSoon,
      _CurrencyFilter.ojt => r.instr.goOverride,
      _CurrencyFilter.daaM10 => r.go && !r.goDaa,
      _CurrencyFilter.attention => r.needsAttention,
    }).toList();

    filtered.sort((a, b) => switch (_sortMode) {
      _SortMode.priority => a.bucket != b.bucket
          ? a.bucket.compareTo(b.bucket)
          : a.instr.cognome.compareTo(b.instr.cognome),
      _SortMode.name => a.instr.cognome.compareTo(b.instr.cognome),
      _SortMode.goFirst => b.go
          ? 1
          : (a.go ? -1 : a.instr.cognome.compareTo(b.instr.cognome)),
      _SortMode.noGoFirst => a.go
          ? 1
          : (b.go ? -1 : a.instr.cognome.compareTo(b.instr.cognome)),
      _SortMode.teachH => b.teachH.compareTo(a.teachH),
      _SortMode.profH => b.profH.compareTo(a.profH),
    });

    final attentionGroups = groupAttentionRows(searched);
    final attentionShownCount =
        attentionGroups.fold<int>(0, (s, g) => s + g.items.length);
    final attentionBadgeTotal = pendingTotal + attentionShownCount;
    final hasActiveFilters = _filter != _CurrencyFilter.all || q.isNotEmpty;

    final pendingSub = pendingTotal == 0
        ? 'Tutto in ordine'
        : [
            if (pendingUpdates.isNotEmpty) '${pendingUpdates.length} agg.',
            if (pendingMamlCount > 0) '$pendingMamlCount MAML',
          ].join(' · ');

    return LayoutBuilder(builder: (context, box) {
      final wideDesktop = box.maxWidth >= 1080;
      final wideKpi = box.maxWidth >= 780;

      void focusAttention() {
        setState(() {
          if (wideDesktop) {
            _showAttentionPanel = true;
          } else {
            _narrowAttentionTab = true;
          }
        });
      }

      final kpiCards = [
        CurrencyKpiCard(
          title: 'Da validare',
          subtitle: pendingSub,
          value: '$pendingTotal',
          icon: Icons.pending_actions,
          accent: pendingTotal > 0 ? kWarning : kTextDim,
          selected: (!wideDesktop && _narrowAttentionTab) ||
              (wideDesktop && _showAttentionPanel && pendingTotal > 0),
          onTap: focusAttention,
        ),
        CurrencyKpiCard(
          title: 'Attenzione',
          subtitle: '$noGoCount NO-GO · $expiringCount in scad.',
          value: '$attentionAllCount',
          icon: Icons.warning_amber_rounded,
          accent: noGoCount > 0
              ? kError
              : (expiringCount > 0 || daaExpiredCount > 0 ? kWarning : kAccent),
          selected: _filter == _CurrencyFilter.attention,
          onTap: () => setState(() {
            _filter = _filter == _CurrencyFilter.attention
                ? _CurrencyFilter.all
                : _CurrencyFilter.attention;
            if (wideDesktop) {
              _showAttentionPanel = true;
            } else {
              _narrowAttentionTab = _filter == _CurrencyFilter.attention;
            }
          }),
        ),
        CurrencyKpiCard(
          title: 'GO operativi',
          subtitle: ojtCount > 0 ? '$goPct% · $ojtCount aff.' : '$goPct% del totale',
          value: '$goCount',
          icon: Icons.check_circle_outline,
          accent: kAccent,
          selected: _filter == _CurrencyFilter.go,
          onTap: () => setState(() {
            _filter = _filter == _CurrencyFilter.go
                ? _CurrencyFilter.all
                : _CurrencyFilter.go;
            _narrowAttentionTab = false;
          }),
        ),
        CurrencyKpiCard(
          title: 'Istruttori',
          subtitle: '$activeCount attivi',
          value: '${rows.length}',
          icon: Icons.groups_outlined,
          accent: kPrimary,
          selected: _filter == _CurrencyFilter.all && q.isEmpty,
          onTap: () => setState(() {
            _filter = _CurrencyFilter.all;
            _search = '';
            _searchCtrl.clear();
            _narrowAttentionTab = false;
          }),
        ),
      ];

      Widget kpiRow(List<Widget> cards) => IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < cards.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(child: cards[i]),
                ],
              ],
            ),
          );

      final theoryH = _gridView ? const <String, int>{} : _confirmedHoursMap(true);
      final practiceH = _gridView ? const <String, int>{} : _confirmedHoursMap(false);

      final leftPanel = _buildInstructorsPanel(
        filtered: filtered,
        total: rows.length,
        hasActiveFilters: hasActiveFilters,
        wideDesktop: wideDesktop,
        attentionBadgeTotal: attentionBadgeTotal,
        theoryH: theoryH,
        practiceH: practiceH,
        amend: amend,
      );

      final rightPanel = _buildAttentionSidePanel(
        groups: attentionGroups,
        pendingTotal: pendingTotal,
        attentionCount: attentionShownCount,
        noGoCount: searched.where((r) => !r.go).length,
        expiringCount: searched.where((r) => r.expiringSoon).length,
        collapsible: wideDesktop,
      );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Testata pagina ───────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 10),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'Stati di servizio',
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Tooltip(
                      message:
                          'GO se: ≥6 h insegnamento (ultimi 365 gg) e ≥35 h '
                          'aggiornamento professionale (ultimi 2 anni), più presa '
                          'visione dell\'ultimo emendamento MTOE.\n'
                          'L\'affiancamento copre 1 anno per le 6 h e 2 anni per '
                          'le 35 h. DAAA incide solo sul Modulo 10.',
                      child: Icon(Icons.info_outline, size: 17, color: kTextDim),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _publishAmendment,
                      icon: const Icon(Icons.menu_book, size: 15),
                      label: const Text('Emendamento MTOE',
                          style: TextStyle(fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kText,
                        side: const BorderSide(color: kBorder),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: _addGroupUpdate,
                      icon: const Icon(Icons.groups, size: 15),
                      label: const Text('Aggiornamento di gruppo',
                          style: TextStyle(fontSize: 12)),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Ricarica',
                      icon: const Icon(Icons.refresh, color: kTextDim),
                      onPressed: _reload,
                    ),
                  ],
                ),
              ],
            ),
          ),

          // ── Striscia KPI cliccabili (modello AVES Tecnici) ──────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
            child: wideKpi
                ? kpiRow(kpiCards)
                : Column(
                    children: [
                      kpiRow(kpiCards.sublist(0, 2)),
                      const SizedBox(height: 8),
                      kpiRow(kpiCards.sublist(2)),
                    ],
                  ),
          ),

          // ── Barra ricerca e filtri rapidi ────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: wideDesktop ? 250 : 220,
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _search = v),
                    style: const TextStyle(color: kText, fontSize: 12),
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      hintText: 'Cerca cognome, nome o MAML…',
                      prefixIcon:
                          const Icon(Icons.search, size: 17, color: kTextDim),
                      prefixIconConstraints:
                          const BoxConstraints(minWidth: 34, minHeight: 34),
                      suffixIcon: _search.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear,
                                  size: 15, color: kTextDim),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _search = '');
                              },
                            ),
                    ),
                  ),
                ),
                CurrencyFilterPill(
                  label: 'Tutti (${rows.length})',
                  selected: _filter == _CurrencyFilter.all,
                  color: kPrimary,
                  onTap: () => setState(() => _filter = _CurrencyFilter.all),
                ),
                CurrencyFilterPill(
                  label: 'NO-GO ($noGoCount)',
                  selected: _filter == _CurrencyFilter.noGo,
                  color: kError,
                  onTap: () => setState(() {
                    _filter = _filter == _CurrencyFilter.noGo
                        ? _CurrencyFilter.all
                        : _CurrencyFilter.noGo;
                  }),
                ),
                CurrencyFilterPill(
                  label: 'In scadenza ($expiringCount)',
                  selected: _filter == _CurrencyFilter.expiring,
                  color: kWarning,
                  onTap: () => setState(() {
                    _filter = _filter == _CurrencyFilter.expiring
                        ? _CurrencyFilter.all
                        : _CurrencyFilter.expiring;
                  }),
                ),
                CurrencyFilterPill(
                  label: 'GO ($goCount)',
                  selected: _filter == _CurrencyFilter.go,
                  color: kAccent,
                  onTap: () => setState(() {
                    _filter = _filter == _CurrencyFilter.go
                        ? _CurrencyFilter.all
                        : _CurrencyFilter.go;
                  }),
                ),
                if (ojtCount > 0)
                  CurrencyFilterPill(
                    label: 'Affiancamento ($ojtCount)',
                    selected: _filter == _CurrencyFilter.ojt,
                    color: kPrimary,
                    onTap: () => setState(() {
                      _filter = _filter == _CurrencyFilter.ojt
                          ? _CurrencyFilter.all
                          : _CurrencyFilter.ojt;
                    }),
                  ),
                if (daaExpiredCount > 0)
                  CurrencyFilterPill(
                    label: 'DAAA M10 ($daaExpiredCount)',
                    selected: _filter == _CurrencyFilter.daaM10,
                    color: kWarning,
                    onTap: () => setState(() {
                      _filter = _filter == _CurrencyFilter.daaM10
                          ? _CurrencyFilter.all
                          : _CurrencyFilter.daaM10;
                    }),
                  ),
              ],
            ),
          ),

          // ── Selettore pannelli su finestre strette (< 1080 px) ───────────
          if (!wideDesktop)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
              child: Row(
                children: [
                  Expanded(
                    child: _narrowSwitchPill(
                      label: 'Istruttori (${filtered.length})',
                      icon: _gridView ? Icons.grid_view : Icons.view_list,
                      selected: !_narrowAttentionTab,
                      color: kPrimary,
                      onTap: () => setState(() => _narrowAttentionTab = false),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _narrowSwitchPill(
                      label: 'Attenzione ($attentionBadgeTotal)',
                      icon: Icons.warning_amber_rounded,
                      selected: _narrowAttentionTab,
                      color: attentionBadgeTotal > 0 ? kError : kAccent,
                      onTap: () => setState(() => _narrowAttentionTab = true),
                    ),
                  ),
                ],
              ),
            ),

          // ── Area principale: due pannelli affiancati su desktop ──────────
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: wideDesktop
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: leftPanel),
                        if (_showAttentionPanel) ...[
                          const SizedBox(width: 14),
                          SizedBox(
                            width: (box.maxWidth * 0.36).clamp(360.0, 440.0),
                            child: rightPanel,
                          ),
                        ],
                      ],
                    )
                  : (_narrowAttentionTab ? rightPanel : leftPanel),
            ),
          ),
        ],
      );
    });
  }

  Widget _narrowSwitchPill({
    required String label,
    required IconData icon,
    required bool selected,
    required Color color,
    required VoidCallback onTap,
  }) =>
      Material(
        color: selected ? color.withValues(alpha: 0.2) : kSurface,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected ? color : kBorder,
                width: selected ? 1.4 : 1.0,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 15, color: selected ? color : kTextDim),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? Colors.white : kTextDim,
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  /// Pannello sinistro: griglia ad alto contrasto o elenco compatto istruttori.
  Widget _buildInstructorsPanel({
    required List<CurrencyRowData> filtered,
    required int total,
    required bool hasActiveFilters,
    required bool wideDesktop,
    required int attentionBadgeTotal,
    required Map<String, int> theoryH,
    required Map<String, int> practiceH,
    required Map<String, dynamic>? amend,
  }) {
    final filterTitle = switch (_filter) {
      _CurrencyFilter.all => 'Istruttori (${filtered.length})',
      _CurrencyFilter.go => 'Istruttori GO (${filtered.length})',
      _CurrencyFilter.noGo => 'Istruttori NO-GO (${filtered.length})',
      _CurrencyFilter.expiring => 'In scadenza entro $expiringSoonDays gg (${filtered.length})',
      _CurrencyFilter.ojt => 'In affiancamento (${filtered.length})',
      _CurrencyFilter.daaM10 => 'DAAA Modulo 10 scaduto (${filtered.length})',
      _CurrencyFilter.attention => 'Richiedono attenzione (${filtered.length})',
    };

    return Container(
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        filterTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kText,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 10,
                        runSpacing: 2,
                        children: [
                          _legendDot(const Color(0xFF27AE60), 'GO'),
                          _legendDot(const Color(0xFFE68A1E), 'In scadenza'),
                          _legendDot(const Color(0xFFDF4040), 'NO-GO'),
                          _legendDot(kLossMuted, 'Persa validata'),
                        ],
                      ),
                    ],
                  ),
                ),
                if (hasActiveFilters)
                  TextButton(
                    onPressed: () => setState(() {
                      _filter = _CurrencyFilter.all;
                      _search = '';
                      _searchCtrl.clear();
                    }),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text('Azzera', style: TextStyle(fontSize: 11)),
                  ),
                IconButton(
                  icon: Icon(
                    _gridView ? Icons.view_list : Icons.grid_view,
                    color: kTextDim,
                    size: 19,
                  ),
                  visualDensity: VisualDensity.compact,
                  tooltip: _gridView ? 'Vista elenco' : 'Vista a quadrati',
                  onPressed: () => setState(() => _gridView = !_gridView),
                ),
                PopupMenuButton<_SortMode>(
                  color: kCard,
                  tooltip: 'Ordina',
                  icon: const Icon(Icons.sort, color: kTextDim, size: 19),
                  onSelected: (m) => setState(() => _sortMode = m),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: _SortMode.priority,
                      child: Text('Priorità', style: TextStyle(color: kText)),
                    ),
                    PopupMenuItem(
                      value: _SortMode.name,
                      child: Text('A–Z', style: TextStyle(color: kText)),
                    ),
                    PopupMenuItem(
                      value: _SortMode.goFirst,
                      child: Text('GO prima', style: TextStyle(color: kText)),
                    ),
                    PopupMenuItem(
                      value: _SortMode.noGoFirst,
                      child: Text('NO-GO prima', style: TextStyle(color: kText)),
                    ),
                    PopupMenuItem(
                      value: _SortMode.teachH,
                      child: Text('Ore lezione ↓', style: TextStyle(color: kText)),
                    ),
                    PopupMenuItem(
                      value: _SortMode.profH,
                      child: Text('Ore aggiorn. ↓', style: TextStyle(color: kText)),
                    ),
                  ],
                ),
                if (wideDesktop && !_showAttentionPanel) ...[
                  const SizedBox(width: 4),
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _showAttentionPanel = true),
                    icon: Icon(
                      Icons.warning_amber_rounded,
                      size: 15,
                      color: attentionBadgeTotal > 0 ? kError : kAccent,
                    ),
                    label: Text(
                      'Attenzione ($attentionBadgeTotal)',
                      style: const TextStyle(fontSize: 11),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kText,
                      side: BorderSide(
                        color: attentionBadgeTotal > 0
                            ? kError.withValues(alpha: 0.6)
                            : kBorder,
                      ),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1, color: kBorder),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        total == 0
                            ? 'Nessun istruttore presente'
                            : 'Nessun istruttore corrisponde ai filtri selezionati',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: kTextDim, fontSize: 13),
                      ),
                    ),
                  )
                : _gridView
                    ? GridView.builder(
                        padding: const EdgeInsets.all(12),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 126,
                          childAspectRatio: 0.94,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                        itemCount: filtered.length,
                        itemBuilder: (_, i) => CurrencyStatusGridTile(
                          row: filtered[i],
                          onTap: () => _showDetail(filtered[i].instr),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: filtered.length,
                        itemBuilder: (_, i) => _instructorListRow(
                          filtered[i],
                          theoryH: theoryH,
                          practiceH: practiceH,
                          amend: amend,
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  /// Pannello destro: code di validazione + NO-GO e in scadenza raggruppati per motivo.
  Widget _buildAttentionSidePanel({
    required List<AttentionGroup> groups,
    required int pendingTotal,
    required int attentionCount,
    required int noGoCount,
    required int expiringCount,
    required bool collapsible,
  }) {
    final totalBadge = pendingTotal + attentionCount;
    final hasUrgent = groups.any((g) => g.severity < 2);
    final headerColor =
        noGoCount > 0 || pendingTotal > 0 ? kError : (expiringCount > 0 ? kWarning : kAccent);

    return Container(
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: totalBadge > 0
              ? headerColor.withValues(alpha: 0.4)
              : kBorder,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: headerColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    totalBadge > 0
                        ? Icons.warning_amber_rounded
                        : Icons.verified_outlined,
                    size: 17,
                    color: headerColor,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Flexible(
                            child: Text(
                              'Richiedono attenzione',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: kText,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 1),
                            decoration: BoxDecoration(
                              color: headerColor,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '$totalBadge',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        totalBadge == 0
                            ? 'Nessuna validazione pendente · tutti GO'
                            : 'Raggruppati per motivo · più numerosi prima',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kTextDim, fontSize: 10.5),
                      ),
                    ],
                  ),
                ),
                if (collapsible)
                  IconButton(
                    icon: const Icon(Icons.chevron_right,
                        color: kTextDim, size: 19),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Nascondi pannello attenzione',
                    onPressed: () =>
                        setState(() => _showAttentionPanel = false),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: kBorder),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(10),
              children: [
                _PendingUpdatesSection(
                  gradeService: _gradeService,
                  notifService: _notifService,
                  userService: _userService,
                  onChanged: _load,
                ),
                _PendingMamlSection(
                  userService: _userService,
                  adminId: ref.read(authProvider).currentUser?.id ?? '',
                ),
                if (groups.isEmpty && pendingTotal == 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.verified_outlined,
                          size: 36,
                          color: kAccent.withValues(alpha: 0.75),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Tutti gli istruttori sono operativi',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: kText,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Nessuna scadenza imminente e nessuna validazione in attesa.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: kTextDim, fontSize: 11.5),
                        ),
                      ],
                    ),
                  )
                else ...[
                  for (var i = 0; i < groups.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    CurrencyAttentionGroupCard(
                      key: ValueKey('att_${groups[i].key}'),
                      group: groups[i],
                      onSelect: _showDetail,
                      // Gruppi urgenti e in scadenza sempre aperti; perdite già
                      // validate collassate se ci sono priorità più alte sopra.
                      initiallyExpanded: groups[i].severity < 2 || !hasUrgent,
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _instructorListRow(
    CurrencyRowData r, {
    required Map<String, int> theoryH,
    required Map<String, int> practiceH,
    required Map<String, dynamic>? amend,
  }) {
    final instr = r.instr;
    final teachH = r.teachH;
    final profH = r.profH;
    final goT = r.goT;
    final goP = r.goP;
    final go = r.go;
    final goDaa = r.goDaa;

    return Card(
      color: kCard,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: (go ? kAccent : kError).withValues(alpha: 0.25),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _showDetail(instr),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              _goBadge(go),
              const SizedBox(width: 10),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      instr.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (instr.goOverride)
                      Text(
                        AppUser.ojtKindLabel(instr.ojtKind) ??
                            'GO (affiancamento)',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kWarning, fontSize: 10),
                      )
                    else if (instr.currencyLostAt != null)
                      Text(
                        'Currency persa ${DateFormat('dd/MM/yy').format(instr.currencyLostAt!)}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kError, fontSize: 10),
                      ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        _chip('T: ${theoryH[instr.id] ?? 0}h', kPrimary),
                        _chip('P: ${practiceH[instr.id] ?? 0}h', kAccent),
                        if (instr.daaExpiry != null)
                          _chip(
                            'DAAA ${DateFormat('MM/yy').format(instr.daaExpiry!)}',
                            goDaa ? kAccent : kError,
                          ),
                        if (!r.mtoeAcked && amend != null)
                          _chip('Emendamento ${amend['n']} da vedere', kMtoePurple),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _miniStat(
                'Lez. 365gg',
                goT && teachH < 6 ? 'AFF.' : '${teachH.toStringAsFixed(0)}/6h',
                goT,
              ),
              const SizedBox(width: 12),
              _miniStat(
                'Agg. 2 anni',
                goP && profH < 35 ? 'AFF.' : '${profH.toStringAsFixed(0)}/35h',
                goP,
              ),
              const SizedBox(width: 6),
              MamlButton(
                userId: instr.id,
                name: instr.fullName,
                canPrint: true,
              ),
              IconButton(
                icon: const Icon(Icons.add_circle_outline,
                    color: kPrimary, size: 19),
                visualDensity: VisualDensity.compact,
                tooltip: 'Aggiungi ore',
                onPressed: () => _addUpdate(instr),
              ),
              const Icon(Icons.chevron_right, color: kTextDim, size: 18),
            ],
          ),
        ),
      ),
    );
  }

  Widget _legendDot(Color c, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration:
                BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: kTextDim, fontSize: 10),
            ),
          ),
        ],
      );

  Widget _miniStat(String label, String val, bool ok) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(color: kTextDim, fontSize: 10)),
          Text(
            val,
            style: TextStyle(
              color: ok ? kAccent : kError,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      );
}

enum _CurrencyFilter { all, noGo, expiring, go, ojt, daaM10, attention }

enum _SortMode { priority, name, goFirst, noGoFirst, teachH, profH }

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

  Widget _pendingRow(InstructorUpdate u, bool locked) {
    final instr = userService.findById(u.instructorId);
    final subtitle = u.isCurrencyLoss
        ? 'Perdita currency · ${DateFormat('dd/MM/yyyy').format(u.date)}'
        : '${u.description} · ${u.hours.toStringAsFixed(0)}h · ${DateFormat('dd/MM/yyyy').format(u.date)}';

    final actions = _busyId == u.id
        ? const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: SizedBox(
              width: 15,
              height: 15,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        : Wrap(
            spacing: 4,
            children: [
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
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                ),
                child: Text(
                  u.isCurrencyLoss ? 'Valida' : 'Approva',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                ),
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
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                ),
                child: const Text('Rifiuta', style: TextStyle(fontSize: 11)),
              ),
            ],
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 7, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                u.isCurrencyLoss ? Icons.gavel_outlined : Icons.update,
                color: u.isCurrencyLoss ? kError : kWarning,
                size: 15,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  instr?.fullName ?? u.instructorId,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: kText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 23, top: 2),
            child: Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: kTextDim, fontSize: 10.5),
            ),
          ),
          Align(alignment: Alignment.centerRight, child: actions),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pending = gradeService.getPendingUpdates();
    if (pending.isEmpty) return const SizedBox.shrink();
    final locked = _busyId != null || _cooldown;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: kWarning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kWarning.withValues(alpha: 0.4)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            color: kWarning.withValues(alpha: 0.14),
            child: Row(
              children: [
                const Icon(Icons.pending_actions, color: kWarning, size: 15),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Aggiornamenti da validare',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kText,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: kWarning,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${pending.length}',
                    style: const TextStyle(
                      color: Colors.black,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: kBorder, height: 1),
          for (var i = 0; i < pending.length; i++) ...[
            if (i > 0) Divider(height: 1, color: kBorder.withValues(alpha: 0.55)),
            _pendingRow(pending[i], locked),
          ],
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
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: kWarning.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kWarning.withValues(alpha: 0.4)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              color: kWarning.withValues(alpha: 0.14),
              child: Row(children: [
                const Icon(Icons.badge_outlined, color: kWarning, size: 15),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Scansioni MAML da verificare',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kText,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: kWarning,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${pending.length}',
                    style: const TextStyle(
                      color: Colors.black,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ]),
            ),
            const Divider(color: kBorder, height: 1),
            for (var i = 0; i < pending.length; i++) ...[
              if (i > 0)
                Divider(height: 1, color: kBorder.withValues(alpha: 0.55)),
              Builder(builder: (context) {
                final rec = pending[i];
                final uid = rec['id'] as String;
                final file = rec['pending'] as Map;
                final name = widget.userService.findById(uid)?.fullName ?? uid;
                final at = DateTime.tryParse(file['at'] as String? ?? '');
                final busy = _busyId != null;

                final buttons = Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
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
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                      ),
                      child: const Text('Visualizza',
                          style: TextStyle(fontSize: 11)),
                    ),
                    if (_busyId == uid)
                      const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                        child: SizedBox(
                          width: 15,
                          height: 15,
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
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                        ),
                        child: const Text('Approva',
                            style: TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w600)),
                      ),
                      TextButton(
                        onPressed: busy ? null : () => _reject(uid),
                        style: TextButton.styleFrom(
                          foregroundColor: kError,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                        ),
                        child: const Text('Rifiuta',
                            style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ],
                );

                return Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 8, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.badge_outlined,
                              color: kWarning, size: 15),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: kText,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (at != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 23, top: 2),
                          child: Text(
                            'Caricata il ${DateFormat('dd/MM/yyyy').format(at)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: kTextDim, fontSize: 10.5),
                          ),
                        ),
                      Align(alignment: Alignment.centerRight, child: buttons),
                    ],
                  ),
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
