import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/material_index.dart';

/// Foto di copertina del materiale per impronta; senza, un box del colore del
/// modulo con [label] (dimensione del testo [size]).
class CoverPhoto extends StatelessWidget {
  const CoverPhoto(this.same, this.color, this.label,
      {super.key, this.size = 22});

  final String? same;
  final Color color;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final mem = MaterialIndex.coverSync(same);
    if (mem != null) {
      return Image.memory(mem, fit: BoxFit.cover, gaplessPlayback: true);
    }
    return FutureBuilder<Uint8List?>(
      future: MaterialIndex.cover(same),
      builder: (_, s) => s.data != null
          ? Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true)
          : Container(
              color: color.withValues(alpha: 0.15),
              alignment: Alignment.center,
              child: s.connectionState == ConnectionState.done
                  ? Text(label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: color,
                          fontSize: size,
                          fontWeight: FontWeight.w700))
                  : null,
            ),
    );
  }
}
