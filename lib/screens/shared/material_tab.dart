import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../models/reference_models.dart';
import '../../models/user_models.dart';
import '../../services/conferimento.dart';
import '../../services/course_service.dart';
import '../../services/gh_db_service.dart';
import '../../services/lab_service.dart';
import '../../services/material_index.dart';
import '../../services/notification_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/reference_service.dart';
import '../../services/schedule_service.dart';
import '../../theme.dart';
import '../../utils/file_download.dart';
import '../../utils/pdfjs.dart' show pdfCrypt;
import '../../utils/snackbar.dart';
import '../../utils/web_back.dart';
import '../../widgets/cover_photo.dart';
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

  /// `tipo/file.pdf` → impronta del contenuto ([MaterialIndex]).
  var _same = <String, String>{};

  /// `tipo/codice` con la presentazione (`materiale/<tipo>/<codice>.pptx`).
  var _ppt = <String>{};

  /// Corsi visibili con i file della loro cartella; il TM vede anche i corsi
  /// ancora senza materiale, per caricarlo. Parte subito dalla cache locale
  /// (se presente) e riallinea silenziosamente da GitHub in background.
  Future<List<(CourseTypeInfo, List<String>)>> _load({bool force = false}) async {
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
    List<(CourseTypeInfo, List<String>)> map(MaterialIndex idx) {
      _same = idx.same;
      _ppt = {
        for (final MapEntry(:key, :value) in idx.files.entries)
          for (final f in value)
            if (f.endsWith('.pptx')) '$key/${f.substring(0, f.length - 5)}',
      };
      return [
        for (final t in _ref.getCourseTypes())
          if ((widget.tm != null || idx.files.containsKey(t.id)) &&
              (visible?.contains(t.id) ?? true))
            (t, idx.files[t.id] ?? const <String>[]),
      ];
    }

    if (force) return map(await MaterialIndex.load());
    final idx = await MaterialIndex.cached();
    // Controllo silenzioso di eventuali nuovi PDF/copertine senza bloccare la UI.
    MaterialIndex.load().then((fresh) {
      if (!mounted) return;
      if (fresh.shas.length != idx.shas.length ||
          fresh.shas.entries.any((e) => idx.shas[e.key] != e.value) ||
          fresh.same.entries.any((e) => idx.same[e.key] != e.value)) {
        setState(() => _data = Future.value(map(fresh)));
      }
    }).catchError((_) {});
    return map(idx);
  }

  /// Corso scelto nel filtro; null = tutti.
  // Modulo aperto, filtri e PDF aperto stanno nella query dell'URL: ogni
  // operazione è una voce di cronologia e il gesto indietro del telefono
  // annulla solo l'ultima (prima usciva dal Materiale e azzerava i filtri).
  Map<String, String> get _qp => GoRouterState.of(context).uri.queryParameters;
  void _nav(String k, String? v) {
    final u = GoRouterState.of(context).uri;
    final q = {...u.queryParameters};
    v == null ? q.remove(k) : q[k] = v;
    context.go(Uri(path: u.path, queryParameters: q.isEmpty ? null : q).toString());
  }

  String? get _type => _qp['corso'];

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
          (await _register())[key], bytes, DateTime.now(), widget.tm!.id);
      await _ref.saveMaterialEntry(key, entry);
      await NotificationService().notifyMaterialRegister();
      showAppInfo('$code caricato (rev. ${entry['rev']}): '
          'ristampa il registro MTOE-QU-02 e firmalo');
    } catch (e) {
      showAppError('$e'.replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => _data = _load(force: true));
  }

  /// Voci del registro: PDF caricati dall'app (reference.json) e pubblicati
  /// dalla pipeline del materiale (`materiale/registro.json`, sync_corsi.py).
  /// Per ogni PDF vale la voce più recente.
  Future<Map<String, Map<String, dynamic>>> _register() async {
    final out = _ref.materialRegister();
    final dirs = await GhDbService().listDir('materiale');
    if (!dirs.contains('registro.json')) return out;
    final b = await GhDbService().getBinary('materiale/registro.json');
    for (final e in (jsonDecode(utf8.decode(b)) as Map).entries) {
      final v = Map<String, dynamic>.from(e.value as Map);
      final cur = out['${e.key}'];
      final newer = cur == null ||
          '${v['date']}'.compareTo('${cur['date']}') > 0 ||
          ('${v['date']}' == '${cur['date']}' &&
              (v['rev'] as num) > (cur['rev'] as num));
      if (newer) out['${e.key}'] = v;
    }
    return out;
  }

  /// Registro MTOE-QU-02: una riga per PDF e presentazione registrati, per corso e sottomodulo,
  /// più i piani di laboratorio (data module) con revisione e stato.
  Future<void> _printRegister() async {
    final types = {for (final t in _ref.getCourseTypes()) t.id: t};
    final Map<String, Map<String, dynamic>> register;
    try {
      register = await _register();
    } catch (e) {
      showAppError('Registro non letto: $e');
      return;
    }
    // Le presentazioni hanno la voce `tipo/codice.pptx`, dopo il PDF dello stesso codice.
    final keys = register.entries.map((e) {
      final i = e.key.indexOf('/');
      final c = e.key.substring(i + 1);
      final ppt = c.endsWith('.pptx');
      return (e.key.substring(0, i), ppt ? c.substring(0, c.length - 5) : c, ppt, e.value);
    }).toList()
      ..sort((a, b) => a.$1 != b.$1
          ? a.$1.compareTo(b.$1)
          : a.$2 != b.$2
              ? Conferimento.compareCode(a.$2, b.$2)
              : a.$3 ? 1 : -1);
    String two(int n) => n.toString().padLeft(2, '0');
    final rows = [
      for (final (type, code, ppt, v) in keys)
        () {
          final t = types[type];
          final s = t?.modules
              .expand((m) => m.submodules)
              .where((s) => s.code == code)
              .firstOrNull;
          final d = DateTime.tryParse('${v['date']}');
          return [
            t?.code ?? type,
            '${s == null ? code : '$code ${s.name}'}${ppt ? ' (PPT)' : ''}',
            '${v['rev']}',
            d == null ? '' : '${two(d.day)}/${two(d.month)}/${d.year}',
            '${v['sha256']}',
          ];
        }(),
    ];
    final piani = LabService().getPiani();
    final planRows = [
      for (final t in types.values)
        for (final m in t.modules)
          for (final s in m.submodules)
            for (final k in s.practicalTasks)
              if (piani['${k.id}'] case final p?)
                () {
                  final d = DateTime.tryParse(p.agg);
                  return [
                    LabService.dataModuleCode(
                        LabTaskRef(courseType: t, module: m, submodule: s, task: k),
                        rev: p.rev),
                    'Task ${k.programTaskId} - ${k.name}',
                    '${p.rev}',
                    d == null ? '' : '${two(d.day)}/${two(d.month)}/${d.year}',
                    p.bozza ? 'Bozza' : 'Approvato',
                  ];
                }(),
    ];
    if (rows.isEmpty && planRows.isEmpty) {
      showAppError('Nessun PDF nel registro: carica prima il materiale');
      return;
    }
    await PdfExportService.downloadMaterialRegister(rows,
        who: widget.tm!.fullName, planRows: planRows);
  }

  final _q = TextEditingController();
  // L'istruttore parte dalle sue materie (richiesta utente), può togliere il filtro.
  bool get _onlyMine => widget.instructorId != null && _qp['mie'] != '0';

  /// Desktop: modulo aperto (displayCode, 'altro'); null = griglia dei moduli.
  String? get _mod => _qp['mod'];
  var _pdfOpen = false;

  Widget _photo(String? same, Color color, String label) =>
      CoverPhoto(same, color, label);

  @override
  void dispose() {
    _q.dispose();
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

  Future<void> _openPdf(String title, List<MaterialPdf> v) async {
    _nav('pdf', '1');
    _pdfOpen = true;
    await showPdfViewer(context,
        path: 'materiale/${v.first.type.id}/${v.first.code}.pdf',
        title: '$title · ${v.map((p) => p.type.code).join(' · ')}',
        download: v.any((p) => _canDownload(p.sub)));
    // Chiuso dalla X: si toglie la voce del PDF dalla cronologia. Chiuso dal
    // gesto indietro (_closePdfOnBack) la voce è già andata.
    if (_pdfOpen) webBack();
    _pdfOpen = false;
  }

  /// Indietro con il PDF aperto: l'URL ha perso `pdf`, si chiude il viewer.
  void _closePdfOnBack() {
    if (!_pdfOpen || _qp['pdf'] != null) return;
    _pdfOpen = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    });
  }

  /// Presentazione della versione [v], solo per chi può scaricarla (mai il
  /// frequentatore, l'istruttore solo per le sue materie).
  MaterialPdf? _deck(List<MaterialPdf> v) => v
      .where((p) => _ppt.contains('${p.type.id}/${p.code}') && _canDownload(p.sub))
      .firstOrNull;

  Future<void> _downloadPpt(MaterialPdf p) async {
    showAppInfo('Scarico la presentazione ${p.code}…');
    try {
      final b = await GhDbService()
          .getBinary('materiale/${p.type.id}/${p.code}.pptx');
      await downloadBytes(await pdfCrypt(b), '${p.type.code} ${p.code}.pptx',
          mimeType: 'application/vnd.openxmlformats-officedocument.'
              'presentationml.presentation');
    } catch (e) {
      showAppError('Presentazione non scaricata: $e');
    }
  }

  Widget _chip(IconData icon, String label, VoidCallback onTap) => InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
              border: Border.all(color: kBorder),
              borderRadius: BorderRadius.circular(10)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: kPrimary, size: 16),
              const SizedBox(width: 6),
              Flexible(
                child: Text(label,
                    style: const TextStyle(color: kText, fontSize: 12)),
              ),
            ],
          ),
        ),
      );

  /// Una voce per versione, a capo quando non sta su una riga. Non ActionChip:
  /// ha altezza fissa e taglia la seconda riga.
  Widget _chips(String title, List<List<MaterialPdf>> versions) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final v in versions) ...[
            _chip(Icons.picture_as_pdf_outlined, materialVersionLabel(v),
                () => _openPdf(title, v)),
            if (_deck(v) case final p?)
              _chip(Icons.slideshow_outlined,
                  versions.length == 1 ? 'PPT' : 'PPT ${p.type.code}',
                  () => _downloadPpt(p)),
          ],
        ],
      );

  /// Card cliccabile: con una versione apre il PDF, con più chiede quale.
  Widget _tapCard(String title, List<List<MaterialPdf>> versions, Widget body,
          {EdgeInsets margin = EdgeInsets.zero}) =>
      Card(
        color: kCard,
        margin: margin,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        child: versions.length == 1
            ? InkWell(
                onTap: () => _openPdf(title, versions.single), child: body)
            : PopupMenuButton<List<MaterialPdf>>(
                tooltip: 'Scegli la versione',
                onSelected: (v) => _openPdf(title, v),
                itemBuilder: (_) => [
                  for (final v in versions)
                    PopupMenuItem(
                        value: v, child: Text(materialVersionLabel(v))),
                ],
                child: body,
              ),
      );

  /// Card mobile di un sottomodulo: foto a sinistra, titolo intero e chip
  /// delle versioni a destra (su mobile il testo va a capo, mai tagliato).
  Widget _subTile(MaterialRow r, Color color) {
    final title = r.name.isEmpty ? r.code : '${r.code}  ${r.name}';
    final versions = materialVersions(r.pdfs);
    return _tapCard(
      title,
      versions,
      margin: const EdgeInsets.only(bottom: 8),
      Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                  width: 104,
                  height: 70,
                  child: _photo(versions.first.first.same, color, r.code)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(color: kText, fontSize: 13)),
                  const SizedBox(height: 6),
                  _chips(title, versions),
                ],
              ),
            ),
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
            height: 120,
            child: _photo(versions.first.first.same, color, r.code)),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
          child: Text(title,
              style: const TextStyle(color: kText, fontSize: 13)),
        ),
        const Spacer(),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: _chips(title, versions),
        ),
      ],
    );
    return _tapCard(title, versions, body);
  }

  /// Card in colonne larghe almeno 260 (o [cols] fisse), ogni riga alta
  /// quanto la sua card più lunga: nomi e versioni sempre interi, a capo.
  Widget _rows<T>(List<T> items, Widget Function(T) card,
          {int? cols,
          bool shrink = false,
          EdgeInsets padding = const EdgeInsets.fromLTRB(12, 4, 12, 2)}) =>
      LayoutBuilder(builder: (_, c) {
        final n = cols ?? ((c.maxWidth - 24 + 10) ~/ 270).clamp(1, 99);
        return ListView.builder(
          shrinkWrap: shrink,
          physics: shrink ? const NeverScrollableScrollPhysics() : null,
          padding: padding,
          itemCount: (items.length + n - 1) ~/ n,
          itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = i * n; j < i * n + n; j++) ...[
                    if (j > i * n) const SizedBox(width: 10),
                    Expanded(
                        child: j < items.length
                            ? card(items[j])
                            : const SizedBox()),
                  ],
                ],
              ),
            ),
          ),
        );
      });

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
                  style: const TextStyle(
                      color: kText, fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );

  /// Card dei sottomoduli: griglia su desktop, una per riga su mobile.
  Widget _subs(List<MaterialRow> rows, Color color, bool wide,
          {bool shrink = false}) =>
      wide
          ? _rows(rows, (r) => _subCard(r, color), shrink: shrink)
          : ListView.builder(
              shrinkWrap: shrink,
              physics: shrink ? const NeverScrollableScrollPhysics() : null,
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              itemCount: rows.length,
              itemBuilder: (_, i) => _subTile(rows[i], color),
            );

  /// Card di un modulo: barra del colore, foto della prima copertina, codice
  /// e nome intero a capo.
  Widget _modCard(
          ({
            String key,
            String title,
            String name,
            Color color,
            List<MaterialRow> rows
          }) g,
          bool wide) =>
      Card(
        color: kCard,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        child: InkWell(
          onTap: () => _nav('mod', g.key),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(height: 4, color: g.color),
              SizedBox(height: wide ? 130 : 90, child: _modPhoto(g)),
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
                          style:
                              const TextStyle(color: kTextDim, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _modPhoto(
          ({
            String key,
            String title,
            String name,
            Color color,
            List<MaterialRow> rows
          }) g) =>
      _photo(
        g.rows
            .expand((r) => r.pdfs)
            .map((p) => p.same)
            .whereType<String>()
            .firstOrNull,
        g.color,
        g.title,
      );

  /// Griglia di card per modulo; clic = card dei sottomoduli. La ricerca
  /// testuale mostra i risultati di tutti i moduli, a sezioni. Desktop e
  /// mobile uguali, cambiano solo le misure.
  Widget _cards(List<(ModuleInfo, List<MaterialRow>)> shown,
      List<MaterialPdf> others, bool searching, bool wide) {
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
            _subs(g.rows, g.color, wide, shrink: true),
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
              back: () => _nav('mod', null)),
          Expanded(child: _subs(open.rows, open.color, wide)),
        ],
      );
    }
    // Mobile due per riga.
    return _rows(groups, (g) => _modCard(g, wide),
        cols: wide ? null : 2,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12));
  }

  Widget _list(List<(CourseTypeInfo, List<String>)> data, bool wide) {
    final (modules, other) = groupMaterialByModule([
      for (final e in data)
        if (_type == null || e.$1.id == _type) e,
    ], _same);
    if (modules.isEmpty && other.isEmpty) {
      return _msg('Nessun materiale caricato');
    }
    // Solo la ricerca testuale passa ai risultati di tutti i moduli: «Le mie»,
    // attivo di base per l'istruttore, filtra la griglia dei moduli.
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
    return _cards(shown, others, searching, wide);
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
          _closePdfOnBack();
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
                            _nav('corso', v.isEmpty ? null : v),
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
                        onSelected: (v) => _nav('mie', v ? null : '0'),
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
