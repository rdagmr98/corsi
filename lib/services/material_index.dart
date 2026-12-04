import 'dart:convert';
import 'dart:typed_data';

import 'gh_db_service.dart';

/// Materiale del repo dati: per tipo corso i PDF di `materiale/<tipo>/` e,
/// da `materiale/impronte.json` (sha del blob → impronta, lo scrive
/// `sync_corsi.py`), `tipo/file.pdf` → impronta del contenuto. Un PDF
/// ricaricato dall'app ha un altro sha e resta senza impronta.
class MaterialIndex {
  MaterialIndex(this.files, this.same);

  /// tipo corso → nomi dei file.
  final Map<String, List<String>> files;

  /// `tipo/file.pdf` → impronta.
  final Map<String, String> same;

  static Future<MaterialIndex> load() async {
    final db = GhDbService();
    final dirs = await db.listDir('materiale');
    final index = dirs.contains('impronte.json')
        ? db
            .getBinary('materiale/impronte.json')
            .then((b) =>
                (jsonDecode(utf8.decode(b)) as Map).cast<String, String>())
            .catchError((_) => const <String, String>{})
        : Future.value(const <String, String>{});
    final types = [
      for (final d in dirs)
        if (!d.contains('.') && d != 'copertine') d
    ];
    final shas =
        await Future.wait([for (final t in types) db.fileShas('materiale/$t')]);
    final idx = await index;
    final out = MaterialIndex({
      for (var i = 0; i < types.length; i++) types[i]: shas[i].keys.toList()
    }, {
      for (var i = 0; i < types.length; i++)
        for (final MapEntry(:key, :value) in shas[i].entries)
          if (idx[value] case final f?) '${types[i]}/$key': f,
    });
    _cached = Future.value(out);
    return out;
  }

  static Future<MaterialIndex>? _cached;

  /// Per le home: caricato una volta (o dall'ultima apertura del Materiale);
  /// se fallisce le lezioni restano senza foto.
  static Future<MaterialIndex> cached() =>
      _cached ??= load().catchError((_) {
        _cached = null;
        return MaterialIndex(const {}, const {});
      });

  /// PDF del sottomodulo [sub] in uno dei tipi [types]: stesso codice, se no
  /// il primo che ne è una parte (4.1.2 → 4.1.2a). (tipo, codice del file).
  (String, String)? pdfFor(Iterable<String> types, String sub) {
    String norm(String c) => c.replaceAll(RegExp(r'\.(?=[A-Za-z])'), '');
    final n = norm(sub);
    if (n.isEmpty) return null;
    for (final exact in [true, false]) {
      for (final t in types) {
        for (final f in files[t] ?? const <String>[]) {
          if (!f.toLowerCase().endsWith('.pdf')) continue;
          final c = f.substring(0, f.length - 4);
          final nc = norm(c);
          if (exact
              ? nc == n
              : nc.startsWith(n) &&
                  nc.length > n.length &&
                  !RegExp(r'\d').hasMatch(nc[n.length])) {
            return (t, c);
          }
        }
      }
    }
    return null;
  }

  static final _covers = <String, Future<Uint8List?>>{};

  /// Foto di copertina (`materiale/copertine/<impronta>.jpg`); null se manca.
  static Future<Uint8List?> cover(String? same) => same == null
      ? Future.value(null)
      : _covers.putIfAbsent(
          same,
          () => GhDbService()
              .getBinary('materiale/copertine/$same.jpg')
              .then<Uint8List?>((b) => b)
              .catchError((_) => null));
}
