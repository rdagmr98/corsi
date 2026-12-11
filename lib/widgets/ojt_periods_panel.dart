import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/user_service.dart';
import '../theme.dart';

/// Periodi di affiancamento convalidati di [userId]: teoria in periodi,
/// pratica in volte. [fasi] = fasi che [viewerId] può registrare; un periodo
/// lo elimina chi l'ha convalidato o un admin ([isAdmin]).
class OjtPeriodsPanel extends StatefulWidget {
  const OjtPeriodsPanel({
    super.key,
    required this.userId,
    required this.viewerId,
    required this.fasi,
    this.isAdmin = false,
  });

  final String userId;
  final String viewerId;
  final Set<String> fasi;
  final bool isAdmin;

  @override
  State<OjtPeriodsPanel> createState() => _OjtPeriodsPanelState();
}

class _OjtPeriodsPanelState extends State<OjtPeriodsPanel> {
  final _users = UserService();
  final _fmt = DateFormat('dd/MM/yyyy');
  bool _busy = false;

  static String unit(String fase) => fase == 'teoria' ? 'periodi' : 'volte';

  String _day(Object? ymd) {
    final d = DateTime.tryParse('$ymd');
    return d == null ? '' : _fmt.format(d);
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Periodo non salvato. Riprova.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 4, top: 10),
    child: Text(t, style: const TextStyle(color: kTextDim, fontSize: 12)),
  );

  Future<void> _add(String fase) async {
    final arg = TextEditingController();
    final n = TextEditingController(text: '1');
    var date = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: kCard,
          title: Text(
            fase == 'teoria' ? 'Periodo di teoria' : 'Attività pratica',
            style: const TextStyle(color: kText),
          ),
          content: SizedBox(
            width: wideDialogW(context, 420, 640),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label(fase == 'teoria' ? 'Argomento' : 'Attività'),
                TextField(
                  controller: arg,
                  autofocus: true,
                  style: const TextStyle(color: kText),
                ),
                _label(fase == 'teoria' ? 'Periodi' : 'Volte'),
                SizedBox(
                  width: 90,
                  child: TextField(
                    controller: n,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: kText),
                  ),
                ),
                _label('Data'),
                Row(children: [
                  Text(_fmt.format(date), style: const TextStyle(color: kText)),
                  const SizedBox(width: 12),
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: date,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now(),
                      );
                      if (d != null) setDlg(() => date = d);
                    },
                    child: const Text('Cambia'),
                  ),
                ]),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Annulla', style: TextStyle(color: kTextDim)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Convalida'),
            ),
          ],
        ),
      ),
    );
    final text = arg.text.trim();
    final count = int.tryParse(n.text.trim()) ?? 0;
    arg.dispose();
    n.dispose();
    if (ok != true || text.isEmpty || count <= 0) return;
    await _run(() => _users.addOjtPeriod(
      widget.userId,
      fase: fase,
      argomento: text,
      n: count,
      data: date,
      byId: widget.viewerId,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final u = _users.findById(widget.userId);
    if (u == null) return const SizedBox.shrink();
    final names = {for (final x in _users.getAllUsers()) x.id: x.fullName};
    Widget phase(String fase, String title) {
      final rows = u.ojtPeriods.where((p) => p['fase'] == fase).toList()
        ..sort((a, b) => '${a['data']}'.compareTo('${b['data']}'));
      final tot = rows.fold<int>(0, (s, p) => s + ((p['n'] as num?)?.toInt() ?? 0));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text('$title · $tot ${unit(fase)}',
                  style: const TextStyle(color: kText, fontSize: 13, fontWeight: FontWeight.w600)),
            ),
            if (widget.fasi.contains(fase))
              TextButton.icon(
                onPressed: _busy ? null : () => _add(fase),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Convalida', style: TextStyle(fontSize: 12)),
              ),
          ]),
          if (rows.isEmpty)
            const Text('Nessuno registrato', style: TextStyle(color: kTextDim, fontSize: 12)),
          for (final p in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                SizedBox(
                  width: 84,
                  child: Text(
                    _day(p['data']),
                    softWrap: false,
                    style: const TextStyle(color: kTextDim, fontSize: 12),
                  ),
                ),
                Expanded(
                  child: Text(
                    '${p['argomento']} · ${p['n']} ${unit(fase)} · ${names[p['by']] ?? '—'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kText, fontSize: 12),
                  ),
                ),
                if (widget.isAdmin || p['by'] == widget.viewerId)
                  IconButton(
                    tooltip: 'Elimina',
                    visualDensity: VisualDensity.compact,
                    onPressed: _busy
                        ? null
                        : () => _run(() => _users.removeOjtPeriod(widget.userId, '${p['id']}')),
                    icon: const Icon(Icons.delete_outline, size: 16, color: kError),
                  ),
              ]),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        phase('teoria', 'Teoria'),
        const SizedBox(height: 8),
        phase('pratica', 'Pratica'),
      ],
    );
  }
}
