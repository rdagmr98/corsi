import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../models/course_models.dart';
import '../../models/reference_models.dart';
import '../../models/user_models.dart';
import '../../services/certificate_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/reference_service.dart';
import '../../services/user_service.dart';
import '../../theme.dart';
import '../../utils/snackbar.dart';

/// Certificati MTOE-ES-04/05 del corso: barra di emissione in cima separata
/// dal registro con azioni di ristampa, sostituzione e revoca riga per riga.
class CertificatesTab extends StatefulWidget {
  final Course course;
  final List<ModuleInfo> modules;
  final List<AppUser> attendees;
  final String issuedBy;
  final CertificateService? certificateService;
  final ReferenceService? referenceService;
  final UserService? userService;
  const CertificatesTab({
    super.key,
    required this.course,
    required this.modules,
    required this.attendees,
    required this.issuedBy,
    this.certificateService,
    this.referenceService,
    this.userService,
  });

  @override
  State<CertificatesTab> createState() => _CertificatesTabState();
}

class _CertificatesTabState extends State<CertificatesTab> {
  late final CertificateService _service =
      widget.certificateService ?? CertificateService();
  late final ReferenceService _ref =
      widget.referenceService ?? ReferenceService();
  late final UserService _users = widget.userService ?? UserService();
  final _fmt = DateFormat('dd/MM/yyyy');
  bool _busy = false;
  String? _selectedAttendeeId;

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
          width: wideDialogW(context, 520, 760),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Indirizzo',
                  style: TextStyle(color: kTextDim, fontSize: 12)),
              const SizedBox(height: 4),
              TextField(controller: addr),
              const SizedBox(height: 12),
              const Text('Approvazione (numero e data)',
                  style: TextStyle(color: kTextDim, fontSize: 12)),
              const SizedBox(height: 4),
              TextField(controller: appr),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    final nextAddr = addr.text.trim();
    final nextAppr = appr.text.trim();
    addr.dispose();
    appr.dispose();
    if (ok == true) {
      await _run(() =>
          _ref.saveCertificateOrg({'address': nextAddr, 'approval': nextAppr}));
    }
  }

  Future<void> _openIssueDialog({
    required bool course,
    required List<AppUser> candidates,
    required Map<String, List<(String, String, DateTime)>> passedByAttendee,
    AppUser? fixedAttendee,
    String? replaces,
    String? replacesNumber,
  }) async {
    if (fixedAttendee == null && candidates.isEmpty) return;

    AppUser selected = fixedAttendee ??
        candidates.firstWhere(
          (a) => a.id == _selectedAttendeeId,
          orElse: () => candidates.first,
        );
    final birth = TextEditingController(text: _users.birthOf(selected.id));
    var passed = passedByAttendee[selected.id] ?? const [];
    var sel = {for (final p in passed) p.$1};

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                fixedAttendee != null
                    ? '${course ? 'MTOE-ES-04' : 'MTOE-ES-05'} · ${selected.fullName}'
                    : course
                        ? 'Emetti MTOE-ES-04 (corso completo)'
                        : 'Emetti MTOE-ES-05 (esami di modulo)',
              ),
              if (replacesNumber != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'In sostituzione del certificato $replacesNumber',
                    style: const TextStyle(color: kTextDim, fontSize: 12),
                  ),
                ),
            ],
          ),
          content: SizedBox(
            width: wideDialogW(context, 560),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (fixedAttendee == null) ...[
                    const Text('Frequentatore',
                        style: TextStyle(color: kTextDim, fontSize: 12)),
                    const SizedBox(height: 4),
                    DropdownButtonFormField<String>(
                      initialValue: selected.id,
                      isExpanded: true,
                      dropdownColor: kSurface,
                      style: const TextStyle(color: kText, fontSize: 13),
                      decoration: const InputDecoration(isDense: true),
                      items: candidates.map((a) {
                        final cnt = passedByAttendee[a.id]?.length ?? 0;
                        return DropdownMenuItem(
                          value: a.id,
                          child: Text(
                            '${a.fullName} · $cnt/${widget.modules.length} esami',
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged: (id) {
                        if (id == null) return;
                        final next = candidates.firstWhere((a) => a.id == id);
                        setD(() {
                          selected = next;
                          birth.text = _users.birthOf(next.id);
                          passed = passedByAttendee[next.id] ?? const [];
                          sel = {for (final p in passed) p.$1};
                        });
                      },
                    ),
                    const SizedBox(height: 14),
                  ],
                  const Text('Data e luogo di nascita',
                      style: TextStyle(color: kTextDim, fontSize: 12)),
                  const SizedBox(height: 4),
                  TextField(
                    controller: birth,
                    onChanged: (_) => setD(() {}),
                    decoration: const InputDecoration(
                      hintText: 'es. 1 January 2000, Viterbo',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          course ? 'Moduli del corso' : 'Esami da certificare',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: kTextDim, fontSize: 12),
                        ),
                      ),
                      if (!course && passed.length > 1) ...[
                        TextButton(
                          onPressed: () =>
                              setD(() => sel = {for (final p in passed) p.$1}),
                          child: const Text('Tutti',
                              style: TextStyle(fontSize: 12)),
                        ),
                        TextButton(
                          onPressed: () => setD(() => sel.clear()),
                          child: const Text('Nessuno',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ],
                  ),
                  for (final (code, title, d) in passed)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: sel.contains(code),
                      onChanged: course
                          ? null
                          : (v) => setD(
                              () => v == true ? sel.add(code) : sel.remove(code)),
                      title: Text('$code  $title'),
                      subtitle: Text('Esame superato il ${_fmt.format(d)}'),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              onPressed: sel.isEmpty || birth.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Emetti'),
            ),
          ],
        ),
      ),
    );

    final birthText = birth.text.trim();
    birth.dispose();
    if (ok != true) return;

    await _run(() async {
      await _users.setBirth(selected.id, birthText);
      final rec = await _service.issue(
        course: course,
        courseId: widget.course.id,
        courseTitle: widget.course.title,
        attendeeId: selected.id,
        name: '${selected.nome} ${selected.cognome}'.toUpperCase(),
        birth: birthText,
        modules: [for (final p in passed) if (sel.contains(p.$1)) p],
        issuedBy: widget.issuedBy,
        replaces: replaces,
      );
      await PdfExportService.downloadCertificate(rec, _ref.certificateOrg());
      showAppInfo(
        'Certificato ${rec['number']} emesso: farlo firmare digitalmente all\'Accountable Manager.',
      );
    });
  }

  Future<void> _revoke(Map<String, dynamic> c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Revocare il certificato ${c['number']}?'),
        content: const Text(
          'Resta nel registro come revocato; il numero non si riusa. '
          'Per correggerlo emetterne uno nuovo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kError),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Revoca'),
          ),
        ],
      ),
    );
    if (ok == true) await _run(() => _service.revoke(c['id'] as String));
  }

  @override
  Widget build(BuildContext context) {
    final certs = _service.forCourse(widget.course.id);
    final org = _ref.certificateOrg();
    final hasApproval = org['approval']?.isNotEmpty == true;

    final attendeeById = {for (final a in widget.attendees) a.id: a};
    if (_selectedAttendeeId != null &&
        !attendeeById.containsKey(_selectedAttendeeId)) {
      _selectedAttendeeId = null;
    }

    final passedByAttendee = <String, List<(String, String, DateTime)>>{
      for (final a in widget.attendees)
        a.id: _service.passedExams(widget.course.id, a.id, widget.modules),
    };
    final eligibleEs04 = widget.attendees.where((a) {
      final p = passedByAttendee[a.id] ?? const [];
      return widget.modules.isNotEmpty && p.length == widget.modules.length;
    }).toList();
    final eligibleEs05 = widget.attendees
        .where((a) => (passedByAttendee[a.id] ?? const []).isNotEmpty)
        .toList();

    final numById = <String, String>{
      for (final c in certs)
        if (c['id'] is String && c['number'] is String)
          c['id'] as String: c['number'] as String,
    };

    final sortedCerts = [...certs]..sort((a, b) {
      final ra = a['revoked_at'] != null ? 1 : 0;
      final rb = b['revoked_at'] != null ? 1 : 0;
      if (ra != rb) return ra.compareTo(rb);
      final ya = (a['year'] as num?)?.toInt() ?? 0;
      final yb = (b['year'] as num?)?.toInt() ?? 0;
      if (ya != yb) return yb.compareTo(ya);
      final sa = (a['seq'] as num?)?.toInt() ?? 0;
      final sb = (b['seq'] as num?)?.toInt() ?? 0;
      return sb.compareTo(sa);
    });

    final visibleCerts = _selectedAttendeeId == null
        ? sortedCerts
        : sortedCerts
            .where((c) => c['attendee_id'] == _selectedAttendeeId)
            .toList();

    final activeCount =
        visibleCerts.where((c) => c['revoked_at'] == null).length;
    final revokedCount = visibleCerts.length - activeCount;

    final activeCertsByAttendee = <String, int>{};
    for (final c in certs) {
      if (c['revoked_at'] != null) continue;
      final aid = c['attendee_id'] as String?;
      if (aid != null) {
        activeCertsByAttendee[aid] = (activeCertsByAttendee[aid] ?? 0) + 1;
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 960;
        final horizontalPad = wide ? 20.0 : 16.0;

        final issueBar = Padding(
          padding: EdgeInsets.fromLTRB(horizontalPad, 12, horizontalPad, 10),
          child: _buildIssuanceBar(
            wide: constraints.maxWidth >= 860,
            hasApproval: hasApproval,
            eligibleEs04: eligibleEs04,
            eligibleEs05: eligibleEs05,
            passedByAttendee: passedByAttendee,
          ),
        );

        final registryPanel = _buildRegistryPanel(
          visibleCerts: visibleCerts,
          activeCount: activeCount,
          revokedCount: revokedCount,
          attendeeById: attendeeById,
          passedByAttendee: passedByAttendee,
          numById: numById,
          scrollable: wide,
        );

        final eligibilityPanel = _buildEligibilityPanel(
          passedByAttendee: passedByAttendee,
          activeCertsByAttendee: activeCertsByAttendee,
          scrollable: wide,
        );

        if (wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              issueBar,
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      horizontalPad, 0, horizontalPad, 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 7, child: registryPanel),
                      const SizedBox(width: 16),
                      Expanded(flex: 5, child: eligibilityPanel),
                    ],
                  ),
                ),
              ),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            issueBar,
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                    horizontalPad, 0, horizontalPad, 16),
                children: [
                  registryPanel,
                  const SizedBox(height: 14),
                  eligibilityPanel,
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildIssuanceBar({
    required bool wide,
    required bool hasApproval,
    required List<AppUser> eligibleEs04,
    required List<AppUser> eligibleEs05,
    required Map<String, List<(String, String, DateTime)>> passedByAttendee,
  }) {
    final es04Btn = Tooltip(
      message: eligibleEs04.isEmpty
          ? 'Servono tutti gli esami di modulo superati per almeno un frequentatore'
          : 'Emetti certificato di corso completo (MTOE-ES-04)',
      child: FilledButton.icon(
        onPressed: _busy || eligibleEs04.isEmpty
            ? null
            : () => _openIssueDialog(
                  course: true,
                  candidates: eligibleEs04,
                  passedByAttendee: passedByAttendee,
                ),
        icon: const Icon(Icons.verified_outlined, size: 17),
        label: const Text('Emetti ES-04'),
        style: FilledButton.styleFrom(
          backgroundColor: kPrimary,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
    );

    final es05Btn = Tooltip(
      message: eligibleEs05.isEmpty
          ? 'Nessun frequentatore ha esami di modulo superati'
          : 'Emetti certificato per esami di modulo (MTOE-ES-05)',
      child: OutlinedButton.icon(
        onPressed: _busy || eligibleEs05.isEmpty
            ? null
            : () => _openIssueDialog(
                  course: false,
                  candidates: eligibleEs05,
                  passedByAttendee: passedByAttendee,
                ),
        icon: const Icon(Icons.fact_check_outlined, size: 17),
        label: const Text('Emetti ES-05'),
        style: OutlinedButton.styleFrom(
          foregroundColor: kPrimary,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
    );

    final orgBtn = Tooltip(
      message: hasApproval
          ? 'Modifica indirizzo e approvazione MTO sui certificati'
          : 'Configura indirizzo e approvazione MTO prima dell\'emissione',
      child: TextButton.icon(
        onPressed: _busy ? null : _editOrg,
        icon: Icon(
          Icons.edit_note,
          color: hasApproval ? kTextDim : kWarning,
          size: 19,
        ),
        label: Text(
          'Dati MTO',
          style: TextStyle(color: hasApproval ? kTextDim : kWarning),
        ),
      ),
    );

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.workspace_premium_outlined,
                color: kPrimary, size: 18),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Emissione certificati',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: kText,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(left: 8),
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          '${eligibleEs04.length}/${widget.attendees.length} idonei ES-04 (corso completo) · '
          '${eligibleEs05.length}/${widget.attendees.length} idonei ES-05 (esami di modulo)',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: kTextDim, fontSize: 11.5),
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kPrimary.withValues(alpha: 0.35)),
      ),
      child: wide
          ? Row(
              children: [
                Expanded(child: titleBlock),
                const SizedBox(width: 14),
                es04Btn,
                const SizedBox(width: 8),
                es05Btn,
                const SizedBox(width: 12),
                Container(width: 1, height: 28, color: kBorder),
                const SizedBox(width: 6),
                orgBtn,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                titleBlock,
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [es04Btn, es05Btn, orgBtn],
                ),
              ],
            ),
    );
  }

  Widget _buildRegistryPanel({
    required List<Map<String, dynamic>> visibleCerts,
    required int activeCount,
    required int revokedCount,
    required Map<String, AppUser> attendeeById,
    required Map<String, List<(String, String, DateTime)>> passedByAttendee,
    required Map<String, String> numById,
    required bool scrollable,
  }) {
    final selectedUser =
        _selectedAttendeeId != null ? attendeeById[_selectedAttendeeId] : null;
    final subtitleParts = <String>[
      '$activeCount ${activeCount == 1 ? 'valido' : 'validi'}',
      if (revokedCount > 0)
        '$revokedCount ${revokedCount == 1 ? 'revocato' : 'revocati'}',
      'ristampa, sostituisci o revoca riga per riga',
    ];

    final emptyWidget = Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              selectedUser != null
                  ? 'Nessun certificato emesso per ${selectedUser.fullName}.'
                  : 'Nessun certificato emesso per questo corso.\nUsa «Emetti ES-04» o «Emetti ES-05» nella barra in alto.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: kTextDim, fontSize: 13),
            ),
            if (selectedUser != null) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => setState(() => _selectedAttendeeId = null),
                child: const Text('Mostra tutti i certificati'),
              ),
            ],
          ],
        ),
      ),
    );

    Widget buildRow(Map<String, dynamic> c) {
      final aid = c['attendee_id'] as String?;
      final attendee = aid != null ? attendeeById[aid] : null;
      final passed = aid != null ? (passedByAttendee[aid] ?? const []) : const [];
      final isCourseCert = c['type'] == 'ES-04';
      final canReissue = attendee != null &&
          (isCourseCert
              ? widget.modules.isNotEmpty &&
                  passed.length == widget.modules.length
              : passed.isNotEmpty);
      final replacesId = c['replaces'] as String?;
      return _certRow(
        c,
        attendeeLabel: attendee?.fullName ?? (c['name'] as String? ?? ''),
        replacesNumber: replacesId != null ? numById[replacesId] : null,
        onReissue: canReissue
            ? () => _openIssueDialog(
                  course: isCourseCert,
                  candidates: [attendee],
                  passedByAttendee: passedByAttendee,
                  fixedAttendee: attendee,
                  replaces: c['id'] as String?,
                  replacesNumber: c['number'] as String?,
                )
            : null,
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: scrollable ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: kPrimary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.description_outlined,
                      color: kPrimary, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Registro certificati (${visibleCerts.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kText,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      Text(
                        subtitleParts.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kTextDim, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                if (selectedUser != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 190),
                    child: InputChip(
                      label: Text(
                        selectedUser.fullName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                      onDeleted: () => setState(() => _selectedAttendeeId = null),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1, color: kBorder),
          if (scrollable)
            Expanded(
              child: visibleCerts.isEmpty
                  ? emptyWidget
                  : ListView.builder(
                      padding: const EdgeInsets.all(10),
                      itemCount: visibleCerts.length,
                      itemBuilder: (_, i) => buildRow(visibleCerts[i]),
                    ),
            )
          else if (visibleCerts.isEmpty)
            emptyWidget
          else
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [for (final c in visibleCerts) buildRow(c)],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEligibilityPanel({
    required Map<String, List<(String, String, DateTime)>> passedByAttendee,
    required Map<String, int> activeCertsByAttendee,
    required bool scrollable,
  }) {
    Widget buildAttendeeRow(AppUser a) {
      final passed = passedByAttendee[a.id] ?? const [];
      final all = widget.modules.isNotEmpty &&
          passed.length == widget.modules.length;
      final partial = !all && passed.isNotEmpty;
      final selected = _selectedAttendeeId == a.id;
      final myActive = activeCertsByAttendee[a.id] ?? 0;

      final (String statusLabel, Color statusColor) = all
          ? ('Idoneo ES-04', kAccent)
          : partial
              ? ('Solo ES-05', kPrimary)
              : ('In attesa', kTextDim);

      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: selected ? kPrimary.withValues(alpha: 0.12) : kCard,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() {
              _selectedAttendeeId = selected ? null : a.id;
            }),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected ? kPrimary : kBorder,
                  width: selected ? 1.4 : 1.0,
                ),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: statusColor.withValues(alpha: 0.16),
                    child: Text(
                      a.cognome.isNotEmpty ? a.cognome[0].toUpperCase() : '?',
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          a.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kText,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Esami superati ${passed.length}/${widget.modules.length}'
                          '${myActive > 0 ? ' · $myActive ${myActive == 1 ? 'certificato' : 'certificati'}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: kTextDim, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      statusLabel,
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    const emptyAttendees = Padding(
      padding: EdgeInsets.all(24),
      child: Center(
        child: Text(
          'Nessun frequentatore iscritto',
          style: TextStyle(color: kTextDim, fontSize: 13),
        ),
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: scrollable ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: kAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.people_outline,
                      color: kAccent, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Idoneità frequentatori (${widget.attendees.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kText,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      const Text(
                        'Seleziona per filtrare il registro o pre-selezionare l\'emissione',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: kTextDim, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: kBorder),
          if (scrollable)
            Expanded(
              child: widget.attendees.isEmpty
                  ? emptyAttendees
                  : ListView.builder(
                      padding: const EdgeInsets.all(10),
                      itemCount: widget.attendees.length,
                      itemBuilder: (_, i) =>
                          buildAttendeeRow(widget.attendees[i]),
                    ),
            )
          else if (widget.attendees.isEmpty)
            emptyAttendees
          else
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [
                  for (final a in widget.attendees) buildAttendeeRow(a),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _certRow(
    Map<String, dynamic> c, {
    required String attendeeLabel,
    String? replacesNumber,
    VoidCallback? onReissue,
  }) {
    final revoked = c['revoked_at'] != null;
    final type = c['type'] as String? ?? '';
    final isEs04 = type == 'ES-04';
    final typeColor = revoked ? kTextDim : (isEs04 ? kPrimary : kAccent);
    final mods = (c['modules'] as List).map((m) => m['code']).join(', ');
    final issuedDate = _fmt.format(DateTime.parse(c['issued_at'] as String));

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${c['number']}',
              style: TextStyle(
                color: revoked ? kTextDim : kText,
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
                decoration: revoked ? TextDecoration.lineThrough : null,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: typeColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                type,
                style: TextStyle(
                  color: typeColor,
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (attendeeLabel.isNotEmpty)
              Text(
                attendeeLabel,
                style: TextStyle(
                  color: revoked ? kTextDim : kText,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  decoration: revoked ? TextDecoration.lineThrough : null,
                ),
              ),
            if (revoked)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: kError.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'Revocato',
                  style: TextStyle(
                    color: kError,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          [
            'Emesso il $issuedDate',
            if (mods.isNotEmpty) 'Moduli: $mods',
            if (replacesNumber != null) 'sostituisce $replacesNumber',
            if (revoked)
              'revocato il ${_fmt.format(DateTime.parse(c['revoked_at'] as String))}',
          ].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: kTextDim, fontSize: 11),
        ),
      ],
    );

    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Ristampa PDF',
          icon: const Icon(Icons.download_outlined, size: 19, color: kTextDim),
          visualDensity: VisualDensity.compact,
          onPressed: _busy
              ? null
              : () => _run(() => PdfExportService.downloadCertificate(
                  c, _ref.certificateOrg())),
        ),
        if (!revoked) ...[
          if (onReissue != null)
            IconButton(
              tooltip:
                  'Sostituisci (emetti un nuovo certificato al posto di questo, poi revocalo)',
              icon: const Icon(Icons.restart_alt, size: 19, color: kTextDim),
              visualDensity: VisualDensity.compact,
              onPressed: _busy ? null : onReissue,
            ),
          IconButton(
            tooltip: 'Revoca certificato',
            icon: const Icon(Icons.block, size: 19, color: kError),
            visualDensity: VisualDensity.compact,
            onPressed: _busy ? null : () => _revoke(c),
          ),
        ],
      ],
    );

    return Card(
      color: kCard,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: revoked ? kBorder : kAccent.withValues(alpha: 0.25),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: LayoutBuilder(
          builder: (_, constraints) {
            if (constraints.maxWidth >= 420) {
              return Row(
                children: [
                  Icon(
                    revoked ? Icons.block : Icons.verified_outlined,
                    size: 18,
                    color: revoked ? kError : kAccent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: info),
                  const SizedBox(width: 6),
                  actions,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        revoked ? Icons.block : Icons.verified_outlined,
                        size: 18,
                        color: revoked ? kError : kAccent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: info),
                  ],
                ),
                const SizedBox(height: 4),
                Align(alignment: Alignment.centerRight, child: actions),
              ],
            );
          },
        ),
      ),
    );
  }
}
