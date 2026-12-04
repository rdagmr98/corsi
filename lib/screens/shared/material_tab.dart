import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../models/reference_models.dart';
import '../../models/user_models.dart';
import '../../services/conferimento.dart';
import '../../services/course_service.dart';
import '../../services/gh_db_service.dart';
import '../../services/notification_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/reference_service.dart';
import '../../services/schedule_service.dart';
import '../../theme.dart';
import '../../utils/file_download.dart';
import '../../utils/pdfjs.dart' show pdfCrypt;
import '../../utils/snackbar.dart';
import '../../widgets/pdf_viewer.dart';

/// Materiale didattico: PDF in `materiale/<tipo corso>/<sottomodulo>.pdf` del
/// repo dati, mostrato per modulo e sottomodulo; ogni sottomodulo ha un chip
/// per corso col livello di conoscenza, così le differenze fra syllabus si
/// vedono in riga. Il frequentatore ([attendeeId]) vede solo i tipi dei suoi
/// corsi, gli altri ruoli tutti. Il Training Manager ([tm]) carica i PDF e
/// stampa il registro MTOE-QU-02 (MTOE 2.2): ogni caricamento ne alza la
/// revisione. L'istruttore ([instructorId]) vede tutto e scarica solo le sue
/// materie (griglie AMC), che può anche filtrare; direttore e TM scaricano
/// tutto, il frequentatore niente.
class MaterialTab extends StatefulWidget {
  const MaterialTab({super.key, this.attendeeId, this.tm, this.instructorId});

  final String? attendeeId;
  final AppUser? tm;
  final String? instructorId;

  @override
  State<MaterialTab> createState() => _MaterialTabState();
}

class _MaterialTabState extends State<MaterialTab> {
  final _ref = ReferenceService();
  late Future<List<(CourseTypeInfo, List<String>)>> _data = _load();

  /// `tipo/file.pdf` → impronta del contenuto, da `materiale/impronte.json`
  /// (sha del blob → impronta, lo scrive `sync_corsi.py`): un PDF ricaricato
  /// dall'app ha un altro sha e torna a sé.
  var _same = <String, String>{};

  /// Corsi visibili con i file della loro cartella; il TM vede anche i corsi
  /// ancora senza materiale, per caricarlo.
  Future<List<(CourseTypeInfo, List<String>)>> _load() async {
    final visible = widget.attendeeId == null
        ? null
        : {
            for (final c in CourseService().getCoursesForAttendee(
              widget.attendeeId!,
            )) ...[
              c.courseTypeId,
              if (c.extensionTypeId != null) c.extensionTypeId!,
            ],
          };
    final db = GhDbService();
    final dirs = (await db.listDir('materiale')).toSet();
    final types = [
      for (final t in _ref.getCourseTypes())
        if ((widget.tm != null || dirs.contains(t.id)) &&
            (visible?.contains(t.id) ?? true))
          t,
    ];
    final index = dirs.contains('impronte.json')
        ? db
            .getBinary('materiale/impronte.json')
            .then((b) =>
                (jsonDecode(utf8.decode(b)) as Map).cast<String, String>())
            .catchError((_) => const <String, String>{})
        : Future.value(const <String, String>{});
    final files = await Future.wait([
      for (final t in types)
        dirs.contains(t.id)
            ? db.fileShas('materiale/${t.id}')
            : Future.value(const <String, String>{}),
    ]);
    final idx = await index;
    _same = {
      for (var i = 0; i < types.length; i++)
        for (final MapEntry(:key, :value) in files[i].entries)
          if (idx[value] case final f?) '${types[i].id}/$key': f,
    };
    return [
      for (var i = 0; i < types.length; i++) (types[i], files[i].keys.toList())
    ];
  }

  /// Corso scelto nel filtro; null = tutti.
  String? _type;

  Widget _msg(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: kTextDim),
          ),
        ),
      );

  Future<void> _upload(List<CourseTypeInfo> types) async {
    final bytes = await pickBytesFile(accept: 'application/pdf,.pdf');
    if (bytes == null || !mounted) return;
    if (bytes.length < 5 || String.fromCharCodes(bytes.take(5)) != '%PDF-') {
      showAppError('Il file scelto non è un PDF');
      return;
    }
    const label = TextStyle(color: kTextDim, fontSize: 12);
    final pick = await showDialog<(CourseTypeInfo, String)>(
      context: context,
      builder: (ctx) {
        var t =
            types.firstWhere((t) => t.id == _type, orElse: () => types.first);
        String? sel;
        return StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
            title: const Text('Carica PDF'),
            content: SizedBox(
              width: wideDialogW(ctx, 520),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Corso', style: label),
                  const SizedBox(height: 4),
                  DropdownButtonFormField<CourseTypeInfo>(
                    isExpanded: true,
                    initialValue: t,
                    items: [
                      for (final x in types)
                        DropdownMenuItem(
                          value: x,
                          child: Text('${x.code}  ${x.name}',
                              overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => set(() {
                      t = v!;
                      sel = null;
                    }),
                  ),
                  const SizedBox(height: 10),
                  const Text('Sottomodulo', style: label),
                  const SizedBox(height: 4),
                  DropdownButtonFormField<String>(
                    key: ValueKey(t.id),
                    isExpanded: true,
                    initialValue: sel,
                    items: [
                      for (final m in t.modules)
                        for (final s in m.submodules)
                          DropdownMenuItem(
                            value: s.code,
                            child: Text('${s.code}  ${s.name}',
                                overflow: TextOverflow.ellipsis),
                          ),
                    ],
                    onChanged: (v) => set(() => sel = v),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Se il sottomodulo ha già un PDF viene sostituito e la '
                    'sua revisione nel registro sale di uno.',
                    style: label,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Annulla')),
              FilledButton(
                  onPressed:
                      sel == null ? null : () => Navigator.pop(ctx, (t, sel!)),
                  child: const Text('Carica')),
            ],
          ),
        );
      },
    );
    if (pick == null) return;
    final (t, code) = pick;
    final db = GhDbService();
    final dir = 'materiale/${t.id}';
    final key = '${t.id}/$code';
    try {
      final sha = (await db.fileShas(dir))['$code.pdf'];
      await db.putBinary('$dir/$code.pdf', await pdfCrypt(bytes, encrypt: true),
          'materiale $key',
          sha: sha);
      final entry = ReferenceService.materialEntry(
          _ref.materialRegister()[key], bytes, DateTime.now(), widget.tm!.id);
      await _ref.saveMaterialEntry(key, entry);
      await NotificationService().notifyMaterialRegister();
      showAppInfo('$code caricato (rev. ${entry['rev']}): '
          'ristampa il registro MTOE-QU-02 e firmalo');
    } catch (e) {
      showAppError('$e'.replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => _data = _load());
  }

  /// Registro MTOE-QU-02: una riga per PDF registrato, per corso e sottomodulo.
  Future<void> _printRegister() async {
    final types = {for (final t in _ref.getCourseTypes()) t.id: t};
    final keys = _ref.materialRegister().entries.map((e) {
      final i = e.key.indexOf('/');
      return (e.key.substring(0, i), e.key.substring(i + 1), e.value);
    }).toList()
      ..sort((a, b) => a.$1 != b.$1
          ? a.$1.compareTo(b.$1)
          : Conferimento.compareCode(a.$2, b.$2));
    String two(int n) => n.toString().padLeft(2, '0');
    final rows = [
      for (final (type, code, v) in keys)
        () {
          final t = types[type];
          final s = t?.modules
              .expand((m) => m.submodules)
              .where((s) => s.code == code)
              .firstOrNull;
          final d = DateTime.tryParse('${v['date']}');
          return [
            t?.code ?? type,
            s == null ? code : '$code ${s.name}',
            '${v['rev']}',
            d == null ? '' : '${two(d.day)}/${two(d.month)}/${d.year}',
            '${v['sha256']}',
          ];
        }(),
    ];
    if (rows.isEmpty) {
      showAppError('Nessun PDF nel registro: carica prima il materiale');
      return;
    }
    await PdfExportService.downloadMaterialRegister(rows,
        who: widget.tm!.fullName);
  }

  final _q = TextEditingController();
  // L'istruttore parte dalle sue materie (richiesta utente), può togliere il filtro.
  late var _onlyMine = widget.instructorId != null;

  /// Desktop: modulo aperto (displayCode, 'altro'); null = griglia dei moduli.
  String? _mod;

  /// Foto di copertina per impronta (`materiale/copertine/<impronta>.jpg`,
  /// scritta da `sync_corsi.py`); null se il PDF non ha impronta o foto.
  static final _covers = <String, Future<Uint8List?>>{};

  Future<Uint8List?> _cover(String? same) => same == null
      ? Future.value(null)
      : _covers.putIfAbsent(
          same,
          () => GhDbService()
              .getBinary('materiale/copertine/$same.jpg')
              .then<Uint8List?>((b) => b)
              .catchError((_) => null));

  /// Foto della copertina; senza, un box del colore del modulo col codice.
  Widget _photo(String? same, Color color, String label) =>
      FutureBuilder<Uint8List?>(
        future: _cover(same),
        builder: (_, s) => s.data != null
            ? Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true)
            : Container(
                color: color.withValues(alpha: 0.15),
                alignment: Alignment.center,
                child: s.connectionState == ConnectionState.done
                    ? Text(label,
                        style: TextStyle(
                            color: color,
                            fontSize: 22,
                            fontWeight: FontWeight.w700))
                    : null,
              ),
      );

  @override
  void dispose() {
    _q.dispose();
    for (final c in _tiles.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Sottomodulo che l'istruttore è abilitato AMC a insegnare.
  bool _mine(String code) {
    final id = widget.instructorId;
    if (id == null) return false;
    final s = ScheduleService();
    return s.qualifiedInstructorIds(code, 'teoria').contains(id) ||
        s.qualifiedInstructorIds(code, 'pratica').contains(id);
  }

  bool _canDownload(String code) =>
      widget.attendeeId == null && (widget.instructorId == null || _mine(code));

  bool _match(String code, String name, List<MaterialPdf> pdfs) {
    final q = _q.text.trim().toLowerCase();
    return (!_onlyMine || pdfs.any((p) => _mine(p.sub))) &&
        (q.isEmpty ||
            code.toLowerCase().contains(q) ||
            name.toLowerCase().contains(q));
  }

  void _openPdf(String title, List<MaterialPdf> v) => showPdfViewer(context,
      path: 'materiale/${v.first.type.id}/${v.first.code}.pdf',
      title: '$title · ${v.map((p) => p.type.code).join(' · ')}',
      download: v.any((p) => _canDownload(p.sub)));

  Widget _chips(String title, List<List<MaterialPdf>> versions) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final v in versions)
            ActionChip(
              avatar: const Icon(Icons.picture_as_pdf_outlined,
                  color: kPrimary, size: 16),
              label: Text(materialVersionLabel(v)),
              labelStyle: const TextStyle(fontSize: 12),
              visualDensity: VisualDensity.compact,
              onPressed: () => _openPdf(title, v),
            ),
        ],
      );

  /// Sottomodulo: titolo a capo e un chip per contenuto, coi corsi che lo
  /// usano e il livello. Con un solo contenuto si apre anche toccando la riga.
  Widget _subRow(String code, String name, List<MaterialPdf> pdfs) {
    final title = name.isEmpty ? code : '$code  $name';
    final versions = materialVersions(pdfs);
    return InkWell(
      onTap: versions.length == 1
          ? () => _openPdf(title, versions.single)
          : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(color: kText, fontSize: 13)),
            const SizedBox(height: 6),
            _chips(title, versions),
          ],
        ),
      ),
    );
  }

  /// Card desktop di un sottomodulo: foto di copertina, codice e nome, chip
  /// delle versioni. Un clic apre il PDF; con più versioni chiede quale.
  Widget _subCard(MaterialRow r, Color color) {
    final title = r.name.isEmpty ? r.code : '${r.code}  ${r.name}';
    final versions = materialVersions(r.pdfs);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
            height: 120, child: _photo(versions.first.first.same, color, r.code)),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
          child: Text(title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: kText, fontSize: 13)),
        ),
        const Spacer(),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: _chips(title, versions),
        ),
      ],
    );
    return Card(
      color: kCard,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: versions.length == 1
          ? InkWell(onTap: () => _openPdf(title, versions.single), child: body)
          : PopupMenuButton<List<MaterialPdf>>(
              tooltip: 'Scegli la versione',
              onSelected: (v) => _openPdf(title, v),
              itemBuilder: (_) => [
                for (final v in versions)
                  PopupMenuItem(value: v, child: Text(materialVersionLabel(v))),
              ],
              child: body,
            ),
    );
  }

  /// Griglia delle card di un modulo: altezza fissa per modulo, abbastanza
  /// per una riga di chip per versione (il caso peggiore a 260 px).
  Widget _subGrid(List<MaterialRow> rows, Color color, {bool shrink = false}) {
    var n = 1;
    for (final r in rows) {
      final v = materialVersions(r.pdfs).length;
      if (v > n) n = v;
    }
    return GridView.builder(
      shrinkWrap: shrink,
      physics: shrink ? const NeverScrollableScrollPhysics() : null,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 260,
        mainAxisExtent: 200.0 + 40 * n,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: rows.length,
      itemBuilder: (_, i) => _subCard(rows[i], color),
    );
  }

  Widget _modHeader(String title, String name, Color color,
          {VoidCallback? back}) =>
      Padding(
        padding: EdgeInsets.fromLTRB(back == null ? 16 : 4, 8, 12, 4),
        child: Row(
          children: [
            if (back != null)
              IconButton(
                  tooltip: 'Tutti i moduli',
                  icon: const Icon(Icons.arrow_back, size: 20),
                  onPressed: back),
            Container(
                width: 10,
                height: 10,
                decoration:
                    BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 10),
            Flexible(
              child: Text('$title  $name',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: kText, fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );

  /// Desktop: griglia di card per modulo (barra del colore, foto della prima
  /// copertina, codice e nome); clic = card dei sottomoduli. La ricerca
  /// testuale mostra i risultati di tutti i moduli, a sezioni.
  Widget _cards(List<(ModuleInfo, List<MaterialRow>)> shown,
      List<MaterialPdf> others, bool searching) {
    final groups = [
      for (final (m, rows) in shown)
        (
          key: m.displayCode,
          title: 'M${m.displayCode}',
          name: m.name,
          color: moduleColor(m.number),
          rows: rows,
        ),
      if (others.isNotEmpty)
        (
          key: 'altro',
          title: 'Altro',
          name: '',
          color: kTextDim,
          rows: [
            for (final p in others) (code: p.code, name: '', pdfs: [p])
          ],
        ),
    ];
    if (searching) {
      return ListView(
        children: [
          for (final g in groups) ...[
            _modHeader(g.title, g.name, g.color),
            _subGrid(g.rows, g.color, shrink: true),
          ],
        ],
      );
    }
    // Un modulo svuotato da un filtro riporta alla griglia.
    final open = groups.where((g) => g.key == _mod).firstOrNull;
    if (open != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _modHeader(open.title, open.name, open.color,
              back: () => setState(() => _mod = null)),
          Expanded(child: _subGrid(open.rows, open.color)),
        ],
      );
    }
    return GridView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 300,
        mainAxisExtent: 200,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      children: [
        for (final g in groups)
          Card(
            color: kCard,
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            child: InkWell(
              onTap: () => setState(() => _mod = g.key),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(height: 4, color: g.color),
                  Expanded(
                      child: _photo(g.rows.first.pdfs.first.same, g.color,
                          g.title)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(g.title,
                            style: const TextStyle(
                                color: kText,
                                fontSize: 18,
                                fontWeight: FontWeight.w700)),
                        if (g.name.isNotEmpty)
                          Text(g.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: kTextDim, fontSize: 12)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// Senza filtri un modulo aperto alla volta: da telefono aprire M8 chiude
  /// M7 invece di lasciarlo lungo sopra. Un controller per chiave di gruppo.
  final _tiles = <String, ExpansibleController>{};

  Widget _group({
    required String key,
    required Widget leading,
    required String title,
    required bool expanded,
    required bool exclusive,
    required List<Widget> children,
  }) =>
      Card(
        key: ValueKey(key),
        color: kCard,
        margin: const EdgeInsets.only(bottom: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          controller: exclusive
              ? _tiles.putIfAbsent(key, ExpansibleController.new)
              : null,
          onExpansionChanged: !exclusive
              ? null
              : (open) {
                  if (!open) return;
                  for (final MapEntry(key: k, value: c) in _tiles.entries) {
                    if (k != key) c.collapse();
                  }
                },
          initiallyExpanded: expanded,
          leading: leading,
          title:
              Text(title, style: const TextStyle(color: kText, fontSize: 13)),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          childrenPadding: const EdgeInsets.only(bottom: 6),
          children: children,
        ),
      );

  Widget _list(List<(CourseTypeInfo, List<String>)> data, bool wide) {
    final (modules, other) = groupMaterialByModule([
      for (final e in data)
        if (_type == null || e.$1.id == _type) e,
    ], _same);
    if (modules.isEmpty && other.isEmpty) {
      return _msg('Nessun materiale caricato');
    }
    // Solo la ricerca testuale apre i moduli: «Le mie», attivo di base per
    // l'istruttore, lascia la fisarmonica chiusa.
    final searching = _q.text.trim().isNotEmpty;
    final shown = [
      for (final (m, rows) in modules)
        (
          m,
          [
            for (final r in rows)
              if (_match(
                  r.code, '${r.name} M${m.displayCode} ${m.name}', r.pdfs))
                r
          ]
        ),
    ]..removeWhere((e) => e.$2.isEmpty);
    final others = [
      for (final p in other)
        if (_match(p.code, '', [p])) p
    ];
    if (shown.isEmpty && others.isEmpty) {
      return _msg(_onlyMine && _q.text.trim().isEmpty
          ? 'Nessuna tua materia'
          : 'Nessun sottomodulo trovato');
    }
    if (wide) return _cards(shown, others, searching);
    // Con la ricerca i moduli si aprono da soli: la chiave cambia e
    // l'ExpansionTile riparte da initiallyExpanded.
    final k = '$searching/$_type/$_onlyMine';
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: [
        for (final (m, subs) in shown)
          _group(
            key: '${m.displayCode}/$k',
            exclusive: !searching,
            leading: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: moduleColor(m.number),
                shape: BoxShape.circle,
              ),
            ),
            title: 'M${m.displayCode}  ${m.name}',
            expanded: searching || shown.length == 1,
            children: [for (final r in subs) _subRow(r.code, r.name, r.pdfs)],
          ),
        if (others.isNotEmpty)
          _group(
            key: 'altro/$k',
            exclusive: !searching,
            leading:
                const Icon(Icons.folder_outlined, color: kTextDim, size: 20),
            title: 'Altro',
            expanded: searching,
            children: [
              for (final p in others) _subRow(p.code, '', [p])
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<(CourseTypeInfo, List<String>)>>(
        future: _data,
        builder: (context, snap) {
          if (snap.hasError) {
            return _msg('${snap.error}'.replaceFirst('Exception: ', ''));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snap.data!;
          if (data.isEmpty) {
            return _msg('Nessun materiale caricato per i tuoi corsi');
          }
          final types = [for (final (t, _) in data) t];
          final sel = types.where((t) => t.id == _type).firstOrNull;
          final wide = MediaQuery.sizeOf(context).width >= 900;
          final tmButtons = [
            FilledButton.icon(
              onPressed: () => _upload(types),
              icon: const Icon(Icons.upload_file, size: 18),
              label: const Text('Carica PDF'),
            ),
            OutlinedButton.icon(
              onPressed: _printRegister,
              icon: const Icon(Icons.print_outlined, size: 18),
              label: const Text('Registro MTOE-QU-02'),
            ),
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.tm != null && !wide)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(spacing: 8, runSpacing: 6, children: tmButtons),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _q,
                        onChanged: (_) => setState(() {}),
                        style: const TextStyle(color: kText, fontSize: 13),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Cerca',
                          prefixIcon: const Icon(Icons.search, size: 20),
                          suffixIcon: _q.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Cancella',
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: () => setState(_q.clear),
                                ),
                        ),
                      ),
                    ),
                    // Il corso è un filtro, non una scheda: di base si vedono
                    // tutti, con le differenze di livello nei chip di riga.
                    if (types.length > 1) ...[
                      const SizedBox(width: 8),
                      PopupMenuButton<String>(
                        tooltip: 'Corso',
                        initialValue: _type ?? '',
                        onSelected: (v) =>
                            setState(() => _type = v.isEmpty ? null : v),
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                              value: '', child: Text('Tutti i corsi')),
                          for (final t in types)
                            PopupMenuItem(
                                value: t.id,
                                child: Text('${t.code}  ${t.name}')),
                        ],
                        child: Chip(
                          avatar: const Icon(Icons.filter_list, size: 18),
                          label: Text(sel?.code ?? 'Tutti'),
                          backgroundColor: sel == null ? null : kPrimary,
                        ),
                      ),
                    ],
                    if (widget.instructorId != null) ...[
                      const SizedBox(width: 8),
                      FilterChip(
                        label: const Text('Le mie'),
                        selected: _onlyMine,
                        onSelected: (v) => setState(() => _onlyMine = v),
                      ),
                    ],
                    if (widget.tm != null && wide)
                      for (final b in tmButtons) ...[
                        const SizedBox(width: 8),
                        b,
                      ],
                  ],
                ),
              ),
              Expanded(child: _list(data, wide)),
            ],
          );
        },
      );
}
