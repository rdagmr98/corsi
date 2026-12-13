import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

import '../services/gh_db_service.dart';
import '../services/material_index.dart';
import '../theme.dart';
import '../utils/file_download.dart';
import '../utils/pdfjs.dart';
import 'pinch_zoom.dart';

/// PDF del repo dati ([path]) a tutto schermo: le pagine si disegnano man mano
/// che si scorre, zoom solo sulle pagine (pulsanti, due dita, doppio tocco,
/// Ctrl+rotella).
/// Indice e ricerca in un pannello: fisso a sinistra su desktop, a scomparsa
/// su mobile. Schermo nero quando una cattura è probabile (vedi [_veil]);
/// [download] mostra il pulsante per scaricare il PDF.
Future<void> showPdfViewer(
  BuildContext context, {
  required String path,
  required String title,
  bool download = false,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => Dialog.fullscreen(
      child: _PdfViewer(path: path, title: title, download: download),
    ),
  );
}

class _PdfViewer extends StatefulWidget {
  const _PdfViewer({
    required this.path,
    required this.title,
    required this.download,
  });

  final String path;
  final String title;
  final bool download;

  @override
  State<_PdfViewer> createState() => _PdfViewerState();
}

const _zooms = [1.0, 1.5, 2.0, 3.0, 4.0];

typedef _Hit = ({int page, String text, Rect rect});

class _PdfViewerState extends State<_PdfViewer>
    with SingleTickerProviderStateMixin {
  /// Documento e rapporto altezza/larghezza di ogni pagina (layout stabile
  /// prima del disegno, serve anche al numero di pagina). I byte cifrati sono
  /// messi in cache locale per sha git: dalla seconda apertura parte subito.
  late final Future<Uint8List> _bytes = () async {
    final sha = MaterialIndex.shaOf(widget.path) ??
        (await MaterialIndex.cached()).shas[widget.path];
    final raw = sha != null && sha.isNotEmpty
        ? await GhDbService().getBinaryCached(widget.path, sha: sha)
        : await GhDbService().getBinary(widget.path);
    return pdfCrypt(raw);
  }();
  late final Future<(PdfDoc, List<double>)> _doc = () async {
    final doc = await PdfDoc.open(await _bytes);
    return (
      doc,
      await Future.wait([for (var i = 1; i <= doc.pages; i++) doc.aspect(i)]),
    );
  }();
  late final Future<List<PdfMark>> _outline =
      _doc.then((d) => d.$1.outline()).catchError((_) => <PdfMark>[]);

  // ponytail: tiene in memoria tutte le pagine già viste (~0,4 MB l'una),
  // cache a finestra se i PDF superano le 100 pagine.
  final _jpegs = <int, Future<Uint8List>>{};
  final _anims = <int, Future<List<(Uint8List, Rect)>>>{};
  final _scroll = ScrollController();
  final _hscroll = ScrollController();
  final _area = GlobalKey();
  final _scaffold = GlobalKey<ScaffoldState>();
  late final _tabs = TabController(length: 2, vsync: this);
  final _query = TextEditingController();
  var _scale = 1.0;
  double? _wantX, _wantY; // scorrimento da applicare dopo il cambio di zoom
  // Due dita: l'ingrandimento si vede subito come trasformazione e diventa
  // zoom vero (pagine ridisegnate) quando si staccano.
  final _ptrs = <int, Offset>{};
  double? _pinch0;
  var _pinchK = 1.0;
  var _focal = Offset.zero;
  // Doppio tocco (solo dita): 2x sul punto, di nuovo = 1x.
  var _multi = false;
  Offset _downPos = Offset.zero, _tapPos = Offset.infinite;
  Duration _downTime = Duration.zero, _tapTime = Duration.zero;
  var _page = 1;
  var _pw = 0.0;
  var _panel = true; // solo desktop
  List<double> _aspects = const [];

  // Ricerca: testi estratti una volta sola alla prima ricerca.
  Future<List<List<(String, Rect)>>>? _textsF;
  List<List<(String, Rect)>>? _texts;
  Timer? _debounce;
  var _busy = false;
  var _hl = ''; // testo cercato (minuscolo), evidenziato nelle pagine
  List<_Hit> _hits = const [];

  // Deterrenti, in cattura sulla finestra prima di Flutter: Ctrl+rotella e
  // Ctrl +/-/0 ingrandiscono le pagine e non la finestra; Ctrl+P/S e il menu
  // del tasto destro non fanno nulla.
  late final _guards = <String, JSFunction>{
    'wheel': ((JSObject e) {
      if (!_ctrl(e)) return;
      _stop(e);
      final box = _area.currentContext?.findRenderObject() as RenderBox?;
      _setScale(
        _scale * math.exp(-(e['deltaY'] as JSNumber).toDartDouble / 300),
        box?.globalToLocal(Offset((e['clientX'] as JSNumber).toDartDouble,
            (e['clientY'] as JSNumber).toDartDouble)),
      );
    }).toJS,
    'keydown': ((JSObject e) {
      if (_winKey(e)) _hide(1500);
      if (!_ctrl(e)) return;
      final k = (e['key'] as JSString).toDart.toLowerCase();
      if (!const {'+', '=', '-', '_', '0', 'p', 's'}.contains(k)) return;
      _stop(e);
      if (k == '+' || k == '=') _step(1);
      if (k == '-' || k == '_') _step(-1);
      if (k == '0') _setScale(1);
    }).toJS,
    'contextmenu': ((JSObject e) => _stop(e)).toJS,
    'keyup': ((JSObject e) {
      if ((e['key'] as JSString?)?.toDart != 'PrintScreen') return;
      // Stamp di Windows: la cattura negli appunti è già fatta, la si svuota.
      _hide(1500);
      ((globalContext['navigator'] as JSObject?)?['clipboard'] as JSObject?)
          ?.callMethod<JSPromise?>('writeText'.toJS, ''.toJS)
          ?.toDart
          .ignore();
    }).toJS,
    // Solo la finestra: in cattura arrivano anche blur/focus dei campi interni.
    'blur': ((JSObject e) {
      if (_isWindow(e)) _hide();
    }).toJS,
    'focus': ((JSObject e) {
      if (_isWindow(e)) _show(300);
    }).toJS,
    'visibilitychange': ((JSObject e) {
      final doc = globalContext['document'] as JSObject;
      if ((doc['hidden'] as JSBoolean).toDart) _hide();
    }).toJS,
  };

  // Velo nero su tutto quando una cattura è probabile: finestra senza fuoco
  // (strumento di cattura, altra app, cambio scheda), tasto Win/Cmd premuto
  // (Win+Shift+S, Win+Alt+R, Cmd+Shift+3/4/5), Stamp. Si toglie [ms] dopo, e
  // solo se la finestra ha di nuovo il fuoco (altrimenti ci pensa 'focus').
  // ponytail: sul web è il massimo; tasti fisici del telefono, registrazioni
  // già avviate e fotocamera non si vedono, serve un'app con FLAG_SECURE.
  var _veil = false;
  Timer? _unveil;

  void _hide([int? ms]) {
    if (!_veil) setState(() => _veil = true);
    _show(ms);
  }

  /// Toglie il velo dopo [ms] (null: mai), solo se la finestra ha il fuoco.
  void _show(int? ms) {
    _unveil?.cancel();
    if (ms == null) return;
    _unveil = Timer(Duration(milliseconds: ms), () {
      final focused = (globalContext['document'] as JSObject)
          .callMethod<JSBoolean>('hasFocus'.toJS)
          .toDart;
      if (mounted && _veil && focused) setState(() => _veil = false);
    });
  }

  static bool _winKey(JSObject e) =>
      const {'Meta', 'OS'}.contains((e['key'] as JSString?)?.toDart);

  static bool _isWindow(JSObject e) =>
      e['target'].strictEquals(globalContext).toDart;

  static bool _ctrl(JSObject e) =>
      (e['ctrlKey'] as JSBoolean).toDart || (e['metaKey'] as JSBoolean).toDart;

  static void _stop(JSObject e) {
    e.callMethod<JSAny?>('preventDefault'.toJS);
    e.callMethod<JSAny?>('stopImmediatePropagation'.toJS);
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_trackPage);
    PinchZoom.locks.value++;
    final opts = JSObject()
      ..['capture'] = true.toJS
      ..['passive'] = false.toJS;
    _guards.forEach((t, fn) => globalContext.callMethod<JSAny?>(
        'addEventListener'.toJS, t.toJS, fn, opts));
  }

  @override
  void dispose() {
    _guards.forEach((t, fn) => globalContext.callMethod<JSAny?>(
        'removeEventListener'.toJS, t.toJS, fn, true.toJS));
    PinchZoom.locks.value--;
    _doc.then((d) => d.$1.close(), onError: (_) {});
    _scroll.dispose();
    _hscroll.dispose();
    _tabs.dispose();
    _query.dispose();
    _debounce?.cancel();
    _unveil?.cancel();
    super.dispose();
  }

  double _height(int i) => _pw * _aspects[i] + 16;

  void _trackPage() {
    final y = _scroll.offset + _scroll.position.viewportDimension / 3;
    var top = 0.0, p = 0;
    while (p < _aspects.length - 1 && top + _height(p) <= y) {
      top += _height(p++);
    }
    if (p + 1 != _page) setState(() => _page = p + 1);
  }

  /// Zoom [s] (1-4) tenendo fermo il punto [focal] dell'area delle pagine
  /// (default: centro in alto). Lo scorrimento si corregge dopo il layout.
  void _setScale(double s, [Offset? focal]) {
    s = s.clamp(1.0, 4.0);
    if ((s - _scale).abs() < 1e-3) return;
    final k = s / _scale;
    final f = focal ?? Offset.zero;
    final first = _wantY == null;
    final y = _wantY ?? (_scroll.hasClients ? _scroll.offset : 0.0);
    final x = _wantX ?? (_hscroll.hasClients ? _hscroll.offset : 0.0);
    _wantY = (y + f.dy) * k - f.dy;
    _wantX = (x + f.dx) * k - f.dx;
    setState(() => _scale = s);
    if (!first) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final (c, v) in [(_scroll, _wantY), (_hscroll, _wantX)]) {
        if (c.hasClients) c.jumpTo(v!.clamp(0, c.position.maxScrollExtent));
      }
      _wantX = _wantY = null;
    });
  }

  void _step(int dir) => _setScale(dir > 0
      ? _zooms.firstWhere((z) => z > _scale + .01, orElse: () => _scale)
      : _zooms.lastWhere((z) => z < _scale - .01, orElse: () => 1));

  double _dist() {
    final p = _ptrs.values.take(2).toList();
    return (p[0] - p[1]).distance;
  }

  void _down(PointerDownEvent e) {
    _ptrs[e.pointer] = e.localPosition;
    _multi = _ptrs.length > 1;
    if (!_multi) {
      _downPos = e.localPosition;
      _downTime = e.timeStamp;
    }
    if (_ptrs.length != 2) return;
    final p = _ptrs.values.toList();
    setState(() {
      _pinch0 = math.max(_dist(), 1);
      _focal = (p[0] + p[1]) / 2;
    });
  }

  void _move(PointerMoveEvent e) {
    if (!_ptrs.containsKey(e.pointer)) return;
    _ptrs[e.pointer] = e.localPosition;
    if (_pinch0 != null && _ptrs.length >= 2) {
      setState(
          () => _pinchK = (_dist() / _pinch0!).clamp(1 / _scale, 4 / _scale));
    }
  }

  void _up(PointerEvent e) {
    _ptrs.remove(e.pointer);
    if (e is PointerUpEvent && _ptrs.isEmpty) _tap(e);
    if (_pinch0 == null || _ptrs.length >= 2) return;
    final k = _pinchK;
    setState(() {
      _pinch0 = null;
      _pinchK = 1;
    });
    _setScale(_scale * k, _focal);
  }

  /// Ultimo dito staccato: se è il secondo tocco rapido vicino al primo,
  /// alterna 2x sul punto / 1x. Col mouse niente (ci sono Ctrl+rotella e +/-).
  void _tap(PointerUpEvent e) {
    final p = e.localPosition;
    if (_multi ||
        e.kind != PointerDeviceKind.touch ||
        e.timeStamp - _downTime > const Duration(milliseconds: 250) ||
        (p - _downPos).distance > 20) {
      return;
    }
    if (e.timeStamp - _tapTime < const Duration(milliseconds: 300) &&
        (p - _tapPos).distance < 40) {
      _tapPos = Offset.infinite;
      _setScale(_scale > 1.01 ? 1 : 2, p);
    } else {
      _tapPos = p;
      _tapTime = e.timeStamp;
    }
  }

  /// Porta in vista la pagina [p] (da 0), all'altezza [frac] della pagina.
  void _go(int p, [double frac = 0, bool close = true]) {
    if (close) _scaffold.currentState?.closeDrawer();
    if (!_scroll.hasClients || p >= _aspects.length) return;
    var y = 8 + frac * _pw * _aspects[p] - (frac > 0 ? 120 : 0);
    for (var k = 0; k < p; k++) {
      y += _height(k);
    }
    _scroll.jumpTo(y.clamp(0, _scroll.position.maxScrollExtent));
  }

  Future<void> _search(PdfDoc doc, String q) async {
    q = q.trim().toLowerCase();
    if (q.length < 2) {
      setState(() {
        _busy = false;
        _hl = '';
        _hits = const [];
      });
      return;
    }
    setState(() => _busy = true);
    final texts = _texts ??= await (_textsF ??=
        Future.wait([for (var i = 1; i <= doc.pages; i++) doc.textItems(i)]));
    // ponytail: confronto per blocco di testo (cella, riga): un termine
    // spezzato su due blocchi non si trova.
    final hits = <_Hit>[
      for (var p = 0; p < texts.length; p++)
        for (final (s, r) in texts[p])
          if (s.toLowerCase().contains(q))
            (page: p, text: _line(texts[p], r), rect: r),
    ];
    if (!mounted || _query.text.trim().toLowerCase() != q) return;
    setState(() {
      _busy = false;
      _hl = q;
      _hits = hits;
    });
    // Pannello aperto: su mobile l'elenco resta visibile.
    if (hits.isNotEmpty) _go(hits.first.page, hits.first.rect.top, false);
  }

  /// Testo della riga di [r] (stessa altezza), da sinistra a destra.
  static String _line(List<(String, Rect)> items, Rect r) {
    final tol = math.max(r.height / 2, 0.003);
    final row = [
      for (final e in items)
        if ((e.$2.center.dy - r.center.dy).abs() < tol) e,
    ]..sort((a, b) => a.$2.left.compareTo(b.$2.left));
    return row.map((e) => e.$1.trim()).join('  ');
  }

  static String _pagesWord(int n) => n == 1 ? '1 pagina' : '$n pagine';

  Widget _pageImage(PdfDoc doc, int i) => FutureBuilder<Uint8List>(
        future: _jpegs[i] ??= doc.jpeg(i + 1),
        builder: (_, s) => s.hasData
            ? Image.memory(s.data!, fit: BoxFit.fill, gaplessPlayback: true)
            : ColoredBox(
                color: Colors.white,
                child: s.hasError
                    ? const Icon(Icons.broken_image_outlined, color: kTextDim)
                    : null,
              ),
      );

  /// Animazioni della pagina, sopra la loro figura ferma (WebP/GIF animati).
  Widget _animations(PdfDoc doc, int i, double w, double h) =>
      FutureBuilder<List<(Uint8List, Rect)>>(
        future: _anims[i] ??=
            doc.animations(i + 1).catchError((_) => <(Uint8List, Rect)>[]),
        builder: (_, s) => Stack(children: [
          for (final (bytes, r) in s.data ?? const <(Uint8List, Rect)>[])
            Positioned(
              left: r.left * w,
              top: r.top * h,
              width: r.width * w,
              height: r.height * h,
              child:
                  Image.memory(bytes, fit: BoxFit.fill, gaplessPlayback: true),
            ),
        ]),
      );

  /// Pagina con animazioni e risultati della ricerca evidenziati.
  Widget _pageView(PdfDoc doc, int i) {
    final w = _pw, h = _pw * _aspects[i];
    final marks = [
      if (_hl.isNotEmpty)
        for (final (s, r) in _texts?[i] ?? const <(String, Rect)>[])
          if (s.toLowerCase().contains(_hl)) r,
    ];
    return Stack(children: [
      Positioned.fill(child: _pageImage(doc, i)),
      Positioned.fill(child: _animations(doc, i, w, h)),
      for (final r in marks)
        Positioned(
          left: r.left * w - 2,
          top: r.top * h - 2,
          width: r.width * w + 4,
          height: math.max(r.height * h, 8) + 4,
          child: const IgnorePointer(
            child: ColoredBox(color: Color(0x66FFC107)),
          ),
        ),
    ]);
  }

  Widget _outlineList(int pages) => FutureBuilder<List<PdfMark>>(
        future: _outline,
        builder: (_, s) {
          if (!s.hasData)
            return const Center(child: CircularProgressIndicator());
          // Senza segnalibri nel PDF: elenco delle pagine.
          final marks = s.data!.isNotEmpty
              ? s.data!
              : [
                  for (var i = 1; i <= pages; i++)
                    (title: 'Pagina $i', page: i, level: 0)
                ];
          final cur = marks.lastIndexWhere((m) => m.page <= _page);
          return ListView.builder(
            itemCount: marks.length,
            itemBuilder: (_, i) {
              final m = marks[i];
              return ListTile(
                dense: true,
                selected: i == cur,
                selectedColor: kPrimary,
                selectedTileColor: kPrimary.withValues(alpha: 0.12),
                contentPadding: EdgeInsets.only(
                    left: 16 + 16.0 * math.min(m.level, 3), right: 12),
                title: Text(
                  m.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight:
                        m.level == 0 ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
                textColor: kText,
                trailing: Text('${m.page}',
                    style: const TextStyle(color: kTextDim, fontSize: 12)),
                onTap: () => _go(m.page - 1),
              );
            },
          );
        },
      );

  Widget _searchPane(PdfDoc doc) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: TextField(
              controller: _query,
              textInputAction: TextInputAction.search,
              style: const TextStyle(color: kText, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Cerca nel documento',
                isDense: true,
                prefixIcon: const Icon(Icons.search, color: kTextDim),
                suffixIcon: _query.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Cancella',
                        icon: const Icon(Icons.close, color: kTextDim),
                        onPressed: () {
                          _query.clear();
                          _search(doc, '');
                        },
                      ),
              ),
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(
                    const Duration(milliseconds: 350), () => _search(doc, v));
              },
              onSubmitted: (v) => _search(doc, v),
            ),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          if (_hl.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _hits.isEmpty
                      ? 'Nessun risultato'
                      : '${_hits.length} ${_hits.length == 1 ? 'risultato' : 'risultati'}, '
                          '${_pagesWord(_hits.map((h) => h.page).toSet().length)}',
                  style: const TextStyle(color: kTextDim, fontSize: 12),
                ),
              ),
            ),
          Expanded(
            child: ListView.builder(
              itemCount: _hits.length,
              itemBuilder: (_, i) {
                final h = _hits[i];
                return ListTile(
                  dense: true,
                  title: Text(
                    h.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kText, fontSize: 13),
                  ),
                  trailing: Text('p. ${h.page + 1}',
                      style: const TextStyle(color: kTextDim, fontSize: 12)),
                  onTap: () => _go(h.page, h.rect.top),
                );
              },
            ),
          ),
        ],
      );

  Widget _side(PdfDoc doc, int pages) => Column(
        children: [
          TabBar(
            controller: _tabs,
            labelColor: kPrimary,
            unselectedLabelColor: kTextDim,
            indicatorColor: kPrimary,
            dividerColor: kBorder,
            tabs: const [Tab(text: 'Indice'), Tab(text: 'Cerca')],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [_outlineList(pages), _searchPane(doc)],
            ),
          ),
        ],
      );

  Widget _pages(PdfDoc doc, List<double> aspects) => LayoutBuilder(
        builder: (context, box) {
          _aspects = aspects;
          _pw = math.min(box.maxWidth - 16, 900) * _scale;
          final pinching = _ptrs.length > 1;
          // Stesso albero a ogni zoom: la lista non perde la posizione.
          // Barra verticale sempre a bordo schermo: ascolta la lista
          // dentro lo scroll orizzontale (depth 1).
          final f = _focal;
          return Listener(
            key: _area,
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: _up,
            child: Transform(
              transform: Matrix4.identity()
                ..translateByDouble(f.dx, f.dy, 0, 1)
                ..scaleByDouble(_pinchK, _pinchK, 1, 1)
                ..translateByDouble(-f.dx, -f.dy, 0, 1),
              child: Scrollbar(
                controller: _scroll,
                notificationPredicate: (n) => n.depth == 1,
                child: SingleChildScrollView(
                  controller: _hscroll,
                  physics:
                      pinching ? const NeverScrollableScrollPhysics() : null,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: math.max(box.maxWidth, _pw + 16),
                    height: box.maxHeight,
                    // Niente barra automatica della lista (desktop):
                    // starebbe sul bordo della pagina ingrandita.
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context)
                          .copyWith(scrollbars: false),
                      child: ListView.builder(
                        controller: _scroll,
                        physics: pinching
                            ? const NeverScrollableScrollPhysics()
                            : null,
                        itemCount: aspects.length,
                        itemExtentBuilder: (i, _) => _height(i),
                        itemBuilder: (_, i) => Padding(
                          padding: const EdgeInsets.all(8),
                          child: Center(
                            child: SizedBox(
                              width: _pw,
                              height: _pw * aspects[i],
                              child: _pageView(doc, i),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 600;
    return FutureBuilder<(PdfDoc, List<double>)>(
      future: _doc,
      builder: (context, snap) => Stack(children: [
        Scaffold(
          key: _scaffold,
          backgroundColor: kBg,
          drawer: !wide && snap.hasData
              ? Drawer(
                  width: math.min(360, MediaQuery.sizeOf(context).width * 0.88),
                  backgroundColor: kSurface,
                  child: SafeArea(
                      child: _side(snap.data!.$1, snap.data!.$2.length)),
                )
              : null,
          bottomNavigationBar: DecoratedBox(
            decoration: const BoxDecoration(
              color: kSurface,
              border: Border(top: BorderSide(color: kBorder)),
            ),
            child: BottomAppBar(
              height: 60,
              color: Colors.transparent,
              elevation: 0,
              padding: const EdgeInsets.only(left: 4, right: 8),
              child: Row(
                children: [
                  if (snap.hasData)
                    IconButton(
                      tooltip: 'Indice e ricerca',
                      icon: const Icon(Icons.toc, color: kText),
                      onPressed: () => wide
                          ? setState(() => _panel = !_panel)
                          : _scaffold.currentState?.openDrawer(),
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.title,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (snap.hasData) ...[
                    Text(
                      '$_page / ${snap.data!.$2.length}',
                      style: const TextStyle(color: kTextDim, fontSize: 13),
                    ),
                    IconButton(
                      tooltip: 'Riduci',
                      icon: const Icon(Icons.zoom_out, color: kText),
                      onPressed: _scale > 1.01 ? () => _step(-1) : null,
                    ),
                    IconButton(
                      tooltip: 'Ingrandisci',
                      icon: const Icon(Icons.zoom_in, color: kText),
                      onPressed: _scale < 3.99 ? () => _step(1) : null,
                    ),
                    if (widget.download)
                      IconButton(
                        tooltip: 'Scarica il PDF',
                        icon: const Icon(Icons.download, color: kText),
                        onPressed: () async => downloadPdf(await _bytes,
                            '${widget.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.pdf'),
                      ),
                  ],
                  IconButton(
                    tooltip: 'Chiudi',
                    icon: const Icon(Icons.close, color: kText),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
          ),
          body: snap.hasError
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      '${snap.error}'.replaceFirst('Exception: ', ''),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: kText),
                    ),
                  ),
                )
              : !snap.hasData
                  ? const Center(child: CircularProgressIndicator())
                  : Row(
                      children: [
                        if (wide && _panel) ...[
                          Container(
                            width: 320,
                            color: kSurface,
                            child: _side(snap.data!.$1, snap.data!.$2.length),
                          ),
                          const VerticalDivider(width: 1, color: kBorder),
                        ],
                        Expanded(child: _pages(snap.data!.$1, snap.data!.$2)),
                      ],
                    ),
        ),
        if (_veil)
          const Positioned.fill(child: ColoredBox(color: Colors.black)),
      ]),
    );
  }
}
