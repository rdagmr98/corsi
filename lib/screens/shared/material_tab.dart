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
/// repo dati. Il frequentatore ([attendeeId]) vede solo i tipi dei suoi corsi,
/// gli altri ruoli tutti. Il Training Manager ([tm]) carica i PDF e stampa il
/// registro MTOE-QU-02 (MTOE 2.2): ogni caricamento ne alza la revisione.
/// L'istruttore ([instructorId]) vede tutto e scarica solo le sue materie
/// (griglie AMC), che può anche filtrare; direttore e TM scaricano tutto, il
/// frequentatore niente. Ricerca per codice o titolo nel corso scelto.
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
  late final Future<List<CourseTypeInfo>> _types = _loadTypes();

  Future<List<CourseTypeInfo>> _loadTypes() async {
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
    final dirs = (await GhDbService().listDir('materiale')).toSet();
    return [
      for (final t in _ref.getCourseTypes())
        if ((widget.tm != null || dirs.contains(t.id)) &&
            (visible?.contains(t.id) ?? true))
          t,
    ];
  }

  final _files = <String, Future<List<String>>>{};
  String? _sel;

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

  Future<void> _upload(CourseTypeInfo t) async {
    final bytes = await pickBytesFile(accept: 'application/pdf,.pdf');
    if (bytes == null || !mounted) return;
    if (bytes.length < 5 || String.fromCharCodes(bytes.take(5)) != '%PDF-') {
      showAppError('Il file scelto non è un PDF');
      return;
    }
    final subs = [for (final m in t.modules) ...m.submodules];
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) {
        String? sel;
        return StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
            title: Text('Carica PDF · ${t.code}'),
            content: SizedBox(
              width: wideDialogW(ctx, 520),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Sottomodulo',
                      style: TextStyle(color: kTextDim, fontSize: 12)),
                  const SizedBox(height: 4),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: sel,
                    items: [
                      for (final s in subs)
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
                    style: TextStyle(color: kTextDim, fontSize: 12),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Annulla')),
              FilledButton(
                  onPressed: sel == null ? null : () => Navigator.pop(ctx, sel),
                  child: const Text('Carica')),
            ],
          ),
        );
      },
    );
    if (code == null) return;
    final db = GhDbService();
    final dir = 'materiale/${t.id}';
    final key = '${t.id}/$code';
    try {
      final sha = (await db.fileShas(dir))['$code.pdf'];
      await db.putBinary('$dir/$code.pdf', await pdfCrypt(bytes, encrypt: true),
          'materiale $key', sha: sha);
      final entry = ReferenceService.materialEntry(
          _ref.materialRegister()[key], bytes, DateTime.now(), widget.tm!.id);
      await _ref.saveMaterialEntry(key, entry);
      await NotificationService().notifyMaterialRegister();
      showAppInfo('$code caricato (rev. ${entry['rev']}): '
          'ristampa il registro MTOE-QU-02 e firmalo');
    } catch (e) {
      showAppError('$e'.replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => _files.remove(t.id));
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
  var _onlyMine = false;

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

  bool _match(String code, String name) {
    final q = _q.text.trim().toLowerCase();
    return (!_onlyMine || _mine(code)) &&
        (q.isEmpty ||
            code.toLowerCase().contains(q) ||
            name.toLowerCase().contains(q));
  }

  Future<void> _download(String path, String title) async {
    try {
      await downloadPdf(await pdfCrypt(await GhDbService().getBinary(path)),
          '${title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.pdf');
    } catch (e) {
      showAppError('$e'.replaceFirst('Exception: ', ''));
    }
  }

  Widget _subTile(CourseTypeInfo t, String code, String name) {
    final title = name.isEmpty ? code : '$code $name';
    final path = 'materiale/${t.id}/$code.pdf';
    final dl = _canDownload(code);
    return ListTile(
      dense: true,
      leading:
          const Icon(Icons.picture_as_pdf_outlined, color: kPrimary, size: 20),
      title: Text(
        name.isEmpty ? code : '$code  $name',
        style: const TextStyle(color: kText, fontSize: 13),
      ),
      trailing: dl
          ? IconButton(
              tooltip: 'Scarica il PDF',
              icon: const Icon(Icons.download_outlined,
                  color: kTextDim, size: 20),
              onPressed: () => _download(path, title),
            )
          : const Icon(Icons.chevron_right, color: kTextDim, size: 18),
      onTap: () =>
          showPdfViewer(context, path: path, title: title, download: dl),
    );
  }

  Widget _group({
    required Key key,
    required Widget leading,
    required String title,
    String? subtitle,
    required bool expanded,
    required List<Widget> children,
  }) =>
      Card(
        key: key,
        color: kCard,
        margin: const EdgeInsets.only(bottom: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          initiallyExpanded: expanded,
          leading: leading,
          title:
              Text(title, style: const TextStyle(color: kText, fontSize: 13)),
          subtitle: subtitle == null
              ? null
              : Text(subtitle,
                  style: const TextStyle(color: kTextDim, fontSize: 11)),
          childrenPadding: const EdgeInsets.only(bottom: 6),
          children: children,
        ),
      );

  Widget _list(CourseTypeInfo t) => FutureBuilder<List<String>>(
        future: _files[t.id] ??= GhDbService().listDir('materiale/${t.id}'),
        builder: (context, snap) {
          if (snap.hasError) {
            return _msg('${snap.error}'.replaceFirst('Exception: ', ''));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final (modules, other) = groupMaterial(t.modules, snap.data!);
          if (modules.isEmpty && other.isEmpty) {
            return _msg('Nessun materiale caricato per questo corso');
          }
          final filtering = _onlyMine || _q.text.trim().isNotEmpty;
          final shown = [
            for (final (m, subs) in modules)
              (
                m,
                subs,
                [
                  for (final s in subs)
                    if (_match(s.code, '${s.name} ${m.name}')) s
                ]
              ),
          ]..removeWhere((e) => e.$3.isEmpty);
          final others = [
            for (final c in other)
              if (_match(c, '')) c
          ];
          if (shown.isEmpty && others.isEmpty) {
            return _msg(_onlyMine && _q.text.trim().isEmpty
                ? 'Nessuna tua materia in questo corso'
                : 'Nessun sottomodulo trovato');
          }
          // Con un filtro attivo i gruppi si aprono da soli: la chiave cambia e
          // l'ExpansionTile riparte da initiallyExpanded.
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: [
              for (final (m, subs, hits) in shown)
                _group(
                  key: ValueKey('${t.id}/${m.number}/$filtering'),
                  leading: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: moduleColor(m.number),
                      shape: BoxShape.circle,
                    ),
                  ),
                  title: 'M${m.displayCode}  ${m.name}',
                  subtitle: _groupCount(subs, hits.length, filtering),
                  expanded: filtering || shown.length == 1,
                  children: [for (final s in hits) _subTile(t, s.code, s.name)],
                ),
              if (others.isNotEmpty)
                _group(
                  key: ValueKey('${t.id}/altro/$filtering'),
                  leading: const Icon(Icons.folder_outlined,
                      color: kTextDim, size: 20),
                  title: 'Altro',
                  expanded: filtering,
                  children: [for (final c in others) _subTile(t, c, '')],
                ),
            ],
          );
        },
      );

  /// «12 sottomoduli», «3 di 12» col filtro; all'istruttore anche quanti ne
  /// può scaricare.
  String _groupCount(List<SubmoduleInfo> subs, int hits, bool filtering) {
    final n = subs.length;
    final base = filtering && hits != n
        ? '$hits di $n'
        : n == 1
            ? '1 sottomodulo'
            : '$n sottomoduli';
    if (widget.instructorId == null || _onlyMine) return base;
    final dl = subs.where((s) => _mine(s.code)).length;
    return dl == 0 ? base : '$base · $dl scaricabili';
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<CourseTypeInfo>>(
        future: _types,
        builder: (context, snap) {
          if (snap.hasError) {
            return _msg('${snap.error}'.replaceFirst('Exception: ', ''));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final types = snap.data!;
          if (types.isEmpty) {
            return _msg('Nessun materiale caricato per i tuoi corsi');
          }
          final sel =
              types.firstWhere((t) => t.id == _sel, orElse: () => types.first);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.tm != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        FilledButton.icon(
                          onPressed: () => _upload(sel),
                          icon: const Icon(Icons.upload_file, size: 18),
                          label: Text('Carica PDF ${sel.code}'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _printRegister,
                          icon: const Icon(Icons.print_outlined, size: 18),
                          label: const Text('Stampa registro MTOE-QU-02'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (types.length > 1)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in types)
                        ChoiceChip(
                          label: Text(t.code),
                          tooltip: t.name,
                          selected: t.id == sel.id,
                          onSelected: (_) => setState(() => _sel = t.id),
                        ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Text(
                  sel.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: kText,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _q,
                        onChanged: (_) => setState(() {}),
                        style: const TextStyle(color: kText, fontSize: 13),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Cerca codice, titolo o modulo',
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
                    if (widget.instructorId != null) ...[
                      const SizedBox(width: 8),
                      FilterChip(
                        label: const Text('Le mie materie'),
                        selected: _onlyMine,
                        onSelected: (v) => setState(() => _onlyMine = v),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(child: _list(sel)),
            ],
          );
        },
      );
}
