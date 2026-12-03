// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter

import 'dart:convert';
import 'dart:html' as html;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

Future<void>? _pdfJs;

/// pdf.js (web/pdfjs/, v3.11.174) caricato alla prima apertura. `define`
/// nascosto durante il caricamento: con un loader AMD (build di debug)
/// pdf.js non esporrebbe `window.pdfjsLib`.
Future<void> _loadPdfJs() => _pdfJs ??= () async {
      final define = globalContext['define'];
      globalContext['define'] = null;
      final script = html.ScriptElement()..src = 'pdfjs/pdf.min.js';
      html.document.head!.append(script);
      try {
        await Future.any([
          script.onLoad.first,
          script.onError.first
              .then((_) => throw Exception('pdf.js non caricato')),
        ]);
      } catch (_) {
        _pdfJs = null;
        rethrow;
      } finally {
        globalContext['define'] = define;
      }
      final lib = globalContext['pdfjsLib'] as JSObject;
      (lib['GlobalWorkerOptions'] as JSObject)['workerSrc'] =
          'pdfjs/pdf.worker.min.js'.toJS;
    }();

JSObject _obj(Map<String, JSAny?> m) {
  final o = JSObject();
  m.forEach((k, v) => o[k] = v);
  return o;
}

double _num(JSObject o, String k) => (o[k] as JSNumber).toDartDouble;

/// PDF del materiale cifrati in corsi-data: IV di 16 byte + AES-256-CBC
/// PKCS7, chiave `PDF_KEY` (64 hex, secret della build). Web Crypto, quindi
/// fuori dal thread della UI. Un PDF in chiaro (`%PDF`) passa invariato.
Future<Uint8List> pdfCrypt(Uint8List data, {bool encrypt = false}) async {
  if (!encrypt && data.length > 4 && String.fromCharCodes(data, 0, 4) == '%PDF') {
    return data;
  }
  const hex = String.fromEnvironment('PDF_KEY');
  if (hex.length != 64) {
    // ponytail: build senza chiave, il caricamento resta in chiaro.
    if (encrypt) return data;
    throw Exception('Chiave del materiale mancante');
  }
  final raw = Uint8List.fromList([
    for (var i = 0; i < 64; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)
  ]);
  final op = encrypt ? 'encrypt' : 'decrypt';
  final subtle = (globalContext['crypto'] as JSObject)['subtle'] as JSObject;
  final key = await subtle.callMethodVarArgs<JSPromise<JSObject>>(
      'importKey'.toJS, [
    'raw'.toJS,
    raw.toJS,
    'AES-CBC'.toJS,
    false.toJS,
    [op.toJS].toJS,
  ]).toDart;
  final rnd = math.Random.secure();
  final iv = encrypt
      ? Uint8List.fromList([for (var i = 0; i < 16; i++) rnd.nextInt(256)])
      : data.sublist(0, 16);
  final out = await subtle.callMethodVarArgs<JSPromise<JSArrayBuffer>>(
      op.toJS, [
    _obj({'name': 'AES-CBC'.toJS, 'iv': iv.toJS}),
    key,
    (encrypt ? data : data.sublist(16)).toJS,
  ]).toDart;
  final res = out.toDart.asUint8List();
  return encrypt ? Uint8List.fromList([...iv, ...res]) : res;
}

/// Documento pdf.js aperto; [close] libera il worker.
class PdfDoc {
  PdfDoc._(this._doc);
  final JSObject _doc;

  static Future<PdfDoc> open(Uint8List pdf) async {
    await _loadPdfJs();
    final lib = globalContext['pdfjsLib'] as JSObject;
    // Copia: pdf.js trasferisce il buffer al worker e lo svuota.
    final task = lib.callMethod<JSObject>(
      'getDocument'.toJS,
      _obj({'data': Uint8List.fromList(pdf).toJS}),
    );
    return PdfDoc._(await (task['promise'] as JSPromise<JSObject>).toDart);
  }

  int get pages => _num(_doc, 'numPages').toInt();

  Future<JSObject> _page(int i) =>
      _doc.callMethod<JSPromise<JSObject>>('getPage'.toJS, i.toJS).toDart;

  JSObject _viewport(JSObject page, double scale) => page.callMethod<JSObject>(
      'getViewport'.toJS, _obj({'scale': scale.toJS}));

  /// Altezza/larghezza della pagina [i] (da 1).
  Future<double> aspect(int i) async {
    final vp = _viewport(await _page(i), 1);
    return _num(vp, 'height') / _num(vp, 'width');
  }

  /// Pagina [i] (da 1) come JPEG larga [width] px (1800 = circa 220 dpi su A4).
  Future<Uint8List> jpeg(int i, {double width = 1800}) async {
    final page = await _page(i);
    final vp = _viewport(page, width / _num(_viewport(page, 1), 'width'));
    final canvas = (globalContext['document'] as JSObject)
        .callMethod<JSObject>('createElement'.toJS, 'canvas'.toJS);
    canvas['width'] = _num(vp, 'width').ceil().toJS;
    canvas['height'] = _num(vp, 'height').ceil().toJS;
    final ctx = canvas.callMethod<JSObject>('getContext'.toJS, '2d'.toJS);
    final render = page.callMethod<JSObject>(
      'render'.toJS,
      _obj({'canvasContext': ctx, 'viewport': vp}),
    );
    await (render['promise'] as JSPromise).toDart;
    final url = canvas
        .callMethod<JSString>('toDataURL'.toJS, 'image/jpeg'.toJS, 0.92.toJS)
        .toDart;
    return base64Decode(url.split(',').last);
  }

  /// Segnalibri del PDF in ordine: titolo, pagina (da 1), livello.
  Future<List<PdfMark>> outline() async {
    final out = <PdfMark>[];
    Future<void> walk(JSAny? items, int level) async {
      if (items == null) return;
      for (final it in (items as JSArray<JSObject>).toDart) {
        try {
          var dest = it['dest'];
          if (dest.isA<JSString>()) {
            dest = await _doc
                .callMethod<JSPromise<JSAny?>>('getDestination'.toJS, dest)
                .toDart;
          }
          final ref = (dest as JSArray<JSAny?>).toDart.first;
          final page = ref.isA<JSNumber>()
              ? (ref as JSNumber).toDartInt
              : (await _doc
                      .callMethod<JSPromise<JSNumber>>('getPageIndex'.toJS, ref)
                      .toDart)
                  .toDartInt;
          out.add((
            title: (it['title'] as JSString).toDart.trim(),
            page: page + 1,
            level: level,
          ));
        } catch (_) {
          // Destinazione esterna o rotta: il segnalibro si salta.
        }
        await walk(it['items'], level + 1);
      }
    }

    await walk(
        await _doc.callMethod<JSPromise<JSAny?>>('getOutline'.toJS).toDart, 0);
    return out;
  }

  /// Testi della pagina [i] (da 1), ognuno col suo rettangolo in frazioni
  /// della pagina (0-1, origine in alto a sinistra).
  Future<List<(String, Rect)>> textItems(int i) async {
    final page = await _page(i);
    final vp = _viewport(page, 1);
    final w = _num(vp, 'width'), h = _num(vp, 'height');
    List<double> nums(JSAny? a) =>
        [for (final v in (a as JSArray<JSNumber>).toDart) v.toDartDouble];
    final m = nums(vp['transform']);
    Offset pt(double x, double y) => Offset(
        (m[0] * x + m[2] * y + m[4]) / w, (m[1] * x + m[3] * y + m[5]) / h);
    final tc = await page
        .callMethod<JSPromise<JSObject>>('getTextContent'.toJS)
        .toDart;
    final out = <(String, Rect)>[];
    for (final it in (tc['items'] as JSArray<JSObject>).toDart) {
      final s = it['str'];
      if (s == null || (s as JSString).toDart.trim().isEmpty) continue;
      final t = nums(it['transform']);
      out.add((
        s.toDart,
        Rect.fromPoints(pt(t[4], t[5]),
            pt(t[4] + _num(it, 'width'), t[5] + _num(it, 'height'))),
      ));
    }
    return out;
  }

  /// Animazioni della pagina [i] (da 1): WebP/GIF allegati con un'annotazione
  /// FileAttachment sopra la figura (`\figura` del materiale CAAE con
  /// `img/<nome>.webp` accanto), ognuno con la sua area in frazioni della
  /// pagina come [textItems].
  Future<List<(Uint8List, Rect)>> animations(int i) async {
    final page = await _page(i);
    final vp = _viewport(page, 1);
    final w = _num(vp, 'width'), h = _num(vp, 'height');
    final anns = await page
        .callMethod<JSPromise<JSArray<JSObject>>>('getAnnotations'.toJS)
        .toDart;
    final out = <(Uint8List, Rect)>[];
    for (final a in anns.toDart) {
      final f = a['file'];
      if (f == null || !f.isA<JSObject>()) continue;
      final name = ((f as JSObject)['filename'] as JSString?)?.toDart ?? '';
      if (!RegExp(r'\.(webp|gif)$', caseSensitive: false).hasMatch(name))
        continue;
      final r = [
        for (final v in (vp.callMethod<JSArray<JSNumber>>(
                'convertToViewportRectangle'.toJS, a['rect']))
            .toDart)
          v.toDartDouble
      ];
      out.add((
        (f['content'] as JSUint8Array).toDart,
        Rect.fromPoints(Offset(r[0] / w, r[1] / h), Offset(r[2] / w, r[3] / h)),
      ));
    }
    return out;
  }

  void close() => _doc.callMethod<JSAny?>('destroy'.toJS);
}

typedef PdfMark = ({String title, int page, int level});
