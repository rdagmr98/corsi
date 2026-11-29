import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/gh_db_service.dart';
import '../theme.dart';
import '../utils/pdfjs.dart';

/// PDF del repo dati ([path]) a tutto schermo: le pagine si disegnano man mano
/// che si scorre, zoom a pulsanti (uguale su mobile e PC).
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

class _PdfViewerState extends State<_PdfViewer> {
  /// Documento e rapporto altezza/larghezza di ogni pagina (layout stabile
  /// prima del disegno, serve anche al numero di pagina).
  late final Future<(PdfDoc, List<double>)> _doc = () async {
    final doc = await PdfDoc.open(await GhDbService().getBinary(widget.path));
    return (
      doc,
      await Future.wait([for (var i = 1; i <= doc.pages; i++) doc.aspect(i)]),
    );
  }();

  // ponytail: tiene in memoria tutte le pagine già viste (~0,4 MB l'una),
  // cache a finestra se i PDF superano le 100 pagine.
  final _jpegs = <int, Future<Uint8List>>{};
  final _scroll = ScrollController();
  var _zoom = 0;
  var _page = 1;
  var _pw = 0.0;
  List<double> _aspects = const [];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_trackPage);
  }

  @override
  void dispose() {
    _doc.then((d) => d.$1.close(), onError: (_) {});
    _scroll.dispose();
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

  @override
  Widget build(BuildContext context) => FutureBuilder<(PdfDoc, List<double>)>(
        future: _doc,
        builder: (context, snap) => Scaffold(
          backgroundColor: kBg,
          bottomNavigationBar: DecoratedBox(
            decoration: const BoxDecoration(
              color: kSurface,
              border: Border(top: BorderSide(color: kBorder)),
            ),
            child: BottomAppBar(
              height: 60,
              color: Colors.transparent,
              elevation: 0,
              padding: const EdgeInsets.only(left: 16, right: 8),
              child: Row(
                children: [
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
                  : LayoutBuilder(
                      builder: (context, box) {
                        final (doc, aspects) = snap.data!;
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
                                behavior: ScrollConfiguration.of(
                                  context,
                                ).copyWith(scrollbars: false),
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
                                        child: _pageImage(doc, i),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
        ),
      );
}
