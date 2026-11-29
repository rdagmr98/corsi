// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter

import 'dart:convert';
import 'dart:html' as html;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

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
      script.onError.first.then((_) => throw Exception('pdf.js non caricato')),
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

  JSObject _viewport(JSObject page, double scale) =>
      page.callMethod<JSObject>('getViewport'.toJS, _obj({'scale': scale.toJS}));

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

  void close() => _doc.callMethod<JSAny?>('destroy'.toJS);
}
