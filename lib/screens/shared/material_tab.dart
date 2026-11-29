import 'package:flutter/material.dart';

import '../../models/reference_models.dart';
import '../../services/course_service.dart';
import '../../services/gh_db_service.dart';
import '../../services/reference_service.dart';
import '../../theme.dart';
import '../../widgets/pdf_viewer.dart';

/// Materiale didattico: PDF in `materiale/<tipo corso>/<sottomodulo>.pdf` del
/// repo dati. Il frequentatore ([attendeeId]) vede solo i tipi dei suoi corsi,
/// gli altri ruoli tutti.
class MaterialTab extends StatefulWidget {
  const MaterialTab({super.key, this.attendeeId});

  final String? attendeeId;

  @override
  State<MaterialTab> createState() => _MaterialTabState();
}

class _MaterialTabState extends State<MaterialTab> {
  final _ref = ReferenceService();
  late final Future<List<CourseTypeInfo>> _types = () async {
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
        if (dirs.contains(t.id) && (visible?.contains(t.id) ?? true)) t,
    ];
  }();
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

  void _open(CourseTypeInfo t, String code, String title) => showPdfViewer(
        context,
        path: 'materiale/${t.id}/$code.pdf',
        title: title,
      );

  Widget _subTile(CourseTypeInfo t, String code, String name) => ListTile(
        dense: true,
        leading: const Icon(Icons.picture_as_pdf_outlined,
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
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: [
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
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: double.infinity),
              child: Column(
                children: [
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
                                  onSelected: (_) =>
                                      setState(() => _sel = t.id),
                                ),
                            ],
                          ),
                  ),
                  Expanded(child: _list(sel)),
                ],
              ),
            ),
          );
        },
      );
}
