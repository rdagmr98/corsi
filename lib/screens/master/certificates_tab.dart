import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/course_models.dart';
import '../../models/reference_models.dart';
import '../../models/user_models.dart';
import '../../services/certificate_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/reference_service.dart';
import '../../services/user_service.dart';
import '../../theme.dart';
import '../../utils/snackbar.dart';

/// Certificati MTOE-ES-04/05 del corso: emissione dai voti d'esame,
/// ristampa e revoca dal registro.
class CertificatesTab extends StatefulWidget {
  final Course course;
  final List<ModuleInfo> modules;
  final List<AppUser> attendees;
  final String issuedBy;
  const CertificatesTab({
    super.key,
    required this.course,
    required this.modules,
    required this.attendees,
    required this.issuedBy,
  });

  @override
  State<CertificatesTab> createState() => _CertificatesTabState();
}

class _CertificatesTabState extends State<CertificatesTab> {
  final _service = CertificateService();
  final _ref = ReferenceService();
  final _users = UserService();
  final _fmt = DateFormat('dd/MM/yyyy');
  bool _busy = false;

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      showAppError('Operazione non riuscita: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editOrg() async {
    final org = _ref.certificateOrg();
    final addr = TextEditingController(text: org['address']);
    final appr = TextEditingController(text: org['approval']);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Dati MTO sui certificati'),
        content: SizedBox(
          width: 520,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Indirizzo', style: TextStyle(color: kTextDim, fontSize: 12)),
            TextField(controller: addr),
            const SizedBox(height: 12),
            const Text('Approvazione (numero e data)', style: TextStyle(color: kTextDim, fontSize: 12)),
            TextField(controller: appr),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salva')),
        ],
      ),
    );
    if (ok == true) {
      await _run(() => _ref.saveCertificateOrg(
          {'address': addr.text.trim(), 'approval': appr.text.trim()}));
    }
  }

  Future<void> _issue(AppUser a, bool course, List<(String, String, DateTime)> passed,
      {String? replaces}) async {
    final birth = TextEditingController(text: _users.birthOf(a.id));
    final sel = {for (final p in passed) p.$1};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('${course ? 'MTOE-ES-04' : 'MTOE-ES-05'} · ${a.nome} ${a.cognome}'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Data e luogo di nascita', style: TextStyle(color: kTextDim, fontSize: 12)),
                TextField(controller: birth, decoration: const InputDecoration(hintText: 'es. 1 January 2000, Viterbo')),
                const SizedBox(height: 14),
                Text(course ? 'Moduli del corso' : 'Esami da certificare',
                    style: const TextStyle(color: kTextDim, fontSize: 12)),
                for (final (code, title, d) in passed)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: sel.contains(code),
                    onChanged: course
                        ? null
                        : (v) => setD(() => v == true ? sel.add(code) : sel.remove(code)),
                    title: Text('$code  $title'),
                    subtitle: Text('Esame superato il ${_fmt.format(d)}'),
                  ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
            FilledButton(
              onPressed: sel.isEmpty || birth.text.trim().isEmpty ? null : () => Navigator.pop(ctx, true),
              child: const Text('Emetti'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _run(() async {
      await _users.setBirth(a.id, birth.text.trim());
      final rec = await _service.issue(
        course: course,
        courseId: widget.course.id,
        courseTitle: widget.course.title,
        attendeeId: a.id,
        name: '${a.nome} ${a.cognome}'.toUpperCase(),
        birth: birth.text.trim(),
        modules: [for (final p in passed) if (sel.contains(p.$1)) p],
        issuedBy: widget.issuedBy,
        replaces: replaces,
      );
      await PdfExportService.downloadCertificate(rec, _ref.certificateOrg());
      showAppInfo('Certificato ${rec['number']} emesso: farlo firmare digitalmente all\'Accountable Manager.');
    });
  }

  Future<void> _revoke(Map<String, dynamic> c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Revocare il certificato ${c['number']}?'),
        content: const Text('Resta nel registro come revocato; il numero non si riusa. '
            'Per correggerlo emetterne uno nuovo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: kError),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Revoca')),
        ],
      ),
    );
    if (ok == true) await _run(() => _service.revoke(c['id'] as String));
  }

  @override
  Widget build(BuildContext context) {
    final certs = _service.forCourse(widget.course.id);
    final org = _ref.certificateOrg();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(children: [
          const Expanded(
            child: Text('Certificati di riconoscimento: ES-04 corso completo, ES-05 esami di modulo',
                style: TextStyle(color: kTextDim, fontSize: 12)),
          ),
          if (_busy) const Padding(
              padding: EdgeInsets.only(right: 8),
              child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))),
          TextButton.icon(
            onPressed: _busy ? null : _editOrg,
            icon: Icon(Icons.edit_note, color: org['approval']?.isNotEmpty == true ? kTextDim : kWarning),
            label: const Text('Dati MTO'),
          ),
        ]),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
          for (final a in widget.attendees)
            _attendeeCard(a, certs.where((c) => c['attendee_id'] == a.id).toList()),
          // certificati di account già eliminati (corso archiviato)
          for (final c in certs.where((c) => !widget.attendees.any((a) => a.id == c['attendee_id'])))
            _certRow(c),
        ]),
      ),
    ]);
  }

  Widget _attendeeCard(AppUser a, List<Map<String, dynamic>> mine) {
    final passed = _service.passedExams(widget.course.id, a.id, widget.modules);
    final all = passed.length == widget.modules.length && passed.isNotEmpty;
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.fullName, style: const TextStyle(color: kText, fontWeight: FontWeight.w600)),
                Text('Esami superati ${passed.length}/${widget.modules.length}',
                    style: TextStyle(color: all ? kAccent : kTextDim, fontSize: 12)),
              ]),
            ),
            Tooltip(
              message: all ? 'Corso completo' : 'Servono tutti gli esami di modulo superati',
              child: TextButton(
                onPressed: _busy || !all ? null : () => _issue(a, true, passed),
                child: const Text('ES-04'),
              ),
            ),
            TextButton(
              onPressed: _busy || passed.isEmpty ? null : () => _issue(a, false, passed),
              child: const Text('ES-05'),
            ),
          ]),
          for (final c in mine) _certRow(c, onReissue: () => _issue(a, c['type'] == 'ES-04', passed, replaces: c['id'] as String)),
        ]),
      ),
    );
  }

  Widget _certRow(Map<String, dynamic> c, {VoidCallback? onReissue}) {
    final revoked = c['revoked_at'] != null;
    final mods = (c['modules'] as List).map((m) => m['code']).join(', ');
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(children: [
        Icon(revoked ? Icons.block : Icons.verified_outlined, size: 16, color: revoked ? kError : kAccent),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '${c['number']} · ${c['type']} · ${_fmt.format(DateTime.parse(c['issued_at'] as String))}'
            '${onReissue == null ? ' · ${c['name']}' : ''} · $mods'
            '${revoked ? ' · revocato il ${_fmt.format(DateTime.parse(c['revoked_at'] as String))}' : ''}',
            style: TextStyle(
                color: revoked ? kTextDim : kText,
                fontSize: 12,
                decoration: revoked ? TextDecoration.lineThrough : null),
          ),
        ),
        IconButton(
          tooltip: 'Scarica PDF',
          icon: const Icon(Icons.download, size: 18, color: kTextDim),
          onPressed: _busy ? null : () => _run(() => PdfExportService.downloadCertificate(c, _ref.certificateOrg())),
        ),
        if (!revoked) ...[
          if (onReissue != null)
            IconButton(
              tooltip: 'Emetti un nuovo certificato al posto di questo (poi revocalo)',
              icon: const Icon(Icons.restart_alt, size: 18, color: kTextDim),
              onPressed: _busy ? null : onReissue,
            ),
          IconButton(
            tooltip: 'Revoca',
            icon: const Icon(Icons.block, size: 18, color: kTextDim),
            onPressed: _busy ? null : () => _revoke(c),
          ),
        ],
      ]),
    );
  }
}
