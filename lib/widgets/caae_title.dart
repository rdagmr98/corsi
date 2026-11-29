import 'package:flutter/material.dart';

const caaeStemma = 'assets/images/caae_stemma.png';

/// Titolo d'intestazione con lo stemma CAAE a sinistra.
class CaaeTitle extends StatelessWidget {
  const CaaeTitle(this.child, {super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Image.asset(caaeStemma, height: 30),
        const SizedBox(width: 10),
        Flexible(child: child),
      ]);
}
