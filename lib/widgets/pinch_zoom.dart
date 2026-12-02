import 'package:flutter/material.dart';

/// Zoom a due dita e doppio tocco su mobile: Flutter web blocca lo zoom del
/// browser, quindi lo rifà l'app. Doppio tocco = 2x sul punto, di nuovo = 1x.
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
  int _pointers = 0;
  bool _multi = false;
  Offset _downPos = Offset.zero;
  Duration _downTime = Duration.zero;
  Offset? _lastTapPos;
  Duration _lastTapTime = Duration.zero;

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

  void _down(PointerDownEvent e) {
    if (++_pointers > 1) _multi = true;
    _downPos = e.localPosition;
    _downTime = e.timeStamp;
  }

  // ponytail: Listener passivo, i tocchi arrivano comunque ai bottoni sotto:
  // un doppio tocco su un bottone lo preme due volte e zooma. Un
  // DoubleTapGestureRecognizer lo eviterebbe ma ritarderebbe ogni tap di 300 ms.
  void _up(PointerUpEvent e) {
    final tap = !_multi &&
        e.timeStamp - _downTime < const Duration(milliseconds: 250) &&
        (e.localPosition - _downPos).distance < 20;
    if (--_pointers <= 0) {
      _pointers = 0;
      _multi = false;
    }
    if (!tap || PinchZoom.locks.value > 0) return;
    final last = _lastTapPos;
    if (last != null &&
        e.timeStamp - _lastTapTime < const Duration(milliseconds: 300) &&
        (e.localPosition - last).distance < 40) {
      _lastTapPos = null;
      final p = e.localPosition;
      _ctrl.value = _ctrl.value.getMaxScaleOnAxis() > 1.01
          ? Matrix4.identity()
          : (Matrix4.diagonal3Values(2, 2, 1)
            ..setTranslationRaw(-p.dx, -p.dy, 0));
    } else {
      _lastTapPos = e.localPosition;
      _lastTapTime = e.timeStamp;
    }
  }

  void _cancel(PointerCancelEvent e) {
    _pointers = 0;
    _multi = false;
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _down,
        onPointerUp: _up,
        onPointerCancel: _cancel,
        child: InteractiveViewer(
          transformationController: _ctrl,
          minScale: 1,
          maxScale: 4,
          scaleEnabled: PinchZoom.locks.value == 0,
          panEnabled: PinchZoom.locks.value == 0,
          child: widget.child,
        ),
      );
}
