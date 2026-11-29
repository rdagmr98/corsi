import 'dart:async';
import 'dart:html' as html;
import 'dart:typed_data';

Future<void> downloadBytes(
  Uint8List bytes,
  String filename, {
  String mimeType = 'application/octet-stream',
}) async {
  final blob = html.Blob([bytes], mimeType);
  final url = html.Url.createObjectUrlFromBlob(blob);
  html.AnchorElement(href: url)
    ..setAttribute('download', filename)
    ..click();
  html.Url.revokeObjectUrl(url);
}

/// Apre il selettore file del browser e restituisce il testo del file scelto.
/// ponytail: se l'utente annulla il future non si completa mai (il browser non
/// lo segnala); innocuo, nessuno resta in attesa con la UI bloccata.
Future<String?> pickTextFile({String accept = '.json'}) async =>
    await _pick(accept, false) as String?;

/// Come [pickTextFile], ma il contenuto binario (es. uno zip).
Future<Uint8List?> pickBytesFile({String accept = '.zip'}) async {
  final r = await _pick(accept, true);
  return r is ByteBuffer ? r.asUint8List() : r as Uint8List?;
}

Future<Object?> _pick(String accept, bool bytes) {
  final done = Completer<Object?>();
  final input = html.FileUploadInputElement()..accept = accept;
  input.onChange.listen((_) {
    final files = input.files;
    if (files == null || files.isEmpty) return done.complete(null);
    final reader = html.FileReader();
    reader.onLoadEnd.listen((_) => done.complete(reader.result));
    reader.onError.listen((_) => done.completeError('lettura del file non riuscita'));
    bytes ? reader.readAsArrayBuffer(files.first) : reader.readAsText(files.first);
  });
  input.click();
  return done.future;
}
