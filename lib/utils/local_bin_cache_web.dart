import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

const _cacheName = 'corsi-bin-v1';
const _prefix = '/_corsi_cache/';

Future<JSObject?>? _db;

Future<JSObject?> _open() => _db ??= () async {
      try {
        final caches = globalContext['caches'];
        if (caches == null || caches.isUndefinedOrNull) return null;
        return await (caches as JSObject)
            .callMethod<JSPromise<JSObject>>('open'.toJS, _cacheName.toJS)
            .toDart;
      } catch (_) {
        _db = null;
        return null;
      }
    }();

String _url(String key) => Uri.encodeFull('$_prefix$key');

/// Cache binaria persistente sul dispositivo via Browser Cache Storage
/// (`window.caches`): resiste alla chiusura della webapp/PWA, senza toccare
/// alcun Service Worker. Ogni errore (incognito, HTTP non sicuro, quota piena)
/// degrada silenziosamente a cache miss.
Future<Uint8List?> binCacheGet(String key) async {
  try {
    final cache = await _open();
    if (cache == null) return null;
    final resp = await cache
        .callMethod<JSPromise<JSAny?>>('match'.toJS, _url(key).toJS)
        .toDart;
    if (resp == null || resp.isUndefinedOrNull) return null;
    final buf = await (resp as JSObject)
        .callMethod<JSPromise<JSArrayBuffer>>('arrayBuffer'.toJS)
        .toDart;
    return buf.toDart.asUint8List();
  } catch (_) {
    return null;
  }
}

Future<void> binCachePut(String key, Uint8List bytes) async {
  try {
    final cache = await _open();
    if (cache == null) return;
    final responseCtor = globalContext['Response'] as JSFunction;
    final resp = responseCtor.callAsConstructor<JSObject>(bytes.toJS);
    await cache
        .callMethod<JSPromise<JSAny?>>('put'.toJS, _url(key).toJS, resp)
        .toDart;
  } catch (_) {}
}

/// Rimuove le voci vecchie che iniziano con [prefix] (es. revisione precedente
/// di uno stesso PDF o vecchia scansione MAML dell'utente).
Future<void> binCacheDeletePrefix(String prefix) async {
  try {
    final cache = await _open();
    if (cache == null) return;
    final reqs = (await cache
            .callMethod<JSPromise<JSArray<JSObject>>>('keys'.toJS)
            .toDart)
        .toDart;
    final needle = _url(prefix);
    for (final req in reqs) {
      final url = (req['url'] as JSString).toDart;
      if (url.contains(needle)) {
        await cache.callMethod<JSPromise<JSAny?>>('delete'.toJS, req).toDart;
      }
    }
  } catch (_) {}
}
