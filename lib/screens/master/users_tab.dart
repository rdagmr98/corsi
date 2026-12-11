import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/reference_models.dart';
import '../../models/user_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/amc_service.dart';
import '../../services/conferimento.dart';
import '../../services/course_service.dart';
import '../../services/gh_db_service.dart';
import '../../services/grade_service.dart';
import '../../services/password_reset.dart';
import '../../services/reference_service.dart';
import '../../services/user_service.dart';
import '../../theme.dart';
import '../../utils/snackbar.dart';
import 'currency_dashboard_widgets.dart';
import 'users_master_detail_widgets.dart';

class UsersTab extends ConsumerStatefulWidget {
  const UsersTab({super.key});

  @override
  ConsumerState<UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends ConsumerState<UsersTab> {
  final _userService = UserService();
  final _refService = ReferenceService();
  final _gradeService = GradeService();
  final _db = GhDbService();
  final _searchCtrl = TextEditingController();
  final _revision = ValueNotifier<int>(0);

  List<AppUser> _users = [];
  UserRole? _filterRole;
  UserStatusFilter _statusFilter = UserStatusFilter.all;
  String? _selectedUserId;
  final Set<String> _busyResetIds = {};

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _revision.dispose();
    super.dispose();
  }

  void _load() {
    setState(() => _users = _userService.getAllUsers());
    _revision.value++;
  }

  Future<void> _reload() async {
    await ref.read(authProvider).reloadDb();
    if (mounted) _load();
  }

  Map<String, List<String>> _coursesByUser() {
    final map = <String, List<String>>{};
    for (final c in CourseService().getAllCourses()) {
      for (final id in c.attendeeIds) {
        final list = map.putIfAbsent(id, () => []);
        if (!list.contains(c.title)) list.add(c.title);
      }
      for (final id in c.directorIds) {
        final list = map.putIfAbsent(id, () => []);
        if (!list.contains(c.title)) list.add(c.title);
      }
    }
    return map;
  }

  Map<String, List<String>> _amcGrid(bool theory) {
    final key = theory ? 'theoryGrid' : 'practiceGrid';
    final raw = _db.amcData[key] as Map<String, dynamic>? ?? const {};
    return raw.map((k, v) => MapEntry(k, List<String>.from(v as List? ?? const [])));
  }

  Map<String, InstructorGoSummary> _instructorSummaries() {
    final now = DateTime.now();
    final latestAmend = _refService.latestMtoeAmendment();
    final amendNumber = (latestAmend?['n'] as num?)?.toInt();
    final theoryGrid = _amcGrid(true);
    final practiceGrid = _amcGrid(false);

    final out = <String, InstructorGoSummary>{};
    for (final u in _users) {
      if (u.userRole != UserRole.instructor) continue;
      final teachH = _gradeService.getTeachingHoursRollingYear(u.id);
      final profH = _gradeService.getProfessionalUpdateHoursLast2Years(u.id);
      final grace = _gradeService.ojtGrace(u, now: now);
      final goT = teachH >= 6 || grace.teach;
      final goP = profH >= 35 || grace.prof;
      final goDaa =
          u.daaExpiry == null || u.goOverride || u.daaExpiry!.isAfter(now);
      final mtoeAcked = GradeService.mtoeAcked(u, latestAmend);
      out[u.id] = InstructorGoSummary(
        isGo: mtoeAcked && goT && goP,
        teachH: teachH,
        profH: profH,
        goT: goT,
        goP: goP,
        goDaa: goDaa,
        mtoeAcked: mtoeAcked,
        amendmentNumber: amendNumber,
        theoryCodes: ConferimentoData.teachable(theoryGrid, u.id),
        practiceCodes: ConferimentoData.teachable(practiceGrid, u.id),
      );
    }
    return out;
  }

  ({Set<String> theory, Set<String> practice}) _computeTeachable(
    Set<String> quals,
  ) =>
      (
        theory: _refService.teachableSubmodules(quals, theory: true),
        practice: _refService.teachableSubmodules(quals, theory: false),
      );

  Future<void> _resetPassword(AppUser u) async {
    final temp = generateTempPassword();
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Reimposta password', style: TextStyle(color: kText)),
        content: SizedBox(
          width: wideDialogW(context, 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                u.passwordResetRequested
                    ? '${u.fullName} ha chiesto il reset della password.'
                    : 'Reimpostare la password di ${u.fullName}?',
                style: const TextStyle(color: kText),
              ),
              const SizedBox(height: 12),
              const Text(
                'Password temporanea',
                style: TextStyle(color: kTextDim, fontSize: 12),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: kSurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kBorder),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        temp,
                        style: const TextStyle(
                          color: kAccent,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copia password temporanea',
                      icon: const Icon(Icons.copy, size: 18, color: kTextDim),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: temp));
                        showAppInfo('Password temporanea copiata.');
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Annotala e comunicala di persona dopo aver verificato l\'identità: '
                'al primo accesso dovrà sceglierne una nuova.',
                style: TextStyle(color: kTextDim, fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annulla', style: TextStyle(color: kTextDim)),
          ),
          if (u.passwordResetRequested)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'dismiss'),
              child: const Text(
                'Rifiuta richiesta',
                style: TextStyle(color: kTextDim),
              ),
            ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, 'reset'),
            child: const Text('Reimposta'),
          ),
        ],
      ),
    );
    if (action == null) return;
    setState(() => _busyResetIds.add(u.id));
    try {
      if (action == 'reset') {
        await _userService.resetPassword(u.id, temp);
        showAppInfo('Password temporanea impostata per ${u.fullName}.');
      } else {
        await _userService.dismissPasswordResetRequest(u.id);
        showAppInfo('Richiesta di reset per ${u.fullName} rifiutata.');
      }
    } catch (e) {
      showAppError('Operazione non riuscita: $e');
      return;
    } finally {
      if (mounted) setState(() => _busyResetIds.remove(u.id));
    }
    if (mounted) _load();
  }

  Future<void> _dismissResetRequest(AppUser u) async {
    if (_busyResetIds.contains(u.id)) return;
    setState(() => _busyResetIds.add(u.id));
    try {
      await _userService.dismissPasswordResetRequest(u.id);
      showAppInfo('Richiesta di reset per ${u.fullName} rifiutata.');
    } catch (e) {
      showAppError('Operazione non riuscita: $e');
      return;
    } finally {
      if (mounted) setState(() => _busyResetIds.remove(u.id));
    }
    if (mounted) _load();
  }

  Future<void> _toggleActive(AppUser u) async {
    if (u.isActive) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: kCard,
          title: const Text('Disattiva utente', style: TextStyle(color: kText)),
          content: Text(
            'Disattivare ${u.fullName}? L\'utente non potrà accedere all\'app, '
            'ma lo storico resterà conservato.',
            style: const TextStyle(color: kTextDim),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annulla', style: TextStyle(color: kTextDim)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: kWarning, foregroundColor: kBg),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Disattiva'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await _userService.updateUser(u.copyWith(isActive: !u.isActive));
      showAppInfo(
        u.isActive ? '${u.fullName} disattivato.' : '${u.fullName} riattivato.',
      );
    } catch (e) {
      showAppError('Aggiornamento stato non riuscito: $e');
      return;
    }
    if (mounted) _load();
  }

  Future<bool> _saveUserProfile(AppUser user, UserProfileDraft draft) async {
    final isInstructor = draft.role == UserRole.instructor;
    final isTeachingRole =
        isInstructor || draft.role == UserRole.courseDirector;
    try {
      await _userService.updateUser(
        user.copyWith(
          nome: draft.nome,
          cognome: draft.cognome,
          email: draft.email,
          username: draft.username,
          role: draft.role.value,
          // il grado dei frequentatori stava in titolo: via anche quello
          titolo: draft.role == UserRole.attendee ? null : user.titolo,
          mamlNumber: isTeachingRole ? draft.mamlNumber : user.mamlNumber,
        ),
      );
      if (draft.newPassword.isNotEmpty) {
        await _userService.updatePassword(user.id, draft.newPassword);
      }
      showAppInfo('Anagrafica di ${draft.cognome} ${draft.nome} aggiornata.');
    } catch (e) {
      showAppError('Salvataggio non riuscito: $e');
      return false;
    }
    if (mounted) _load();
    return true;
  }

  Future<bool> _saveUserQualifications(AppUser user, Set<String> quals) async {
    try {
      await _userService.updateUser(
        user.copyWith(qualifications: quals.toList()),
      );
      await AmcService().applyQualifications(user.id, quals);
      showAppInfo('Qualifiche AMC di ${user.fullName} aggiornate.');
    } catch (e) {
      showAppError('Salvataggio qualifiche non riuscito: $e');
      return false;
    }
    if (mounted) _load();
    return true;
  }

  Future<bool> _deleteUser(AppUser u) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Elimina utente', style: TextStyle(color: kText)),
        content: Text(
          'Eliminare definitivamente ${u.fullName}?',
          style: const TextStyle(color: kTextDim),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kError),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (ok != true) return false;
    try {
      await _userService.deleteUser(u.id);
      if (_selectedUserId == u.id) _selectedUserId = null;
      showAppInfo('${u.fullName} eliminato.');
    } catch (e) {
      showAppError('Eliminazione non riuscita: $e');
      return false;
    }
    if (mounted) _load();
    return true;
  }

  Future<void> _showCreateUserDialog() async {
    final nomeCtrl = TextEditingController();
    final cognomeCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final mamlCtrl = TextEditingController();
    final birthCtrl = TextEditingController();
    UserRole selectedRole = _filterRole ?? UserRole.attendee;

    final allQuals = _refService.amcQualifications();
    final qualGroups = <String, List<AmcQualification>>{};
    for (final q in allQuals) {
      qualGroups.putIfAbsent(q.group, () => []).add(q);
    }
    final selQuals = <String>{};
    String? dlgError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final isTeachingRole = selectedRole == UserRole.instructor ||
              selectedRole == UserRole.courseDirector;
          final screenW = MediaQuery.sizeOf(ctx).width;
          final wide = isTeachingRole && screenW >= 820;

          final base = <Widget>[
            LabeledField(
              label: 'Cognome',
              child: TextField(
                controller: cognomeCtrl,
                style: const TextStyle(color: kText, fontSize: 13),
                decoration: const InputDecoration(isDense: true),
              ),
            ),
            const SizedBox(height: 10),
            LabeledField(
              label: 'Nome',
              child: TextField(
                controller: nomeCtrl,
                style: const TextStyle(color: kText, fontSize: 13),
                decoration: const InputDecoration(isDense: true),
              ),
            ),
            const SizedBox(height: 10),
            LabeledField(
              label: 'Email (opzionale)',
              child: TextField(
                controller: emailCtrl,
                style: const TextStyle(color: kText, fontSize: 13),
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: 'nome.cognome@esempio.it',
                ),
              ),
            ),
            const SizedBox(height: 10),
            LabeledField(
              label: 'Username',
              child: TextField(
                controller: usernameCtrl,
                style: const TextStyle(color: kText, fontSize: 13),
                decoration: const InputDecoration(isDense: true),
              ),
            ),
            const SizedBox(height: 10),
            LabeledField(
              label: 'Password',
              child: TextField(
                controller: passwordCtrl,
                obscureText: true,
                style: const TextStyle(color: kText, fontSize: 13),
                decoration: const InputDecoration(isDense: true),
              ),
            ),
            const SizedBox(height: 10),
            LabeledField(
              label: 'Ruolo',
              child: DropdownButtonFormField<UserRole>(
                key: ValueKey(selectedRole),
                initialValue: selectedRole,
                isExpanded: true,
                dropdownColor: kSurface,
                style: const TextStyle(color: kText, fontSize: 13),
                decoration: const InputDecoration(isDense: true),
                items: UserRole.values
                    .map(
                      (r) => DropdownMenuItem(
                        value: r,
                        child: Text(r.label, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) =>
                    setDlg(() => selectedRole = v ?? selectedRole),
              ),
            ),
            if (dlgError != null) ...[
              const SizedBox(height: 10),
              Text(
                dlgError!,
                style: const TextStyle(color: kError, fontSize: 12),
              ),
            ],
          ];

          final extra = <Widget>[
            if (selectedRole == UserRole.attendee)
              LabeledField(
                label: 'Data e luogo di nascita (certificati)',
                child: TextField(
                  controller: birthCtrl,
                  style: const TextStyle(color: kText, fontSize: 13),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'es. 1 January 2000, Viterbo',
                  ),
                ),
              ),
            if (isTeachingRole)
              LabeledField(
                label: 'N. MAML',
                child: TextField(
                  controller: mamlCtrl,
                  style: const TextStyle(color: kText, fontSize: 13),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'es. IT.EMAR66.EI000123',
                  ),
                ),
              ),
            if (selectedRole == UserRole.instructor && allQuals.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(color: kBorder, height: 1),
              const SizedBox(height: 10),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Qualifiche istruttore (AMC)',
                  style: TextStyle(
                    color: kText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'I sottomoduli insegnabili vengono assegnati in automatico secondo l\'Annesso al paragrafo 3.6 dell\'MTOE.',
                style: TextStyle(color: kTextDim, fontSize: 11),
              ),
              const SizedBox(height: 10),
              for (final entry in qualGroups.entries) ...[
                if (entry.key.isNotEmpty) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      entry.key,
                      style: const TextStyle(
                        color: kTextDim,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final q in entry.value)
                        FilterChip(
                          label: Text(
                            q.label,
                            style: TextStyle(
                              fontSize: 11,
                              color: selQuals.contains(q.id)
                                  ? Colors.white
                                  : kTextDim,
                            ),
                          ),
                          selected: selQuals.contains(q.id),
                          selectedColor: kPrimary,
                          checkmarkColor: Colors.white,
                          backgroundColor: kSurface,
                          visualDensity: VisualDensity.compact,
                          onSelected: (v) => setDlg(() {
                            v ? selQuals.add(q.id) : selQuals.remove(q.id);
                          }),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: kSurface,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Sottomoduli insegnabili: '
                  '${_refService.teachableSubmodules(selQuals, theory: true).length} teoria · '
                  '${_refService.teachableSubmodules(selQuals, theory: false).length} pratica',
                  style: const TextStyle(color: kAccent, fontSize: 12),
                ),
              ),
            ],
          ];

          return AlertDialog(
            backgroundColor: kCard,
            title: const Text('Nuovo utente', style: TextStyle(color: kText)),
            content: SizedBox(
              width: wide ? (screenW - 96).clamp(0.0, 960.0) : 440,
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: base,
                              ),
                            ),
                            const SizedBox(width: 24),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: extra,
                              ),
                            ),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ...base,
                            if (isTeachingRole) const SizedBox(height: 12),
                            ...extra,
                          ],
                        ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Annulla', style: TextStyle(color: kTextDim)),
              ),
              ElevatedButton(
                onPressed: () async {
                  final nome = nomeCtrl.text.trim();
                  final cognome = cognomeCtrl.text.trim();
                  final username = usernameCtrl.text.trim();
                  final password = passwordCtrl.text.trim();
                  final err = nome.isEmpty || cognome.isEmpty || username.isEmpty
                      ? 'Cognome, nome e username sono obbligatori.'
                      : password.isEmpty
                          ? 'Inserisci la password del nuovo utente.'
                          : _users.any(
                              (o) =>
                                  (o.username ?? '').toLowerCase() ==
                                  username.toLowerCase(),
                            )
                              ? 'Username «$username» già usato da un altro utente.'
                              : null;
                  if (err != null) {
                    setDlg(() => dlgError = err);
                    return;
                  }
                  Navigator.pop(ctx);
                  final isInstructor = selectedRole == UserRole.instructor;
                  final maml = mamlCtrl.text.trim();
                  try {
                    final created = await _userService.createUser(
                      nome: nome,
                      cognome: cognome,
                      email: emailCtrl.text.trim().isEmpty
                          ? null
                          : emailCtrl.text.trim(),
                      username: username,
                      password: password,
                      role: selectedRole,
                      qualifications: isInstructor ? selQuals.toList() : null,
                      mamlNumber: isTeachingRole && maml.isNotEmpty ? maml : null,
                      nascita: selectedRole == UserRole.attendee
                          ? birthCtrl.text.trim()
                          : null,
                    );
                    if (isInstructor) {
                      await AmcService().applyQualifications(
                        created.id,
                        selQuals,
                      );
                    }
                    _selectedUserId = created.id;
                    showAppInfo('${created.fullName} creato.');
                  } catch (e) {
                    showAppError('Salvataggio non riuscito: $e');
                  } finally {
                    if (mounted) _load();
                  }
                },
                child: const Text('Crea utente'),
              ),
            ],
          );
        },
      ),
    );

    nomeCtrl.dispose();
    cognomeCtrl.dispose();
    emailCtrl.dispose();
    usernameCtrl.dispose();
    passwordCtrl.dispose();
    mamlCtrl.dispose();
    birthCtrl.dispose();
  }

  /// Su schermi stretti (< 1100 px) apre il pannello dettaglio in un dialogo
  /// sincronizzato live tramite [_revision] (niente Navigator.push).
  Future<void> _openNarrowDetailDialog(String userId) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        final size = MediaQuery.sizeOf(dialogCtx);
        final inset = size.width < 600 ? 10.0 : 24.0;
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: EdgeInsets.all(inset),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 760,
              maxHeight: size.height * 0.92,
            ),
            child: ValueListenableBuilder<int>(
              valueListenable: _revision,
              builder: (ctx, rev, child) {
                final u = _users.where((x) => x.id == userId).firstOrNull;
                if (u == null) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (Navigator.of(dialogCtx).canPop()) {
                      Navigator.of(dialogCtx).pop();
                    }
                  });
                  return const SizedBox.shrink();
                }
                final currentUid = ref.read(authProvider).currentUser?.id;
                final coursesOf = _coursesByUser();
                final goByUser = _instructorSummaries();
                final allQuals = _refService.amcQualifications();
                return UserDetailPanel(
                  key: ValueKey('dlg_${u.id}'),
                  user: u,
                  allUsers: _users,
                  courses: coursesOf[u.id] ?? const [],
                  goSummary: goByUser[u.id],
                  allQualifications: allQuals,
                  computeTeachable: _computeTeachable,
                  isCurrentUser: currentUid == u.id,
                  busyReset: _busyResetIds.contains(u.id),
                  onClose: () => Navigator.of(dialogCtx).pop(),
                  onSaveProfile: (draft) => _saveUserProfile(u, draft),
                  onSaveQualifications: (quals) =>
                      _saveUserQualifications(u, quals),
                  onApproveReset: () => _resetPassword(u),
                  onRejectReset: () => _dismissResetRequest(u),
                  onResetPassword: () => _resetPassword(u),
                  onToggleActive: () => _toggleActive(u),
                  onDelete: () async {
                    final deleted = await _deleteUser(u);
                    if (deleted && dialogCtx.mounted) {
                      Navigator.of(dialogCtx).pop();
                    }
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }

  void _selectUser(AppUser u, {required bool isDesktop}) {
    setState(() => _selectedUserId = u.id);
    if (!isDesktop) {
      _openNarrowDetailDialog(u.id);
    }
  }

  void _applyFilterUpdate({
    required UserRole? nextRole,
    required UserStatusFilter nextStatus,
    required Map<String, InstructorGoSummary> goByUser,
  }) {
    setState(() {
      _filterRole = nextRole;
      _statusFilter = nextStatus;
      final nextFiltered = filterAndSortUsers(
        _users,
        search: _searchCtrl.text,
        role: _filterRole,
        status: _statusFilter,
        goByUser: goByUser,
      );
      if (_selectedUserId != null &&
          !nextFiltered.any((u) => u.id == _selectedUserId)) {
        _selectedUserId = nextFiltered.isNotEmpty ? nextFiltered.first.id : null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentUid = ref.watch(authProvider).currentUser?.id;
    final coursesOf = _coursesByUser();
    final goByUser = _instructorSummaries();
    final allQuals = _refService.amcQualifications();
    final q = _searchCtrl.text;

    final resetRequests = pendingPasswordResets(_users);
    final filtered = filterAndSortUsers(
      _users,
      search: q,
      role: _filterRole,
      status: _statusFilter,
      goByUser: goByUser,
    );

    // Conteggi pillole ruolo (coerenti con ricerca e filtro stato correnti)
    final roleBase = _users
        .where(
          (u) =>
              matchesUserSearch(u, q) &&
              matchesUserStatus(u, _statusFilter, goByUser: goByUser),
        )
        .toList();

    // Conteggi pillole stato (coerenti con ricerca e filtro ruolo correnti)
    final statusBase = _users
        .where(
          (u) =>
              matchesUserSearch(u, q) &&
              (_filterRole == null || u.userRole == _filterRole),
        )
        .toList();
    final activeCount = statusBase.where((u) => u.isActive).length;
    final inactiveCount = statusBase.where((u) => !u.isActive).length;
    final resetFilterCount =
        statusBase.where((u) => u.passwordResetRequested).length;
    final noGoCount = statusBase
        .where(
          (u) =>
              u.userRole == UserRole.instructor &&
              u.isActive &&
              goByUser[u.id]?.isGo == false,
        )
        .length;

    final hasFilters = _filterRole != null ||
        _statusFilter != UserStatusFilter.all ||
        q.trim().isNotEmpty;

    AppUser? selectedUser;
    if (_selectedUserId != null) {
      selectedUser = _users.where((u) => u.id == _selectedUserId).firstOrNull;
    }
    selectedUser ??= filtered.isNotEmpty ? filtered.first : null;

    return LayoutBuilder(
      builder: (context, box) {
        final isDesktop = box.maxWidth >= kUsersDesktopBreakpoint;
        final hPad = isDesktop ? 24.0 : 16.0;

        final masterPane = Container(
          decoration: BoxDecoration(
            color: kSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: kBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Ricerca + filtri ruolo e stato con conteggi ─────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _searchCtrl,
                      style: const TextStyle(color: kText, fontSize: 12.5),
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        hintText: 'Cerca cognome, nome, username o MAML…',
                        prefixIcon: const Icon(
                          Icons.search,
                          size: 18,
                          color: kTextDim,
                        ),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 36,
                        ),
                        suffixIcon: _searchCtrl.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Pulisci ricerca',
                                icon: const Icon(
                                  Icons.clear,
                                  size: 16,
                                  color: kTextDim,
                                ),
                                onPressed: _searchCtrl.clear,
                              ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        CurrencyFilterPill(
                          label: 'Tutti (${roleBase.length})',
                          selected: _filterRole == null,
                          color: kPrimary,
                          onTap: () => _applyFilterUpdate(
                            nextRole: null,
                            nextStatus: _statusFilter,
                            goByUser: goByUser,
                          ),
                        ),
                        for (final r in UserRole.values)
                          CurrencyFilterPill(
                            label:
                                '${shortRoleLabel(r)} (${roleBase.where((u) => u.userRole == r).length})',
                            selected: _filterRole == r,
                            color: roleColorOf(r),
                            onTap: () => _applyFilterUpdate(
                              nextRole: _filterRole == r ? null : r,
                              nextStatus: _statusFilter,
                              goByUser: goByUser,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        CurrencyFilterPill(
                          label: 'Attivi ($activeCount)',
                          selected: _statusFilter == UserStatusFilter.active,
                          color: kAccent,
                          onTap: () => _applyFilterUpdate(
                            nextRole: _filterRole,
                            nextStatus: _statusFilter == UserStatusFilter.active
                                ? UserStatusFilter.all
                                : UserStatusFilter.active,
                            goByUser: goByUser,
                          ),
                        ),
                        CurrencyFilterPill(
                          label: 'Disattivati ($inactiveCount)',
                          selected: _statusFilter == UserStatusFilter.inactive,
                          color: kError,
                          onTap: () => _applyFilterUpdate(
                            nextRole: _filterRole,
                            nextStatus:
                                _statusFilter == UserStatusFilter.inactive
                                    ? UserStatusFilter.all
                                    : UserStatusFilter.inactive,
                            goByUser: goByUser,
                          ),
                        ),
                        if (resetFilterCount > 0 ||
                            _statusFilter == UserStatusFilter.resetRequested)
                          CurrencyFilterPill(
                            label: 'Reset ($resetFilterCount)',
                            selected:
                                _statusFilter == UserStatusFilter.resetRequested,
                            color: kWarning,
                            onTap: () => _applyFilterUpdate(
                              nextRole: _filterRole,
                              nextStatus: _statusFilter ==
                                      UserStatusFilter.resetRequested
                                  ? UserStatusFilter.all
                                  : UserStatusFilter.resetRequested,
                              goByUser: goByUser,
                            ),
                          ),
                        if ((_filterRole == null ||
                                _filterRole == UserRole.instructor) &&
                            (noGoCount > 0 ||
                                _statusFilter == UserStatusFilter.noGo))
                          CurrencyFilterPill(
                            label: 'NO GO ($noGoCount)',
                            selected: _statusFilter == UserStatusFilter.noGo,
                            color: kError,
                            onTap: () => _applyFilterUpdate(
                              nextRole: _filterRole,
                              nextStatus: _statusFilter == UserStatusFilter.noGo
                                  ? UserStatusFilter.all
                                  : UserStatusFilter.noGo,
                              goByUser: goByUser,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${filtered.length} di ${_users.length} utenti',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: kTextDim,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                        if (hasFilters)
                          TextButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              _applyFilterUpdate(
                                nextRole: null,
                                nextStatus: UserStatusFilter.all,
                                goByUser: goByUser,
                              );
                            },
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            child: const Text(
                              'Azzera',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              // ── Banner richieste reset password (sempre visibile in cima) ─
              if (resetRequests.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: PasswordResetBanner(
                    requests: resetRequests,
                    busyIds: _busyResetIds,
                    onApprove: _resetPassword,
                    onReject: _dismissResetRequest,
                    onSelectUser: (u) => _selectUser(u, isDesktop: isDesktop),
                  ),
                ),

              const Divider(height: 1, color: kBorder),

              // ── Elenco utenti compatto ──────────────────────────────────
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            _users.isEmpty
                                ? 'Nessun utente registrato'
                                : 'Nessun utente corrisponde ai filtri selezionati',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: kTextDim,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(10),
                        itemCount: filtered.length,
                        separatorBuilder: (ctx, idx) => const SizedBox(height: 5),
                        itemBuilder: (_, i) {
                          final u = filtered[i];
                          return UserCompactTile(
                            user: u,
                            selected: isDesktop && selectedUser?.id == u.id,
                            courses: coursesOf[u.id] ?? const [],
                            goSummary: goByUser[u.id],
                            onTap: () => _selectUser(u, isDesktop: isDesktop),
                          );
                        },
                      ),
              ),
            ],
          ),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Testata a tutta larghezza ─────────────────────────────────
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 10),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'Utenti',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      if (resetRequests.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        UserStatusBadge(
                          label: resetRequests.length == 1
                              ? '1 reset pendente'
                              : '${resetRequests.length} reset pendenti',
                          color: kWarning,
                          icon: Icons.lock_reset,
                        ),
                      ],
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Ricarica',
                        icon: const Icon(Icons.refresh, color: kTextDim),
                        onPressed: _reload,
                      ),
                      ElevatedButton.icon(
                        onPressed: _showCreateUserDialog,
                        icon: const Icon(Icons.person_add, size: 17),
                        label: const Text('Nuovo utente'),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // ── Corpo: split master-detail su desktop (>= 1100 px),
            //    lista singola con apertura dialogo su schermi stretti ──────
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 16),
                child: isDesktop
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: (box.maxWidth * 0.36).clamp(400.0, 520.0),
                            child: masterPane,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: selectedUser == null
                                ? Container(
                                    decoration: BoxDecoration(
                                      color: kSurface,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: kBorder),
                                    ),
                                    alignment: Alignment.center,
                                    padding: const EdgeInsets.all(24),
                                    child: const Text(
                                      'Seleziona un utente dall\'elenco per consultare o modificare il profilo.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: kTextDim,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  )
                                : UserDetailPanel(
                                    key: ValueKey(selectedUser.id),
                                    user: selectedUser,
                                    allUsers: _users,
                                    courses:
                                        coursesOf[selectedUser.id] ?? const [],
                                    goSummary: goByUser[selectedUser.id],
                                    allQualifications: allQuals,
                                    computeTeachable: _computeTeachable,
                                    isCurrentUser:
                                        currentUid == selectedUser.id,
                                    busyReset: _busyResetIds
                                        .contains(selectedUser.id),
                                    onSaveProfile: (draft) => _saveUserProfile(
                                      selectedUser!,
                                      draft,
                                    ),
                                    onSaveQualifications: (quals) =>
                                        _saveUserQualifications(
                                          selectedUser!,
                                          quals,
                                        ),
                                    onApproveReset: () =>
                                        _resetPassword(selectedUser!),
                                    onRejectReset: () =>
                                        _dismissResetRequest(selectedUser!),
                                    onResetPassword: () =>
                                        _resetPassword(selectedUser!),
                                    onToggleActive: () =>
                                        _toggleActive(selectedUser!),
                                    onDelete: () => _deleteUser(selectedUser!),
                                  ),
                          ),
                        ],
                      )
                    : masterPane,
              ),
            ),
          ],
        );
      },
    );
  }
}
