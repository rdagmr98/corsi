import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/gh_db_service.dart';
import '../theme.dart';
import '../utils/pdfjs.dart';

/// PDF del repo dati ([path]) a tutto schermo: le pagine si disegnano man mano
/// che si scorre, zoom a pulsanti (uguale su mobile e PC). Indice e ricerca in
/// un pannello: fisso a sinistra su desktop, a scomparsa su mobile.
Future<void> showPdfViewer(
  BuildContext context, {
  required String path,
  required String title,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => Dialog.fullscreen(
        child: _PdfViewer(path: path, title: title),
      ),
    );

class _PdfViewer extends StatefulWidget {
  const _PdfViewer({required this.path, required this.title});

  final String path;
  final String title;

  @override
  State<_PdfViewer> createState() => _PdfViewerState();
}

const _zooms = [1.0, 1.5, 2.0, 3.0];

typedef _Hit = ({int page, String text, Rect rect});

class _PdfViewerState extends State<_PdfViewer>
    with SingleTickerProviderStateMixin {
  /// Documento e rapporto altezza/larghezza di ogni pagina (layout stabile
  /// prima del disegno, serve anche al numero di pagina).
  late final Future<(PdfDoc, List<double>)> _doc = () async {
    final doc = await PdfDoc.open(await GhDbService().getBinary(widget.path));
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
  final _scroll = ScrollController();
  final _scaffold = GlobalKey<ScaffoldState>();
  late final _tabs = TabController(length: 2, vsync: this);
  final _query = TextEditingController();
  var _zoom = 0;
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

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_trackPage);
  }

  @override
  void dispose() {
    _doc.then((d) => d.$1.close(), onError: (_) {});
    _scroll.dispose();
    _tabs.dispose();
    _query.dispose();
    _debounce?.cancel();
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

  void _setZoom(int z) {
    final k = _zooms[z] / _zooms[_zoom];
    final y = _scroll.hasClients ? _scroll.offset : 0.0;
    setState(() => _zoom = z);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo((y * k).clamp(0, _scroll.position.maxScrollExtent));
      }
    });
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
    final texts = _texts ??= await (_textsF ??= Future.wait(
        [for (var i = 1; i <= doc.pages; i++) doc.textItems(i)]));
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

  /// Pagina con i risultati della ricerca evidenziati.
  Widget _pageView(PdfDoc doc, int i) {
    final w = _pw, h = _pw * _aspects[i];
    final marks = [
      if (_hl.isNotEmpty)
        for (final (s, r) in _texts?[i] ?? const <(String, Rect)>[])
          if (s.toLowerCase().contains(_hl)) r,
    ];
    return Stack(children: [
      Positioned.fill(child: _pageImage(doc, i)),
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
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          // Senza segnalibri nel PDF: elenco delle pagine.
          final marks = s.data!.isNotEmpty
              ? s.data!
              : [for (var i = 1; i <= pages; i++) (title: 'Pagina $i', page: i, level: 0)];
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
                contentPadding:
                    EdgeInsets.only(left: 16 + 16.0 * math.min(m.level, 3), right: 12),
                title: Text(
                  m.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: m.level == 0 ? FontWeight.w600 : FontWeight.normal,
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
          _pw = math.min(box.maxWidth - 16, 900) * _zooms[_zoom];
          // Stesso albero a ogni zoom: la lista non perde la posizione.
          // Barra verticale sempre a bordo schermo: ascolta la lista
          // dentro lo scroll orizzontale (depth 1).
          return Scrollbar(
            controller: _scroll,
            notificationPredicate: (n) => n.depth == 1,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: math.max(box.maxWidth, _pw + 16),
                height: box.maxHeight,
                // Niente barra automatica della lista (desktop):
                // starebbe sul bordo della pagina ingrandita.
                child: ScrollConfiguration(
                  behavior:
                      ScrollConfiguration.of(context).copyWith(scrollbars: false),
                  child: ListView.builder(
                    controller: _scroll,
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
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 600;
    return FutureBuilder<(PdfDoc, List<double>)>(
      future: _doc,
      builder: (context, snap) => Scaffold(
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
                    onPressed: _zoom > 0 ? () => _setZoom(_zoom - 1) : null,
                  ),
                  IconButton(
                    tooltip: 'Ingrandisci',
                    icon: const Icon(Icons.zoom_in, color: kText),
                    onPressed: _zoom < _zooms.length - 1
                        ? () => _setZoom(_zoom + 1)
                        : null,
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
    );
  }
}
