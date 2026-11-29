import 'package:flutter/material.dart';

import '../theme.dart';

const caaeStemma = 'assets/images/caae_stemma.png';
const smamLogo = 'assets/images/smam_logo.png';
const devCredit = 'Sviluppato da Gianmarco ARDIA';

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

/// Stemma SMAM, nome dell'app e credito: in fondo alla rail desktop, in riga
/// ([row]) nel menu account mobile.
class SmamCredit extends StatelessWidget {
  const SmamCredit({super.key, this.row = false});
  final bool row;

  static const _name = Text('Corsi SMAM',
      style: TextStyle(color: kText, fontSize: 11, fontWeight: FontWeight.bold));

  @override
  Widget build(BuildContext context) => row
      ? Row(children: [
          Image.asset(smamLogo, height: 32),
          const SizedBox(width: 12),
          const Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _name,
                Text(devCredit, style: TextStyle(color: kTextDim, fontSize: 11)),
              ],
            ),
          ),
        ])
      : Column(mainAxisSize: MainAxisSize.min, children: [
          Image.asset(smamLogo, height: 36),
          const SizedBox(height: 4),
          _name,
          const SizedBox(height: 2),
          const SizedBox(
            width: 84,
            child: Text(devCredit,
                textAlign: TextAlign.center,
                style: TextStyle(color: kTextDim, fontSize: 8)),
          ),
        ]);
}
