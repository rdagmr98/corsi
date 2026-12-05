import 'dart:convert';
import 'dart:typed_data';

import '../utils/local_bin_cache.dart';
import 'gh_db_service.dart';

/// Materiale del repo dati: per tipo corso i PDF di `materiale/<tipo>/`,
/// i loro sha git (per la cache locale dei PDF) e, da `materiale/impronte.json`,
/// `tipo/file.pdf` → impronta del contenuto. Un PDF ricaricato dall'app ha un
/// altro sha e resta senza impronta.
class MaterialIndex {
  MaterialIndex(this.files, this.same, [this.shas = const {}]);

  /// tipo corso → nomi dei file.
  final Map<String, List<String>> files;

  /// `tipo/file.pdf` → impronta.
  final Map<String, String> same;

  /// `materiale/<tipo>/<file>.pdf` → sha del blob git (chiave cache PDF).
  final Map<String, String> shas;

  static const _indexCacheKey = 'index/material.json';

  static MaterialIndex? _current;
  static Future<MaterialIndex>? _cached;
  static Future<MaterialIndex>? _inFlightRemote;

  /// Indice già caricato in memoria, se presente.
  static MaterialIndex? get current => _current;

  /// Sha noto in memoria per [path] (`materiale/<tipo>/<file>.pdf`).
  static String? shaOf(String path) => _current?.shas[path];

  String _encode() => jsonEncode({'files': files, 'same': same, 'shas': shas});

  static MaterialIndex? _decode(Uint8List? bytes) {
    if (bytes == null) return null;
    try {
      final j = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      final rawFiles = (j['files'] as Map? ?? const {});
      return MaterialIndex(
        {
          for (final e in rawFiles.entries)
            e.key as String: List<String>.from(e.value as List),
        },
        Map<String, String>.from(j['same'] as Map? ?? const {}),
        Map<String, String>.from(j['shas'] as Map? ?? const {}),
      );
    } catch (_) {
      return null;
    }
  }

  /// Carica l'indice fresco da GitHub e aggiorna la cache locale persistente.
  static Future<MaterialIndex> load() => _inFlightRemote ??= () async {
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
        final shas = await Future.wait(
            [for (final t in types) db.fileShas('materiale/$t')]);
        final idx = await index;
        final out = MaterialIndex(
          {
            for (var i = 0; i < types.length; i++)
              types[i]: shas[i].keys.toList()
          },
          {
            for (var i = 0; i < types.length; i++)
              for (final MapEntry(:key, :value) in shas[i].entries)
                if (idx[value] case final f?) '${types[i]}/$key': f,
          },
          {
            for (var i = 0; i < types.length; i++)
              for (final MapEntry(:key, :value) in shas[i].entries)
                'materiale/${types[i]}/$key': value,
          },
        );
        _current = out;
        _cached = Future.value(out);
        await binCachePut(_indexCacheKey, Uint8List.fromList(utf8.encode(out._encode())));
        return out;
      }().whenComplete(() => _inFlightRemote = null);

  /// Restituisce subito l'indice dalla RAM o dalla cache disco (se già visitato),
  /// e avvia un aggiornamento silenzioso da GitHub: se cambia qualcosa chiama
  /// [onUpdate] col nuovo indice.
  static Future<MaterialIndex> cached({
    void Function(MaterialIndex fresh)? onUpdate,
  }) {
    if (_cached != null) return _cached!;
    return _cached = () async {
      final local = _decode(await binCacheGet(_indexCacheKey));
      if (local != null) {
        _current = local;
        final localSig = local._encode();
        // Refresh in background senza bloccare l'apertura dell'app.
        load().then((fresh) {
          if (fresh._encode() != localSig) onUpdate?.call(fresh);
        }).catchError((_) {});
        return local;
      }
      return load().catchError((_) {
        _cached = null;
        return MaterialIndex(const {}, const {});
      });
    }();
  }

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
  static final _coverMem = <String, Uint8List>{};

  /// Copertina già decodificata in RAM (evita flash del FutureBuilder).
  static Uint8List? coverSync(String? same) =>
      same == null ? null : _coverMem[same];

  /// Foto di copertina (`materiale/copertine/<impronta>.jpg`), con cache disco
  /// immutabile per impronta; null se manca.
  static Future<Uint8List?> cover(String? same) => same == null
      ? Future.value(null)
      : _covers.putIfAbsent(same, () async {
          final key = 'cover/$same.jpg';
          final hit = await binCacheGet(key);
          if (hit != null) {
            _coverMem[same] = hit;
            return hit;
          }
          try {
            final bytes =
                await GhDbService().getBinary('materiale/copertine/$same.jpg');
            _coverMem[same] = bytes;
            await binCachePut(key, bytes);
            return bytes;
          } catch (_) {
            // Non bloccare la cache su un errore di rete temporaneo.
            _covers.remove(same);
            return null;
          }
        });
}
