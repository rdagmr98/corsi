import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../theme.dart';

/// Data e luogo di nascita come li stampa il certificato ES-04/05:
/// «1 January 2000, Viterbo».
String formatBirth(DateTime date, String place) =>
    '${DateFormat('d MMMM yyyy', 'en_US').format(date)}, $place';

/// Chiede data e luogo di nascita a un frequentatore registrato prima che
/// servissero: torna la stringa da salvare, null con «Più tardi» (la richiesta
/// torna alla prossima apertura dell'app).
Future<String?> askBirthData(BuildContext context) => showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _BirthDialog(),
    );

class _BirthDialog extends StatefulWidget {
  const _BirthDialog();

  @override
  State<_BirthDialog> createState() => _BirthDialogState();
}

class _BirthDialogState extends State<_BirthDialog> {
  final _place = TextEditingController();
  DateTime? _date;

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(t, style: const TextStyle(color: kTextDim, fontSize: 12)),
      );

  @override
  Widget build(BuildContext context) {
    final ready = _date != null && _place.text.trim().isNotEmpty;
    return PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: kCard,
        title: const Text('Dati per il certificato'),
        content: SizedBox(
          width: wideDialogW(context, 340),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Servono per il certificato di fine corso.',
                style: TextStyle(color: kTextDim, fontSize: 13),
              ),
              const SizedBox(height: 14),
              _label('Data di nascita'),
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(
                  _date == null
                      ? 'Scegli la data'
                      : DateFormat('dd/MM/yyyy').format(_date!),
                ),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _date ?? DateTime(2000),
                    firstDate: DateTime(1950),
                    lastDate: DateTime.now(),
                    initialEntryMode: DatePickerEntryMode.input,
                  );
                  if (d != null) setState(() => _date = d);
                },
              ),
              const SizedBox(height: 12),
              _label('Luogo di nascita'),
              TextField(
                controller: _place,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Comune (provincia)',
                  isDense: true,
                ),
                style: const TextStyle(color: kText),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Più tardi', style: TextStyle(color: kTextDim)),
          ),
          ElevatedButton(
            onPressed: ready
                ? () => Navigator.pop(
                      context,
                      formatBirth(_date!, _place.text.trim()),
                    )
                : null,
            child: const Text('Salva'),
          ),
        ],
      ),
    );
  }
}
