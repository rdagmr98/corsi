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
import '../../utils/snackbar.dart';
import '../../widgets/pdf_viewer.dart';

/// Materiale didattico: PDF in `materiale/<tipo corso>/<sottomodulo>.pdf` del
/// repo dati. Il frequentatore ([attendeeId]) vede solo i tipi dei suoi corsi,
/// gli altri ruoli tutti. Il Training Manager ([tm]) carica i PDF e stampa il
/// registro MTOE-QU-02 (MTOE 2.2): ogni caricamento ne alza la revisione.
/// L'istruttore ([instructorId]) vede tutto, con in cima le sue materie (griglie
/// AMC), e scarica solo quelle; direttore e TM scaricano tutto, il
/// frequentatore niente.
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
      await db.putBinary('$dir/$code.pdf', bytes, 'materiale $key', sha: sha);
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

  /// Sottomodulo che l'istruttore è abilitato AMC a insegnare.
  bool _mine(String code) {
    final id = widget.instructorId;
    if (id == null) return false;
    final s = ScheduleService();
    return s.qualifiedInstructorIds(code, 'teoria').contains(id) ||
        s.qualifiedInstructorIds(code, 'pratica').contains(id);
  }

  void _open(CourseTypeInfo t, String code, String title) => showPdfViewer(
        context,
        path: 'materiale/${t.id}/$code.pdf',
        title: title,
        download: widget.attendeeId == null &&
            (widget.instructorId == null || _mine(code)),
      );

  Widget _subTile(CourseTypeInfo t, String code, String name) => ListTile(
        dense: true,
        leading: _mine(code)
            ? const Icon(Icons.star, color: Colors.amber, size: 20)
            : const Icon(Icons.picture_as_pdf_outlined,
                color: kPrimary, size: 20),
        title: Text(
          name.isEmpty ? code : '$code  $name',
          style: const TextStyle(color: kText, fontSize: 13),
        ),
        trailing: const Icon(Icons.chevron_right, color: kTextDim, size: 18),
        onTap: () => _open(t, code, name.isEmpty ? code : '$code $name'),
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
          final mine = [
            for (final (_, subs) in modules)
              for (final s in subs)
                if (_mine(s.code)) s,
          ];
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: [
              if (mine.isNotEmpty)
                Card(
                  color: kCard,
                  margin: const EdgeInsets.only(bottom: 6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: const BorderSide(color: Colors.amber),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ExpansionTile(
                    initiallyExpanded: true,
                    leading:
                        const Icon(Icons.star, color: Colors.amber, size: 20),
                    title: const Text(
                      'Le mie materie',
                      style: TextStyle(
                          color: kText,
                          fontSize: 13,
                          fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      mine.length == 1
                          ? '1 sottomodulo, scaricabile'
                          : '${mine.length} sottomoduli, scaricabili',
                      style: const TextStyle(color: kTextDim, fontSize: 11),
                    ),
                    childrenPadding: const EdgeInsets.only(bottom: 6),
                    children: [
                      for (final s in mine) _subTile(t, s.code, s.name)
                    ],
                  ),
                ),
              for (final (m, subs) in modules)
                Card(
                  color: kCard,
                  margin: const EdgeInsets.only(bottom: 6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ExpansionTile(
                    initiallyExpanded: modules.length == 1,
                    leading: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: moduleColor(m.number),
                        shape: BoxShape.circle,
                      ),
                    ),
                    title: Text(
                      'M${m.displayCode}  ${m.name}',
                      style: const TextStyle(color: kText, fontSize: 13),
                    ),
                    subtitle: Text(
                      subs.length == 1
                          ? '1 sottomodulo'
                          : '${subs.length} sottomoduli',
                      style: const TextStyle(color: kTextDim, fontSize: 11),
                    ),
                    childrenPadding: const EdgeInsets.only(bottom: 6),
                    children: [
                      for (final s in subs) _subTile(t, s.code, s.name)
                    ],
                  ),
                ),
              if (other.isNotEmpty)
                Card(
                  color: kCard,
                  margin: const EdgeInsets.only(bottom: 6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ExpansionTile(
                    leading: const Icon(Icons.folder_outlined,
                        color: kTextDim, size: 20),
                    title: const Text(
                      'Altro',
                      style: TextStyle(color: kText, fontSize: 13),
                    ),
                    childrenPadding: const EdgeInsets.only(bottom: 6),
                    children: [for (final c in other) _subTile(t, c, '')],
                  ),
                ),
            ],
          );
        },
      );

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
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: types.length == 1
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          sel.name,
                          style: const TextStyle(
                            color: kText,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    : Wrap(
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
              Expanded(child: _list(sel)),
            ],
          );
        },
      );
}
