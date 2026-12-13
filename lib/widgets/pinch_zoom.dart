import 'package:flutter/material.dart';

/// Zoom a due dita su mobile: Flutter web blocca lo zoom del browser, quindi
/// lo rifà l'app. Il doppio tocco ingrandisce solo nel lettore delle sinossi
/// (`pdf_viewer.dart`), non qui: su tutta l'app scattava a ogni tocco rapido.
class PinchZoom extends StatefulWidget {
  const PinchZoom({super.key, required this.child});
  final Widget child;

  /// Lettori PDF aperti: lo zoom lo fanno loro, solo sulle pagine, e quello
  /// dell'app resta spento finché non si chiudono.
  static final locks = ValueNotifier(0);

  @override
  State<PinchZoom> createState() => _PinchZoomState();
}

class _PinchZoomState extends State<PinchZoom> {
  final _ctrl = TransformationController();

  @override
  void initState() {
    super.initState();
    PinchZoom.locks.addListener(_onLock);
  }

  void _onLock() {
    if (PinchZoom.locks.value > 0) _ctrl.value = Matrix4.identity();
    setState(() {});
  }

  @override
  void dispose() {
    PinchZoom.locks.removeListener(_onLock);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
        transformationController: _ctrl,
        minScale: 1,
        maxScale: 4,
        scaleEnabled: PinchZoom.locks.value == 0,
        panEnabled: PinchZoom.locks.value == 0,
        child: widget.child,
      );
}
