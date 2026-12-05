import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:intl/intl.dart' show DateFormat;

import '../../models/lab_models.dart';
import '../../models/reference_models.dart';
import '../../services/lab_service.dart';
import '../../theme.dart';
import '../../utils/snackbar.dart';

/// Etichetta sopra i campi di input (mai InputDecoration.labelText).
Widget labFieldLabel(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: const TextStyle(
          color: kTextDim,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
    );

Widget labStatusBadge(LabPlan? plan) {
  final (label, color) = plan == null
      ? ('Nessun piano', kTextDim)
      : plan.bozza
          ? ('Bozza', kWarning)
          : ('Approvato', kAccent);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: color.withValues(alpha: 0.45)),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
    ),
  );
}

Widget labCategoryBadge(LabCategory cat) {
  final color = switch (cat) {
    LabCategory.attrezzo => kPrimary,
    LabCategory.strumento => const Color(0xFF06B6D4),
    LabCategory.componente => const Color(0xFFA855F7),
    LabCategory.consumabile => kWarning,
  };
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: color.withValues(alpha: 0.4)),
    ),
    child: Text(
      cat.label,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600),
    ),
  );
}

String fmtLabAggDate(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : DateFormat('dd/MM/yyyy').format(d);
}

double? parseLabDecimal(String raw) {
  final t = raw.trim().replaceAll(',', '.');
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

/// Dialog aggiungi/modifica dotazione di laboratorio.
Future<LabItem?> showLabItemDialog(
  BuildContext context, {
  LabItem? existing,
}) async {
  final isNew = existing == null;
  final nomeCtrl = TextEditingController(text: existing?.nome ?? '');
  final unitaCtrl = TextEditingController(text: existing?.unita ?? 'pz');
  final giacCtrl = TextEditingController(
    text: existing == null ? '0' : fmtLabNum(existing.giacenza),
  );
  final ubicCtrl = TextEditingController(text: existing?.ubicazione ?? '');
  final noteCtrl = TextEditingController(text: existing?.note ?? '');
  var cat = existing?.categoria ?? LabCategory.attrezzo;
  var saving = false;
  String? error;

  final result = await showDialog<LabItem>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) => AlertDialog(
        backgroundColor: kCard,
        title: Text(
          isNew ? 'Nuova dotazione' : 'Modifica dotazione',
          style: const TextStyle(color: kText),
        ),
        content: SizedBox(
          width: wideDialogW(ctx, 520),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                labFieldLabel('Nome *'),
                TextField(
                  controller: nomeCtrl,
                  enabled: !saving,
                  style: const TextStyle(color: kText, fontSize: 13),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'es. Chiave dinamometrica 5-25 Nm',
                  ),
                ),
                const SizedBox(height: 12),
                labFieldLabel('Categoria'),
                DropdownButtonFormField<LabCategory>(
                  initialValue: cat,
                  dropdownColor: kSurface,
                  style: const TextStyle(color: kText, fontSize: 13),
                  decoration: const InputDecoration(isDense: true),
                  items: [
                    for (final c in LabCategory.values)
                      DropdownMenuItem(
                        value: c,
                        child: Text(
                          switch (c) {
                            LabCategory.attrezzo => 'Attrezzo (riusabile)',
                            LabCategory.strumento =>
                              'Strumento di misura (riusabile)',
                            LabCategory.componente =>
                              'Componente / mockup / simulacro (riusabile)',
                            LabCategory.consumabile =>
                              'Consumabile (si consuma a ogni task)',
                          },
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: saving
                      ? null
                      : (v) {
                          if (v != null) setDlg(() => cat = v);
                        },
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          labFieldLabel('Unità di misura *'),
                          TextField(
                            controller: unitaCtrl,
                            enabled: !saving,
                            style: const TextStyle(color: kText, fontSize: 13),
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText: 'pz, m, g, conf...',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          labFieldLabel('Giacenza'),
                          TextField(
                            controller: giacCtrl,
                            enabled: !saving,
                            keyboardType:
                                const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                            ],
                            style: const TextStyle(color: kText, fontSize: 13),
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText: '0',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final u in const ['pz', 'm', 'g', 'kg', 'ml', 'conf'])
                      ActionChip(
                        label: Text(u, style: const TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                        onPressed: saving ? null : () => setDlg(() => unitaCtrl.text = u),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                labFieldLabel('Ubicazione'),
                TextField(
                  controller: ubicCtrl,
                  enabled: !saving,
                  style: const TextStyle(color: kText, fontSize: 13),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'es. Lab. meccanico, armadio 3',
                  ),
                ),
                const SizedBox(height: 12),
                labFieldLabel('Note'),
                TextField(
                  controller: noteCtrl,
                  enabled: !saving,
                  minLines: 2,
                  maxLines: 4,
                  style: const TextStyle(color: kText, fontSize: 13),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Taratura, specifica, codice, note...',
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(error!, style: const TextStyle(color: kError, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(ctx),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    final nome = nomeCtrl.text.trim();
                    final unita = unitaCtrl.text.trim();
                    final giac = parseLabDecimal(giacCtrl.text);
                    if (nome.isEmpty) {
                      setDlg(() => error = 'Inserisci il nome della dotazione.');
                      return;
                    }
                    if (unita.isEmpty) {
                      setDlg(() => error = "Inserisci l'unità di misura.");
                      return;
                    }
                    if (giac == null || giac < 0) {
                      setDlg(() => error = 'Inserisci una giacenza valida (>= 0).');
                      return;
                    }
                    setDlg(() {
                      saving = true;
                      error = null;
                    });
                    try {
                      final saved = await LabService().saveItem(
                        LabItem(
                          id: existing?.id ?? '',
                          nome: nome,
                          categoria: cat,
                          unita: unita,
                          giacenza: giac,
                          ubicazione: ubicCtrl.text.trim(),
                          note: noteCtrl.text.trim(),
                        ),
                      );
                      if (ctx.mounted) Navigator.pop(ctx, saved);
                    } catch (e) {
                      showAppError('Salvataggio dotazione non riuscito: $e');
                      if (ctx.mounted) {
                        setDlg(() {
                          saving = false;
                          error = 'Salvataggio non riuscito. Riprova.';
                        });
                      }
                    }
                  },
            child: Text(saving ? 'Salvataggio…' : 'Salva'),
          ),
        ],
      ),
    ),
  );

  nomeCtrl.dispose();
  unitaCtrl.dispose();
  giacCtrl.dispose();
  ubicCtrl.dispose();
  noteCtrl.dispose();
  return result;
}

/// Dialog di ricerca e selezione di una dotazione (con creazione al volo).
Future<LabItem?> showPickLabItemDialog(
  BuildContext context, {
  Set<String> alreadySelectedIds = const {},
}) async {
  final searchCtrl = TextEditingController();
  LabCategory? catFilter;
  var items = LabService().getItems();

  final picked = await showDialog<LabItem>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        final q = searchCtrl.text.trim().toLowerCase();
        final filtered = [
          for (final it in items)
            if ((catFilter == null || it.categoria == catFilter) &&
                (q.isEmpty ||
                    it.nome.toLowerCase().contains(q) ||
                    it.ubicazione.toLowerCase().contains(q) ||
                    it.note.toLowerCase().contains(q)))
              it,
        ];
        return AlertDialog(
          backgroundColor: kCard,
          title: Row(
            children: [
              const Expanded(
                child: Text(
                  'Scegli dalle dotazioni',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: kText),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final created = await showLabItemDialog(ctx);
                  if (created != null && ctx.mounted) {
                    Navigator.pop(ctx, created);
                  }
                },
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Nuovo item'),
              ),
            ],
          ),
          content: SizedBox(
            width: wideDialogW(ctx, 620),
            height: 440,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                labFieldLabel('Cerca dotazione'),
                TextField(
                  controller: searchCtrl,
                  onChanged: (_) => setDlg(() {}),
                  style: const TextStyle(color: kText, fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Nome, ubicazione o note…',
                    prefixIcon: const Icon(Icons.search, size: 18),
                    suffixIcon: searchCtrl.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Cancella',
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => setDlg(searchCtrl.clear),
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('Tutte'),
                      selected: catFilter == null,
                      onSelected: (_) => setDlg(() => catFilter = null),
                    ),
                    for (final c in LabCategory.values)
                      ChoiceChip(
                        label: Text(c.pluralLabel),
                        selected: catFilter == c,
                        onSelected: (_) => setDlg(() => catFilter = c),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Text(
                            items.isEmpty
                                ? 'Nessuna dotazione inserita. Usa "Nuovo item" per crearne una.'
                                : 'Nessuna dotazione trovata',
                            style: const TextStyle(color: kTextDim),
                          ),
                        )
                      : ListView.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1, color: kBorder),
                          itemBuilder: (_, i) {
                            final it = filtered[i];
                            final usedHere = alreadySelectedIds.contains(it.id);
                            return ListTile(
                              dense: true,
                              onTap: () => Navigator.pop(ctx, it),
                              title: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      it.nome,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: kText,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  labCategoryBadge(it.categoria),
                                ],
                              ),
                              subtitle: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      [
                                        'Giacenza: ${fmtLabNum(it.giacenza)} ${it.unita}',
                                        if (it.ubicazione.isNotEmpty)
                                          it.ubicazione,
                                        if (usedHere) 'già presente nel piano',
                                      ].join(' · '),
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: kTextDim,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              trailing: const Icon(
                                Icons.add_circle_outline,
                                color: kPrimary,
                                size: 20,
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Chiudi'),
            ),
          ],
        );
      },
    ),
  );

  searchCtrl.dispose();
  return picked;
}

/// Dialog "Copia da altro task": sceglie un piano già esistente da cui copiare.
Future<({LabTaskRef ref, LabPlan plan})?> showCopyLabPlanDialog(
  BuildContext context, {
  required int targetTaskId,
  String? preferredCourseTypeId,
}) async {
  final all = LabService()
      .allPlannedTasks()
      .where((e) => e.ref.task.id != targetTaskId)
      .toList()
    ..sort((a, b) {
      final ap = a.ref.courseType?.id == preferredCourseTypeId ? 0 : 1;
      final bp = b.ref.courseType?.id == preferredCourseTypeId ? 0 : 1;
      if (ap != bp) return ap.compareTo(bp);
      final ct = (a.ref.courseType?.code ?? '').compareTo(b.ref.courseType?.code ?? '');
      if (ct != 0) return ct;
      return a.ref.task.programTaskId.compareTo(b.ref.task.programTaskId);
    });

  final searchCtrl = TextEditingController();
  final picked = await showDialog<({LabTaskRef ref, LabPlan plan})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        final q = searchCtrl.text.trim().toLowerCase();
        final filtered = [
          for (final e in all)
            if (q.isEmpty ||
                '${e.ref.task.programTaskId}'.contains(q) ||
                e.ref.task.name.toLowerCase().contains(q) ||
                e.ref.submodule.code.toLowerCase().contains(q) ||
                (e.ref.courseType?.code ?? '').toLowerCase().contains(q))
              e,
        ];
        return AlertDialog(
          backgroundColor: kCard,
          title: const Text(
            'Copia piano da altro task',
            style: TextStyle(color: kText),
          ),
          content: SizedBox(
            width: wideDialogW(ctx, 640),
            height: 440,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                labFieldLabel('Cerca task di origine'),
                TextField(
                  controller: searchCtrl,
                  onChanged: (_) => setDlg(() {}),
                  style: const TextStyle(color: kText, fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Numero task, nome, sottomodulo o tipo corso…',
                    prefixIcon: const Icon(Icons.search, size: 18),
                    suffixIcon: searchCtrl.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Cancella',
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => setDlg(searchCtrl.clear),
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: filtered.isEmpty
                      ? const Center(
                          child: Text(
                            'Nessun altro task con piano disponibile',
                            style: TextStyle(color: kTextDim),
                          ),
                        )
                      : ListView.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1, color: kBorder),
                          itemBuilder: (_, i) {
                            final e = filtered[i];
                            final ctCode = e.ref.courseType?.code ?? '';
                            return ListTile(
                              dense: true,
                              onTap: () => Navigator.pop(ctx, e),
                              title: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Task ${e.ref.task.programTaskId}: ${e.ref.task.name}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: kText,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  labStatusBadge(e.plan),
                                ],
                              ),
                              subtitle: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '$ctCode · M${e.ref.module.displayCode} · ${e.ref.submodule.code} · '
                                      '${e.plan.passi.length} passi · ${e.plan.materiali.length} materiali',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: kTextDim,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              trailing: const Icon(
                                Icons.content_copy_outlined,
                                color: kPrimary,
                                size: 18,
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annulla'),
            ),
          ],
        );
      },
    ),
  );
  searchCtrl.dispose();
  return picked;
}

class _MaterialDraft {
  LabItem item;
  final TextEditingController qtaCtrl;
  String per;

  _MaterialDraft({
    required this.item,
    required double qta,
    required this.per,
  }) : qtaCtrl = TextEditingController(text: fmtLabNum(qta));

  void dispose() => qtaCtrl.dispose();
}

/// Dialog editor del piano di laboratorio (solo TM).
Future<LabPlan?> showLabPlanEditorDialog(
  BuildContext context, {
  required LabTaskRef taskRef,
  LabPlan? initialPlan,
  LabPlan? copiedFrom,
}) =>
    showDialog<LabPlan>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _LabPlanEditorDialog(
        taskRef: taskRef,
        initialPlan: initialPlan,
        copiedFrom: copiedFrom,
      ),
    );

class _LabPlanEditorDialog extends StatefulWidget {
  const _LabPlanEditorDialog({
    required this.taskRef,
    this.initialPlan,
    this.copiedFrom,
  });

  final LabTaskRef taskRef;
  final LabPlan? initialPlan;
  final LabPlan? copiedFrom;

  @override
  State<_LabPlanEditorDialog> createState() => _LabPlanEditorDialogState();
}

class _LabPlanEditorDialogState extends State<_LabPlanEditorDialog> {
  late final LabPlan _seed =
      widget.copiedFrom ?? widget.initialPlan ?? const LabPlan();
  late final TextEditingController obiettivoCtrl =
      TextEditingController(text: _seed.obiettivo);
  late final TextEditingController sicurezzaCtrl =
      TextEditingController(text: _seed.sicurezza);
  late final TextEditingController perPostCtrl = TextEditingController(
    text: '${_seed.perPostazione < 1 ? 1 : _seed.perPostazione}',
  );
  late var bozza = widget.copiedFrom != null ? true : _seed.bozza;
  // Chiesto a ogni modifica: si può correggere senza nuova revisione.
  var newRev = true;
  late final TextEditingController revCtrl = TextEditingController(
    text: widget.initialPlan == null ? '0' : '${widget.initialPlan!.rev + 1}',
  );

  late Map<String, LabItem> itemsMap = LabService().getItemsMap();
  late final List<TextEditingController> stepCtrls = [
    for (final s in _seed.passi) TextEditingController(text: s),
  ];
  late final List<_MaterialDraft> matDrafts = [
    for (final m in _seed.materiali)
      _MaterialDraft(
        item: itemsMap[m.item] ??
            LabItem(
              id: m.item,
              nome: 'Articolo non trovato (${m.item})',
              categoria: LabCategory.attrezzo,
            ),
        qta: m.qta,
        per: m.per,
      ),
  ];

  var saving = false;
  String? error;

  @override
  void dispose() {
    obiettivoCtrl.dispose();
    sicurezzaCtrl.dispose();
    perPostCtrl.dispose();
    revCtrl.dispose();
    for (final c in stepCtrls) {
      c.dispose();
    }
    for (final d in matDrafts) {
      d.dispose();
    }
    super.dispose();
  }

  void _applyCopiedPlan(LabPlan p) {
    itemsMap = LabService().getItemsMap();
    obiettivoCtrl.text = p.obiettivo;
    sicurezzaCtrl.text = p.sicurezza;
    perPostCtrl.text = '${p.perPostazione < 1 ? 1 : p.perPostazione}';
    for (final c in stepCtrls) {
      c.dispose();
    }
    stepCtrls
      ..clear()
      ..addAll([for (final s in p.passi) TextEditingController(text: s)]);
    for (final d in matDrafts) {
      d.dispose();
    }
    matDrafts
      ..clear()
      ..addAll([
        for (final m in p.materiali)
          _MaterialDraft(
            item: itemsMap[m.item] ??
                LabItem(
                  id: m.item,
                  nome: 'Articolo non trovato (${m.item})',
                  categoria: LabCategory.attrezzo,
                ),
            qta: m.qta,
            per: m.per,
          ),
      ]);
    setState(() => bozza = true);
  }

  @override
  Widget build(BuildContext context) {
    final taskRef = widget.taskRef;
    final initialPlan = widget.initialPlan;
    final setDlg = setState;
    final ctx = context;
    return AlertDialog(
        backgroundColor: kCard,
        title: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Piano di laboratorio · Task ${taskRef.task.programTaskId}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kText,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'M${taskRef.module.displayCode} · ${taskRef.submodule.code} · ${taskRef.task.name}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kTextDim,
                      fontSize: 12,
                      fontWeight: FontWeight.normal,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: saving
                  ? null
                  : () async {
                      final picked = await showCopyLabPlanDialog(
                        ctx,
                        targetTaskId: taskRef.task.id,
                        preferredCourseTypeId: taskRef.courseType?.id,
                      );
                      if (picked != null && ctx.mounted) {
                        _applyCopiedPlan(picked.plan);
                      }
                    },
              icon: const Icon(Icons.content_copy_outlined, size: 16),
              label: const Text('Copia da altro task'),
            ),
          ],
        ),
        content: SizedBox(
          width: wideDialogW(ctx, 820),
          height: MediaQuery.sizeOf(ctx).height * 0.76,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 220,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          labFieldLabel('Frequentatori per postazione *'),
                          TextField(
                            controller: perPostCtrl,
                            enabled: !saving,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            style: const TextStyle(color: kText, fontSize: 13),
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText: 'es. 2',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          labFieldLabel('Stato del piano'),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: kSurface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: bozza ? kWarning : kAccent,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    bozza
                                        ? 'Bozza (in lavorazione)'
                                        : 'Approvato (definitivo)',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: bozza ? kWarning : kAccent,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Text(
                                  'Bozza',
                                  style: TextStyle(color: kTextDim, fontSize: 12),
                                ),
                                Switch(
                                  value: bozza,
                                  activeTrackColor: kWarning.withValues(alpha: 0.5),
                                  activeThumbColor: kWarning,
                                  onChanged: saving
                                      ? null
                                      : (v) => setDlg(() => bozza = v),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (initialPlan != null) ...[
                      Expanded(
                        child: CheckboxListTile(
                          value: newRev,
                          onChanged: saving
                              ? null
                              : (v) => setDlg(() {
                                    newRev = v ?? true;
                                    revCtrl.text =
                                        '${newRev ? initialPlan.rev + 1 : initialPlan.rev}';
                                  }),
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(
                            'Nuova revisione (attuale rev. ${initialPlan.rev})',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: kText, fontSize: 13),
                          ),
                          subtitle: const Text(
                            'Togli la spunta per non cambiare la revisione; data di oggi se cambia',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: kTextDim, fontSize: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                    ],
                    SizedBox(
                      width: 110,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          labFieldLabel('Revisione'),
                          TextField(
                            controller: revCtrl,
                            enabled: !saving,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            style: const TextStyle(color: kText, fontSize: 13),
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText: '0',
                            ),
                            onChanged: (raw) {
                              if (initialPlan == null) return;
                              final parsed = int.tryParse(raw.trim());
                              if (parsed != null) {
                                setDlg(() => newRev = parsed != initialPlan.rev);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                labFieldLabel('Obiettivo'),
                TextField(
                  controller: obiettivoCtrl,
                  enabled: !saving,
                  minLines: 2,
                  maxLines: 4,
                  style: const TextStyle(color: kText, fontSize: 13),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: "Cosa devono saper fare i frequentatori al termine dell'attività…",
                  ),
                ),
                const SizedBox(height: 12),
                labFieldLabel('Sicurezza (avvertenze, rischi e DPI)'),
                TextField(
                  controller: sicurezzaCtrl,
                  enabled: !saving,
                  minLines: 2,
                  maxLines: 4,
                  style: const TextStyle(color: kText, fontSize: 13),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Precauzioni, DPI obbligatori, tensioni, pressioni…',
                  ),
                ),
                const Divider(color: kBorder, height: 28),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Passi della procedura (${stepCtrls.length})',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kText,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: saving
                          ? null
                          : () => setDlg(
                              () => stepCtrls.add(TextEditingController())),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Aggiungi passo'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (stepCtrls.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Nessun passo inserito. Premi "Aggiungi passo" per iniziare.',
                      style: TextStyle(color: kTextDim, fontSize: 12),
                    ),
                  )
                else
                  for (var i = 0; i < stepCtrls.length; i++)
                    Padding(
                      key: ObjectKey(stepCtrls[i]),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 28,
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: kSurface,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: kBorder),
                            ),
                            child: Text(
                              '${i + 1}',
                              style: const TextStyle(
                                color: kPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: stepCtrls[i],
                              enabled: !saving,
                              minLines: 1,
                              maxLines: 4,
                              style: const TextStyle(color: kText, fontSize: 13),
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: 'Descrivi il passo ${i + 1}…',
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip: 'Sposta su',
                            icon: const Icon(Icons.arrow_upward, size: 18),
                            color: i == 0 ? kBorder : kTextDim,
                            onPressed: saving || i == 0
                                ? null
                                : () => setDlg(() {
                                      final c = stepCtrls.removeAt(i);
                                      stepCtrls.insert(i - 1, c);
                                    }),
                          ),
                          IconButton(
                            tooltip: 'Sposta giù',
                            icon: const Icon(Icons.arrow_downward, size: 18),
                            color:
                                i == stepCtrls.length - 1 ? kBorder : kTextDim,
                            onPressed: saving || i == stepCtrls.length - 1
                                ? null
                                : () => setDlg(() {
                                      final c = stepCtrls.removeAt(i);
                                      stepCtrls.insert(i + 1, c);
                                    }),
                          ),
                          IconButton(
                            tooltip: 'Elimina passo',
                            icon: const Icon(Icons.delete_outline,
                                size: 18, color: kError),
                            onPressed: saving
                                ? null
                                : () => setDlg(
                                    () => stepCtrls.removeAt(i).dispose()),
                          ),
                        ],
                      ),
                    ),
                const Divider(color: kBorder, height: 28),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      'Materiali e attrezzature (${matDrafts.length})',
                      style: const TextStyle(
                        color: kText,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          onPressed: saving
                              ? null
                              : () async {
                                  final created = await showLabItemDialog(ctx);
                                  if (created != null && ctx.mounted) {
                                    setDlg(() => matDrafts.add(_MaterialDraft(
                                          item: created,
                                          qta: 1,
                                          per: LabMaterial.perPostazione,
                                        )));
                                  }
                                },
                          icon: const Icon(Icons.add_box_outlined, size: 17),
                          label: const Text('Nuovo item'),
                        ),
                        FilledButton.icon(
                          onPressed: saving
                              ? null
                              : () async {
                                  final picked = await showPickLabItemDialog(
                                    ctx,
                                    alreadySelectedIds: {
                                      for (final d in matDrafts) d.item.id,
                                    },
                                  );
                                  if (picked != null && ctx.mounted) {
                                    final existingIdx = matDrafts.indexWhere(
                                        (d) => d.item.id == picked.id);
                                    if (existingIdx >= 0) {
                                      showAppInfo(
                                          '${picked.nome} è già presente nella lista: puoi modificarne la quantità.');
                                    } else {
                                      setDlg(() => matDrafts.add(_MaterialDraft(
                                            item: picked,
                                            qta: 1,
                                            per: LabMaterial.perPostazione,
                                          )));
                                    }
                                  }
                                },
                          icon: const Icon(Icons.search, size: 17),
                          label: const Text('Scegli da dotazioni'),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (matDrafts.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Nessun materiale associato. Scegli dalle dotazioni o crea un nuovo item.',
                      style: TextStyle(color: kTextDim, fontSize: 12),
                    ),
                  )
                else
                  for (var i = 0; i < matDrafts.length; i++)
                    Container(
                      key: ObjectKey(matDrafts[i]),
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: kSurface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: kBorder),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 4,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        matDrafts[i].item.nome,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: kText,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    labCategoryBadge(matDrafts[i].item.categoria),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    'Unità: ${matDrafts[i].item.unita}',
                                    'Giacenza: ${fmtLabNum(matDrafts[i].item.giacenza)}',
                                    if (matDrafts[i].item.ubicazione.isNotEmpty)
                                      matDrafts[i].item.ubicazione,
                                  ].join(' · '),
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: kTextDim,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 90,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                labFieldLabel(
                                    'Q.tà (${matDrafts[i].item.unita})'),
                                TextField(
                                  controller: matDrafts[i].qtaCtrl,
                                  enabled: !saving,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                        RegExp(r'[0-9.,]')),
                                  ],
                                  style: const TextStyle(
                                      color: kText, fontSize: 13),
                                  decoration:
                                      const InputDecoration(isDense: true),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 165,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                labFieldLabel('Calcolato per'),
                                DropdownButtonFormField<String>(
                                  initialValue: matDrafts[i].per,
                                  isExpanded: true,
                                  dropdownColor: kSurface,
                                  style: const TextStyle(
                                      color: kText, fontSize: 12),
                                  decoration:
                                      const InputDecoration(isDense: true),
                                  items: const [
                                    DropdownMenuItem(
                                      value: LabMaterial.perPostazione,
                                      child: Text('Postazione',
                                          overflow: TextOverflow.ellipsis),
                                    ),
                                    DropdownMenuItem(
                                      value: LabMaterial.perFrequentatore,
                                      child: Text('Frequentatore',
                                          overflow: TextOverflow.ellipsis),
                                    ),
                                  ],
                                  onChanged: saving
                                      ? null
                                      : (v) {
                                          if (v != null) {
                                            setDlg(() => matDrafts[i].per = v);
                                          }
                                        },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip: 'Rimuovi materiale',
                            icon: const Icon(Icons.delete_outline,
                                size: 18, color: kError),
                            onPressed: saving
                                ? null
                                : () => setDlg(
                                    () => matDrafts.removeAt(i).dispose()),
                          ),
                        ],
                      ),
                    ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(error!,
                      style: const TextStyle(color: kError, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(ctx),
            child: const Text('Annulla'),
          ),
          FilledButton.icon(
            onPressed: saving
                ? null
                : () async {
                    final perPost = int.tryParse(perPostCtrl.text.trim());
                    if (perPost == null || perPost < 1) {
                      setDlg(() => error =
                          'I frequentatori per postazione devono essere almeno 1.');
                      return;
                    }
                    final rev = int.tryParse(revCtrl.text.trim());
                    if (rev == null || rev < 0) {
                      setDlg(() => error =
                          'La revisione deve essere un numero intero >= 0.');
                      return;
                    }
                    final mats = <LabMaterial>[];
                    for (final d in matDrafts) {
                      final q = parseLabDecimal(d.qtaCtrl.text);
                      if (q == null || q <= 0) {
                        setDlg(() => error =
                            'Quantità non valida per "${d.item.nome}" (deve essere > 0).');
                        return;
                      }
                      mats.add(LabMaterial(item: d.item.id, qta: q, per: d.per));
                    }
                    final passi = [
                      for (final c in stepCtrls)
                        if (c.text.trim().isNotEmpty) c.text.trim(),
                    ];
                    setDlg(() {
                      saving = true;
                      error = null;
                    });
                    try {
                      final res = await LabService().savePlan(
                        taskRef.task.id,
                        LabPlan(
                          obiettivo: obiettivoCtrl.text.trim(),
                          sicurezza: sicurezzaCtrl.text.trim(),
                          perPostazione: perPost,
                          passi: passi,
                          materiali: mats,
                          bozza: bozza,
                        ),
                        newRev: newRev,
                        rev: rev,
                      );
                      if (ctx.mounted) Navigator.pop(ctx, res);
                    } catch (e) {
                      showAppError('Salvataggio piano non riuscito: $e');
                      if (ctx.mounted) {
                        setDlg(() {
                          saving = false;
                          error = 'Salvataggio non riuscito. Riprova.';
                        });
                      }
                    }
                  },
            icon: const Icon(Icons.save_outlined, size: 18),
            label: Text(saving ? 'Salvataggio…' : 'Salva piano'),
          ),
        ],
      );
  }
}

/// Dialog di scelta prima della stampa del manuale dei piani di laboratorio:
/// `false` = solo approvati, `true` = anche bozze, `null` = annullato.
Future<bool?> showLabManualPrintDialog(
  BuildContext context, {
  required CourseTypeInfo courseType,
  required Map<String, LabPlan> piani,
}) {
  final tasks = LabService.tasksForCourseType(courseType);
  var approved = 0;
  var drafts = 0;
  var missing = 0;
  for (final ref in tasks) {
    final p = piani['${ref.task.id}'];
    if (p == null) {
      missing++;
    } else if (p.bozza) {
      drafts++;
    } else {
      approved++;
    }
  }
  var includeDrafts = false;

  return showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) => AlertDialog(
        backgroundColor: kCard,
        title: Text(
          'Stampa manuale · ${courseType.code}',
          style: const TextStyle(color: kText),
        ),
        content: SizedBox(
          width: wideDialogW(ctx, 500),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: kSurface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: kBorder),
                  ),
                  child: Text(
                    '${tasks.length} task pratici: $approved approvati · '
                    '$drafts ${drafts == 1 ? 'bozza' : 'bozze'} · '
                    '$missing senza piano',
                    style: const TextStyle(color: kTextDim, fontSize: 12),
                  ),
                ),
                const SizedBox(height: 12),
                labFieldLabel('Piani da includere nel manuale'),
                RadioGroup<bool>(
                  groupValue: includeDrafts,
                  onChanged: (v) {
                    if (v != null) setDlg(() => includeDrafts = v);
                  },
                  child: Column(
                    children: [
                      RadioListTile<bool>(
                        value: false,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Solo approvati',
                          style: TextStyle(
                            color: kText,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: const Text(
                          'Esclude i piani in bozza dal corpo del manuale',
                          style: TextStyle(color: kTextDim, fontSize: 11),
                        ),
                      ),
                      RadioListTile<bool>(
                        value: true,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Anche bozze',
                          style: TextStyle(
                            color: kText,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: const Text(
                          'Include i piani in bozza marcati come BOZZA',
                          style: TextStyle(color: kTextDim, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ),
                if (missing > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    'I $missing task senza piano saranno comunque elencati nell’indice come "piano non redatto".',
                    style: const TextStyle(color: kWarning, fontSize: 12),
                  ),
                ],
                if (!includeDrafts && approved == 0 && tasks.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Nessun piano approvato presente: verranno stampati solo copertina e indice.',
                    style: TextStyle(color: kTextDim, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annulla'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, includeDrafts),
            icon: const Icon(Icons.print_outlined, size: 18),
            label: const Text('Stampa PDF'),
          ),
        ],
      ),
    ),
  );
}

/// Dialog facoltativo per inserire "Motivazione / note" prima di stampare
/// il fabbisogno completo di un corso. Restituisce `null` se annullato.
Future<String?> showLabNeedsNotesDialog(
  BuildContext context, {
  required String courseTitle,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _LabNeedsNotesDialog(courseTitle: courseTitle),
    );

class _LabNeedsNotesDialog extends StatefulWidget {
  const _LabNeedsNotesDialog({required this.courseTitle});

  final String courseTitle;

  @override
  State<_LabNeedsNotesDialog> createState() => _LabNeedsNotesDialogState();
}

class _LabNeedsNotesDialogState extends State<_LabNeedsNotesDialog> {
  final _notesCtrl = TextEditingController();

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: kCard,
      title: const Text(
        'Fabbisogno completo di laboratorio',
        style: TextStyle(color: kText),
      ),
      content: SizedBox(
        width: wideDialogW(context, 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.courseTitle,
                style: const TextStyle(
                  color: kTextDim,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              labFieldLabel('Motivazione / note (facoltativo)'),
              TextField(
                controller: _notesCtrl,
                minLines: 3,
                maxLines: 6,
                style: const TextStyle(color: kText, fontSize: 13),
                decoration: const InputDecoration(
                  isDense: true,
                  hintText:
                      'Es. Allegato a giustificativo di acquisto o riesame di direzione…',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annulla'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.pop(context, _notesCtrl.text.trim()),
          icon: const Icon(Icons.print_outlined, size: 18),
          label: const Text('Stampa PDF'),
        ),
      ],
    );
  }
}


/// Conferma di approvazione: chiede se alzare la revisione. [scopes] (etichetta,
/// numero di bozze) = ambito da scegliere; restituisce (indice ambito, nuova
/// revisione) o null se annullato.
Future<(int, bool)?> askLabApproval(
  BuildContext context, {
  required String title,
  String? message,
  List<(String, int)> scopes = const [],
}) {
  var scope = 0;
  var newRev = true;
  return showDialog<(int, bool)>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: wideDialogW(ctx, 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (message != null)
                Text(message, style: const TextStyle(color: kTextDim, fontSize: 13)),
              if (scopes.isNotEmpty)
                RadioGroup<int>(
                  groupValue: scope,
                  onChanged: (v) {
                    if (v == null || scopes[v].$2 == 0) return;
                    setDlg(() => scope = v);
                  },
                  child: Column(
                    children: [
                      for (final (i, (label, n)) in scopes.indexed)
                        RadioListTile<int>(
                          value: i,
                          enabled: n > 0,
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Text('$label ($n ${n == 1 ? 'bozza' : 'bozze'})',
                              style: const TextStyle(color: kText, fontSize: 13)),
                        ),
                    ],
                  ),
                ),
              CheckboxListTile(
                value: newRev,
                onChanged: (v) => setDlg(() => newRev = v ?? true),
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Alza la revisione (data di oggi)',
                    style: TextStyle(color: kText, fontSize: 13)),
                subtitle: const Text(
                    'Togli la spunta per approvare senza cambiare revisione',
                    style: TextStyle(color: kTextDim, fontSize: 12)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annulla')),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: kAccent),
            onPressed: () => Navigator.pop(ctx, (scope, newRev)),
            icon: const Icon(Icons.verified_outlined, size: 16),
            label: const Text('Approva'),
          ),
        ],
      ),
    ),
  );
}

/// Menu "Corso" con chip di filtro (Tutti + tipi corso da ReferenceService).
class LabCourseMenuButton extends StatelessWidget {
  const LabCourseMenuButton({
    super.key,
    required this.types,
    required this.selectedTypeId,
    required this.onSelected,
  });

  final List<CourseTypeInfo> types;
  final String? selectedTypeId;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final sel = types.where((t) => t.id == selectedTypeId).firstOrNull;
    return PopupMenuButton<String>(
      tooltip: 'Corso',
      initialValue: sel?.id ?? '',
      onSelected: (v) => onSelected(v.isEmpty ? null : v),
      itemBuilder: (_) => [
        const PopupMenuItem(value: '', child: Text('Tutti i corsi')),
        for (final t in types)
          PopupMenuItem(
            value: t.id,
            child: Text('${t.code}  ${t.name}'),
          ),
      ],
      child: Chip(
        avatar: Icon(
          Icons.filter_list,
          size: 18,
          color: sel == null ? kTextDim : Colors.white,
        ),
        label: Text(
          sel?.code ?? 'Tutti',
          style: TextStyle(
            color: sel == null ? kText : Colors.white,
            fontSize: 12,
            fontWeight: sel == null ? FontWeight.normal : FontWeight.w600,
          ),
        ),
        backgroundColor: sel == null ? null : kPrimary,
      ),
    );
  }
}

Widget _labSmallBadge(String label, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

/// Stato compatto per una riga di task (eventualmente su più corsi).
Widget labTaskGroupStatusBadge(LabTaskGroup group) {
  final total = group.variants.length;
  var approved = 0;
  var drafts = 0;
  var missing = 0;
  for (final v in group.variants) {
    if (v.plan == null) {
      missing++;
    } else if (v.plan!.bozza) {
      drafts++;
    } else {
      approved++;
    }
  }
  if (approved == total) return _labSmallBadge('Approvato', kAccent);
  if (drafts == total) return _labSmallBadge('Bozza', kWarning);
  if (missing == total) return _labSmallBadge('Senza piano', kTextDim);
  if (missing == 0) {
    return _labSmallBadge('$approved/$total approv.', kWarning);
  }
  return _labSmallBadge('${approved + drafts}/$total piani', kPrimary);
}

/// Elenco a fisarmonica per modulo dei task di laboratorio, condiviso tra
/// desktop (con ellipsis nelle righe strette) e cellulare (senza ellipsis).
class LabModuleAccordionList extends StatefulWidget {
  const LabModuleAccordionList({
    super.key,
    required this.groups,
    required this.filterKey,
    required this.searching,
    required this.ellipsis,
    required this.onOpenTask,
    this.selectedTaskId,
    this.padding = EdgeInsets.zero,
    this.physics,
  });

  final List<(ModuleInfo, List<LabTaskGroup>)> groups;
  final String filterKey;
  final bool searching;
  final bool ellipsis;
  final ValueChanged<LabTaskRef> onOpenTask;
  final int? selectedTaskId;
  final EdgeInsetsGeometry padding;
  final ScrollPhysics? physics;

  @override
  State<LabModuleAccordionList> createState() => _LabModuleAccordionListState();
}

class _LabModuleAccordionListState extends State<LabModuleAccordionList> {
  final _tiles = <String, ExpansibleController>{};
  var _activeKeys = <String>{};

  @override
  void dispose() {
    for (final c in _tiles.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _chipIcon(LabPlan? p) {
    if (p == null) {
      return const Icon(Icons.radio_button_unchecked,
          size: 14, color: kTextDim);
    }
    if (p.bozza) {
      return const Icon(Icons.edit_note, size: 15, color: kWarning);
    }
    return const Icon(Icons.check_circle_outline, size: 14, color: kAccent);
  }

  Widget _taskRow(LabTaskGroup g) {
    final single = g.variants.length == 1;
    final ids = {for (final v in g.variants) '${v.ref.task.programTaskId}'};
    final subs = {for (final v in g.variants) v.ref.submodule.code};
    final subLine = 'Task ${ids.join('/')} · ${subs.join('/')}';
    final name =
        g.task.name.isNotEmpty ? g.task.name : 'Task ${g.task.programTaskId}';
    final selected = widget.selectedTaskId != null &&
        g.variants.any((v) => v.ref.task.id == widget.selectedTaskId);

    return InkWell(
      onTap: single ? () => widget.onOpenTask(g.variants.single.ref) : null,
      child: Container(
        color: selected ? kPrimary.withValues(alpha: 0.10) : null,
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    subLine,
                    overflow: widget.ellipsis ? TextOverflow.ellipsis : null,
                    style: const TextStyle(
                      color: kTextDim,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                labTaskGroupStatusBadge(g),
              ],
            ),
            const SizedBox(height: 3),
            if (widget.ellipsis)
              Row(
                children: [
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              )
            else
              Text(
                name,
                style: const TextStyle(
                  color: kText,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final v in g.variants)
                  () {
                    final isSel = widget.selectedTaskId == v.ref.task.id;
                    final code = v.ref.courseType?.code ?? '';
                    return ActionChip(
                      avatar: _chipIcon(v.plan),
                      label: Text(code),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        color: isSel ? Colors.white : kText,
                        fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                      ),
                      backgroundColor: isSel ? kPrimary : kSurface,
                      side: BorderSide(color: isSel ? kPrimary : kBorder),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => widget.onOpenTask(v.ref),
                    );
                  }(),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final exclusive = !widget.searching;
    _activeKeys = {
      for (final (m, _) in widget.groups)
        '${m.displayCode}/${widget.filterKey}',
    };
    return ListView(
      physics: widget.physics,
      padding: widget.padding,
      children: [
        for (final (m, tasks) in widget.groups)
          () {
            final tileKey = '${m.displayCode}/${widget.filterKey}';
            return Card(
              key: ValueKey(tileKey),
              color: kCard,
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: kBorder),
              ),
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                controller: exclusive
                    ? _tiles.putIfAbsent(tileKey, ExpansibleController.new)
                    : null,
                onExpansionChanged: !exclusive
                    ? null
                    : (open) {
                        if (!open) return;
                        for (final k in _activeKeys) {
                          if (k != tileKey) _tiles[k]?.collapse();
                        }
                      },
                initiallyExpanded: widget.searching,
                shape: const Border(),
                collapsedShape: const Border(),
                tilePadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                leading: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: moduleColor(m.number),
                    shape: BoxShape.circle,
                  ),
                ),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'M${m.displayCode} ${m.name}'.trim(),
                        overflow:
                            widget.ellipsis ? TextOverflow.ellipsis : null,
                        style: const TextStyle(
                          color: kText,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${tasks.length} task',
                      style: const TextStyle(
                        color: kTextDim,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                childrenPadding: const EdgeInsets.only(bottom: 4),
                children: [
                  for (final g in tasks) ...[
                    const Divider(height: 1, color: kBorder),
                    _taskRow(g),
                  ],
                ],
              ),
            );
          }(),
      ],
    );
  }
}
