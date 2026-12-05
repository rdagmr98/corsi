import 'dart:typed_data';

/// Stub non-web (test su VM): nessuna cache disco.
Future<Uint8List?> binCacheGet(String key) async => null;
Future<void> binCachePut(String key, Uint8List bytes) async {}
Future<void> binCacheDeletePrefix(String prefix) async {}
