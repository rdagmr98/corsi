import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../models/reference_models.dart';
import '../../models/user_models.dart';
import '../../services/conferimento.dart';
import '../../theme.dart';
import 'currency_dashboard_widgets.dart';

/// Soglia desktop per la vista master-detail affiancata di «Utenti».
const double kUsersDesktopBreakpoint = 1100;

/// Filtro stato account / operativo nella colonna master di «Utenti».
enum UserStatusFilter { all, active, inactive, resetRequested, noGo }

/// Colore associato a ciascun ruolo utente.
Color roleColorOf(UserRole r) => switch (r) {
      UserRole.adminMaster => Colors.purple,
      UserRole.courseDirector => kPrimary,
      UserRole.instructor => kAccent,
      UserRole.attendee => kWarning,
    };

/// Etichetta compatta per le pillole ruolo nelle righe elenco.
String shortRoleLabel(UserRole r) => switch (r) {
      UserRole.adminMaster => 'Admin',
      UserRole.courseDirector => 'Direttore',
      UserRole.instructor => 'Istruttore',
      UserRole.attendee => 'Frequentatore',
    };

/// Snapshot sintetico dello stato operativo e delle abilitazioni AMC
/// di un istruttore, mostrato nella vista master-detail.
class InstructorGoSummary {
  const InstructorGoSummary({
    required this.isGo,
    required this.teachH,
    required this.profH,
    required this.goT,
    required this.goP,
    required this.goDaa,
    required this.mtoeAcked,
    this.amendmentNumber,
    this.theoryCodes = const [],
    this.practiceCodes = const [],
  });

  final bool isGo;
  final double teachH;
  final double profH;
  final bool goT;
  final bool goP;
  final bool goDaa;
  final bool mtoeAcked;
  final int? amendmentNumber;
  final List<String> theoryCodes;
  final List<String> practiceCodes;
}

/// Dati raccolti dal form di modifica inline o creazione utente.
class UserProfileDraft {
  const UserProfileDraft({
    required this.nome,
    required this.cognome,
    required this.username,
    required this.role,
    this.email,
    this.mamlNumber,
    this.newPassword = '',
  });

  final String nome;
  final String cognome;
  final String username;
  final String? email;
  final UserRole role;
  final String? mamlNumber;
  final String newPassword;
}

String _fmtHours(double h) =>
    h == h.roundToDouble() ? h.toStringAsFixed(0) : h.toStringAsFixed(1);

/// Verifica se [u] corrisponde alla ricerca testuale (cognome, nome, username,
/// email o numero MAML).
bool matchesUserSearch(AppUser u, String rawQuery) {
  final q = rawQuery.trim().toLowerCase();
  if (q.isEmpty) return true;
  final haystack =
      '${u.fullName} ${u.nome} ${u.cognome} ${u.username ?? ''} ${u.email ?? ''} ${u.mamlNumber ?? ''}'
          .toLowerCase();
  return haystack.contains(q);
}

/// Verifica se [u] soddisfa il filtro di stato [status].
bool matchesUserStatus(
  AppUser u,
  UserStatusFilter status, {
  Map<String, InstructorGoSummary> goByUser = const {},
}) =>
    switch (status) {
      UserStatusFilter.all => true,
      UserStatusFilter.active => u.isActive,
      UserStatusFilter.inactive => !u.isActive,
      UserStatusFilter.resetRequested => u.passwordResetRequested,
      UserStatusFilter.noGo => u.userRole == UserRole.instructor &&
          u.isActive &&
          goByUser[u.id]?.isGo == false,
    };

/// Filtra e ordina gli utenti: richieste di reset in cima, poi ordine
/// alfabetico per cognome e nome.
List<AppUser> filterAndSortUsers(
  List<AppUser> users, {
  String search = '',
  UserRole? role,
  UserStatusFilter status = UserStatusFilter.all,
  Map<String, InstructorGoSummary> goByUser = const {},
}) {
  return users
      .where(
        (u) =>
            (role == null || u.userRole == role) &&
            matchesUserSearch(u, search) &&
            matchesUserStatus(u, status, goByUser: goByUser),
      )
      .toList()
    ..sort((a, b) {
      if (a.passwordResetRequested != b.passwordResetRequested) {
        return a.passwordResetRequested ? -1 : 1;
      }
      return a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
    });
}

/// Tutti gli utenti con una richiesta di reset password in sospeso,
/// indipendentemente dai filtri attivi.
List<AppUser> pendingPasswordResets(List<AppUser> users) =>
    users.where((u) => u.passwordResetRequested).toList()
      ..sort(
        (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
      );

/// Campo con etichetta `Text` sopra l'input (mai `InputDecoration.labelText`).
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.child,
  });

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: kTextDim,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 5),
        child,
      ],
    );
  }
}

/// Pillola colorata per il ruolo utente.
class UserRolePill extends StatelessWidget {
  const UserRolePill({
    super.key,
    required this.role,
    this.compact = false,
  });

  final UserRole role;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = roleColorOf(role);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 9,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.withValues(alpha: 0.45)),
      ),
      child: Text(
        compact ? shortRoleLabel(role) : role.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: c,
          fontSize: compact ? 10 : 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// GO / NO GO pieno nei colori di Stati di servizio. Con [detail] diventa il
/// riquadro della testata (ore insegnamento · aggiornamento sotto lo stato).
class UserGoBadge extends StatelessWidget {
  const UserGoBadge({super.key, required this.go, this.detail});

  final bool go;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      go ? 'GO' : 'NO GO',
      softWrap: false,
      style: TextStyle(
        color: Colors.white,
        fontSize: detail == null ? 10.5 : 22,
        fontWeight: FontWeight.w900,
        letterSpacing: 0.3,
        height: 1.0,
      ),
    );
    if (detail == null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: go ? kGo : kNoGo,
          borderRadius: BorderRadius.circular(6),
        ),
        child: label,
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: go ? kGoBg : kNoGoBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: go ? kGo : kNoGo, width: 1.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          label,
          const SizedBox(height: 4),
          Text(
            detail!,
            softWrap: false,
            style: const TextStyle(color: kText, fontSize: 11.5),
          ),
        ],
      ),
    );
  }
}

/// Badge di stato compatto (Attivo, Disattivato, GO, NO GO, Affiancamento…).
class UserStatusBadge extends StatelessWidget {
  const UserStatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Banner in evidenza in cima alla colonna utenti per le richieste di reset
/// password pendenti, con azioni dirette «Approva» e «Rifiuta».
class PasswordResetBanner extends StatefulWidget {
  const PasswordResetBanner({
    super.key,
    required this.requests,
    required this.onApprove,
    required this.onReject,
    required this.onSelectUser,
    this.busyIds = const {},
  });

  final List<AppUser> requests;
  final ValueChanged<AppUser> onApprove;
  final ValueChanged<AppUser> onReject;
  final ValueChanged<AppUser> onSelectUser;
  final Set<String> busyIds;

  @override
  State<PasswordResetBanner> createState() => _PasswordResetBannerState();
}

class _PasswordResetBannerState extends State<PasswordResetBanner> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final reqs = widget.requests;
    if (reqs.isEmpty) return const SizedBox.shrink();

    return Container(
      decoration: BoxDecoration(
        color: kWarning.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kWarning.withValues(alpha: 0.55)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: kWarning.withValues(alpha: 0.12),
            child: InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.lock_reset, size: 17, color: kWarning),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Richieste reset password',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: kText,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: kWarning,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${reqs.length}',
                        style: const TextStyle(
                          color: kBg,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                      size: 17,
                      color: kTextDim,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_expanded)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < reqs.length; i++) ...[
                      if (i > 0) const SizedBox(height: 6),
                      _PasswordResetRequestRow(
                        user: reqs[i],
                        busy: widget.busyIds.contains(reqs[i].id),
                        onTap: () => widget.onSelectUser(reqs[i]),
                        onApprove: () => widget.onApprove(reqs[i]),
                        onReject: () => widget.onReject(reqs[i]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PasswordResetRequestRow extends StatelessWidget {
  const _PasswordResetRequestRow({
    required this.user,
    required this.busy,
    required this.onTap,
    required this.onApprove,
    required this.onReject,
  });

  final AppUser user;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: kCard,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: kBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      user.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  UserRolePill(role: user.userRole, compact: true),
                ],
              ),
              if (user.username != null && user.username!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '@${user.username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kTextDim, fontSize: 11),
                  ),
                ),
              const SizedBox(height: 6),
              if (busy)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 4),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    FilledButton.icon(
                      onPressed: onApprove,
                      icon: const Icon(Icons.check, size: 14),
                      label: const Text('Approva'),
                      style: FilledButton.styleFrom(
                        backgroundColor: kWarning,
                        foregroundColor: kBg,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        textStyle: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: onReject,
                      icon: const Icon(Icons.close, size: 14),
                      label: const Text('Rifiuta'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kTextDim,
                        side: const BorderSide(color: kBorder),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        textStyle: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Riga compatta dell'elenco utenti (modello `_UserList` di AVES Tecnici):
/// avatar con iniziali, cognome/nome, pillola ruolo, sottotitolo e indicatori stato.
class UserCompactTile extends StatelessWidget {
  const UserCompactTile({
    super.key,
    required this.user,
    required this.selected,
    required this.onTap,
    this.courses = const [],
    this.goSummary,
  });

  final AppUser user;
  final bool selected;
  final VoidCallback onTap;
  final List<String> courses;
  final InstructorGoSummary? goSummary;

  @override
  Widget build(BuildContext context) {
    final roleColor = roleColorOf(user.userRole);
    final avatarColor = user.isActive ? roleColor : kTextDim;
    final subtitleParts = <String>[
      shortRoleLabel(user.userRole),
      if (user.username != null && user.username!.isNotEmpty)
        '@${user.username}',
      if (courses.isNotEmpty) courses.join(', '),
      if (courses.isEmpty &&
          user.mamlNumber != null &&
          user.mamlNumber!.trim().isNotEmpty)
        user.mamlNumber!.trim(),
      if (!user.isActive) 'Disattivato',
    ];

    final bgColor = selected
        ? kPrimary.withValues(alpha: 0.18)
        : user.passwordResetRequested
            ? kWarning.withValues(alpha: 0.08)
            : kCard;
    final borderColor = selected
        ? kPrimary
        : user.passwordResetRequested
            ? kWarning.withValues(alpha: 0.5)
            : kBorder;

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: borderColor,
              width: selected ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: avatarColor.withValues(alpha: 0.2),
                child: Text(
                  initialsOf(user.nome, user.cognome),
                  style: TextStyle(
                    color: avatarColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            user.fullName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: user.isActive ? kText : kTextDim,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              decoration: user.isActive
                                  ? null
                                  : TextDecoration.lineThrough,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (subtitleParts.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitleParts.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kTextDim, fontSize: 11),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (user.passwordResetRequested) ...[
                const Tooltip(
                  message: 'Reset password richiesto',
                  child: Icon(Icons.lock_reset, color: kWarning, size: 17),
                ),
                const SizedBox(width: 4),
              ],
              if (!user.isActive)
                const Tooltip(
                  message: 'Account disattivato',
                  child: Icon(Icons.block, color: kError, size: 16),
                )
              else if (user.userRole == UserRole.instructor &&
                  goSummary != null)
                UserGoBadge(go: goSummary!.isGo),
              const SizedBox(width: 2),
              Icon(
                Icons.chevron_right,
                size: 17,
                color: selected ? kPrimary : kTextDim,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pannello dettaglio persistente dell'utente selezionato (desktop a destra,
/// su schermi stretti dentro un dialogo).
class UserDetailPanel extends StatefulWidget {
  const UserDetailPanel({
    super.key,
    required this.user,
    required this.allUsers,
    required this.allQualifications,
    required this.computeTeachable,
    required this.onSaveProfile,
    required this.onSaveQualifications,
    required this.onApproveReset,
    required this.onRejectReset,
    required this.onResetPassword,
    required this.onToggleActive,
    required this.onDelete,
    this.courses = const [],
    this.goSummary,
    this.isCurrentUser = false,
    this.busyReset = false,
    this.onClose,
  });

  final AppUser user;
  final List<AppUser> allUsers;
  final List<String> courses;
  final InstructorGoSummary? goSummary;
  final List<AmcQualification> allQualifications;
  final ({Set<String> theory, Set<String> practice}) Function(Set<String> quals)
      computeTeachable;
  final bool isCurrentUser;
  final bool busyReset;
  final VoidCallback? onClose;

  final Future<bool> Function(UserProfileDraft draft) onSaveProfile;
  final Future<bool> Function(Set<String> quals) onSaveQualifications;
  final Future<void> Function() onApproveReset;
  final Future<void> Function() onRejectReset;
  final Future<void> Function() onResetPassword;
  final Future<void> Function() onToggleActive;
  final Future<void> Function() onDelete;

  @override
  State<UserDetailPanel> createState() => _UserDetailPanelState();
}

class _UserDetailPanelState extends State<UserDetailPanel> {
  final _scrollCtrl = ScrollController();
  final _amcKey = GlobalKey();

  bool _editing = false;
  bool _savingProfile = false;
  bool _savingQuals = false;
  bool _amcExpanded = true;
  bool _showSubmodules = false;
  bool _obscurePassword = true;
  String? _editError;

  late TextEditingController _cognomeCtrl;
  late TextEditingController _nomeCtrl;
  late TextEditingController _usernameCtrl;
  late TextEditingController _emailCtrl;
  late TextEditingController _mamlCtrl;
  late TextEditingController _passwordCtrl;
  late UserRole _editRole;

  late Set<String> _initialQuals;
  late Set<String> _selQuals;

  @override
  void initState() {
    super.initState();
    _cognomeCtrl = TextEditingController();
    _nomeCtrl = TextEditingController();
    _usernameCtrl = TextEditingController();
    _emailCtrl = TextEditingController();
    _mamlCtrl = TextEditingController();
    _passwordCtrl = TextEditingController();
    _syncFromUser(widget.user, resetEditing: true, resetQuals: true);
  }

  @override
  void didUpdateWidget(covariant UserDetailPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.id != widget.user.id) {
      _syncFromUser(widget.user, resetEditing: true, resetQuals: true);
    } else if (oldWidget.user != widget.user) {
      _syncFromUser(
        widget.user,
        resetEditing: false,
        resetQuals: !_qualsDirty,
      );
    }
  }

  void _syncFromUser(
    AppUser u, {
    required bool resetEditing,
    required bool resetQuals,
  }) {
    if (resetEditing || !_editing) {
      _cognomeCtrl.text = u.cognome;
      _nomeCtrl.text = u.nome;
      _usernameCtrl.text = u.username ?? '';
      _emailCtrl.text = u.email ?? '';
      _mamlCtrl.text = u.mamlNumber ?? '';
      _passwordCtrl.text = '';
      _editRole = u.userRole;
      _editError = null;
      if (resetEditing) _editing = false;
    }
    final freshQuals = <String>{...?u.qualifications};
    _initialQuals = freshQuals;
    if (resetQuals) {
      _selQuals = {...freshQuals};
    }
  }

  bool get _qualsDirty =>
      _selQuals.length != _initialQuals.length ||
      !_selQuals.containsAll(_initialQuals);

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _cognomeCtrl.dispose();
    _nomeCtrl.dispose();
    _usernameCtrl.dispose();
    _emailCtrl.dispose();
    _mamlCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  void _toggleEdit() {
    setState(() {
      if (_editing) {
        _editing = false;
        _syncFromUser(widget.user, resetEditing: true, resetQuals: false);
      } else {
        _syncFromUser(widget.user, resetEditing: false, resetQuals: false);
        _editing = true;
      }
    });
  }

  Future<void> _submitEdit() async {
    final cognome = _cognomeCtrl.text.trim();
    final nome = _nomeCtrl.text.trim();
    final username = _usernameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final maml = _mamlCtrl.text.trim();
    final password = _passwordCtrl.text.trim();

    final err = cognome.isEmpty || nome.isEmpty || username.isEmpty
        ? 'Cognome, nome e username sono obbligatori.'
        : widget.allUsers.any(
            (o) =>
                o.id != widget.user.id &&
                (o.username ?? '').toLowerCase() == username.toLowerCase(),
          )
            ? 'Username «$username» già usato da un altro utente.'
            : null;
    if (err != null) {
      setState(() => _editError = err);
      return;
    }

    setState(() {
      _savingProfile = true;
      _editError = null;
    });
    final ok = await widget.onSaveProfile(
      UserProfileDraft(
        nome: nome,
        cognome: cognome,
        username: username,
        email: email.isEmpty ? null : email,
        role: _editRole,
        mamlNumber: maml.isEmpty ? null : maml,
        newPassword: password,
      ),
    );
    if (!mounted) return;
    setState(() {
      _savingProfile = false;
      if (ok) {
        _editing = false;
        _passwordCtrl.clear();
      }
    });
  }

  Future<void> _submitQualifications() async {
    setState(() => _savingQuals = true);
    final ok = await widget.onSaveQualifications({..._selQuals});
    if (!mounted) return;
    setState(() {
      _savingQuals = false;
      if (ok) {
        _initialQuals = {..._selQuals};
      }
    });
  }

  void _focusAmcSection() {
    setState(() => _amcExpanded = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _amcKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final roleColor = roleColorOf(u.userRole);
    final go = widget.goSummary;

    return Container(
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, box) {
          final splitBody =
              u.userRole == UserRole.instructor && box.maxWidth >= 900;
          final anagraficaWidth =
              splitBody ? (box.maxWidth - 40) * 5 / 11 : box.maxWidth - 28;
          return SingleChildScrollView(
            controller: _scrollCtrl,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── Banner reset password pendente per l'utente selezionato ──
                if (u.passwordResetRequested) ...[
                  _detailResetAlert(u),
                  const SizedBox(height: 10),
                ],

                // ── Intestazione profilo + azioni rapide ─────────────────────
                _headerAndActionsCard(u, roleColor, go),
                const SizedBox(height: 10),

                // ── Anagrafica + AMC affiancati su desktop ampio (1920 px),
                //    impilati compatti su 1366 px e schermi stretti ──────────
                if (splitBody)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 5,
                        child: _anagraficaCard(u, go, anagraficaWidth),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 6,
                        child: _amcCard(u, go),
                      ),
                    ],
                  )
                else ...[
                  _anagraficaCard(u, go, anagraficaWidth),
                  if (u.userRole == UserRole.instructor) ...[
                    const SizedBox(height: 10),
                    _amcCard(u, go),
                  ],
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _detailResetAlert(AppUser u) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kWarning.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kWarning.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.lock_reset, color: kWarning, size: 18),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Richiesta di reset password in sospeso',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: kText,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Verifica l\'identità dell\'utente prima di generare e comunicare la password temporanea.',
            style: TextStyle(color: kTextDim, fontSize: 11.5),
          ),
          const SizedBox(height: 8),
          if (widget.busyReset)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.icon(
                  onPressed: widget.onApproveReset,
                  icon: const Icon(Icons.check, size: 15),
                  label: const Text('Approva reset'),
                  style: FilledButton.styleFrom(
                    backgroundColor: kWarning,
                    foregroundColor: kBg,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: widget.onRejectReset,
                  icon: const Icon(Icons.close, size: 15),
                  label: const Text('Rifiuta'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kText,
                    side: const BorderSide(color: kBorder),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _headerAndActionsCard(
    AppUser u,
    Color roleColor,
    InstructorGoSummary? go,
  ) {
    final avatarColor = u.isActive ? roleColor : kTextDim;
    final subParts = <String>[
      if (u.username != null && u.username!.isNotEmpty) '@${u.username}',
      if (u.email != null && u.email!.isNotEmpty) u.email!,
    ];

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: avatarColor.withValues(alpha: 0.2),
                  child: Text(
                    initialsOf(u.nome, u.cognome),
                    style: TextStyle(
                      color: avatarColor,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        u.fullName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kText,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (subParts.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subParts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              const TextStyle(color: kTextDim, fontSize: 12.5),
                        ),
                      ],
                    ],
                  ),
                ),
                if (widget.onClose != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Chiudi',
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close, color: kTextDim),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${u.userRole.label} · ${u.isActive ? 'attivo' : 'disattivato'}',
                        style: TextStyle(
                          color: u.isActive ? roleColor : kError,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      for (final (icon, text, color) in [
                        if (u.userRole == UserRole.instructor &&
                            go != null) ...[
                          if (!go.mtoeAcked && go.amendmentNumber != null)
                            (
                              Icons.menu_book_outlined,
                              'Emendamento ${go.amendmentNumber} MTOE da visionare',
                              kMtoePurple,
                            ),
                          if (go.isGo && !go.goDaa && u.daaExpiry != null)
                            (
                              Icons.event_busy_outlined,
                              'DAAA scaduto: niente Modulo 10',
                              kWarning,
                            ),
                          if (u.goOverride)
                            (
                              Icons.supervisor_account_outlined,
                              AppUser.ojtKindLabel(u.ojtKind) ??
                                  'Affiancamento',
                              kWarning,
                            ),
                        ],
                        if (u.mustChangePassword)
                          (
                            Icons.key_outlined,
                            'Cambio password al prossimo accesso',
                            kTextDim,
                          ),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              Icon(icon, size: 15, color: color),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  text,
                                  style: TextStyle(
                                    color: color,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                if (u.userRole == UserRole.instructor && go != null) ...[
                  const SizedBox(width: 10),
                  // Su 390 px nel dialog si riduce invece di sforare.
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: UserGoBadge(
                          go: go.isGo,
                          detail:
                              '${_fmtHours(go.teachH)} h · ${_fmtHours(go.profH)} h',
                        )),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            const Divider(height: 1, color: kBorder),
            const SizedBox(height: 12),
            // ── Barra azioni rapide ────────────────────────────────────────
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _toggleEdit,
                  icon: Icon(
                    _editing ? Icons.close : Icons.edit_outlined,
                    size: 16,
                  ),
                  label: Text(_editing ? 'Chiudi modifica' : 'Modifica'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _editing ? kText : kPrimary,
                    backgroundColor:
                        _editing ? kPrimary.withValues(alpha: 0.16) : null,
                    side: BorderSide(
                      color:
                          _editing ? kPrimary : kPrimary.withValues(alpha: 0.6),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: widget.onResetPassword,
                  icon: const Icon(Icons.lock_reset, size: 16),
                  label: const Text('Reset password'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor:
                        u.passwordResetRequested ? kWarning : kText,
                    side: BorderSide(
                      color: u.passwordResetRequested ? kWarning : kBorder,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (u.userRole == UserRole.instructor)
                  OutlinedButton.icon(
                    onPressed: _focusAmcSection,
                    icon:
                        const Icon(Icons.workspace_premium_outlined, size: 16),
                    label: const Text('Titoli'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kText,
                      side: const BorderSide(color: kBorder),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                Tooltip(
                  message: widget.isCurrentUser
                      ? 'Non puoi disattivare il tuo account'
                      : u.isActive
                          ? 'Disattiva accesso mantenendo lo storico'
                          : 'Riattiva accesso per questo utente',
                  child: OutlinedButton.icon(
                    onPressed:
                        widget.isCurrentUser ? null : widget.onToggleActive,
                    icon: Icon(
                      u.isActive
                          ? Icons.person_off_outlined
                          : Icons.person_outline,
                      size: 16,
                    ),
                    label: Text(u.isActive ? 'Disattiva' : 'Attiva'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: u.isActive ? kWarning : kAccent,
                      side: BorderSide(
                        color: widget.isCurrentUser
                            ? kBorder
                            : (u.isActive ? kWarning : kAccent)
                                .withValues(alpha: 0.6),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                Tooltip(
                  message: widget.isCurrentUser
                      ? 'Non puoi eliminare il tuo account'
                      : 'Elimina definitivamente questo utente',
                  child: OutlinedButton.icon(
                    onPressed: widget.isCurrentUser ? null : widget.onDelete,
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: const Text('Elimina'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kError,
                      side: BorderSide(
                        color: widget.isCurrentUser
                            ? kBorder
                            : kError.withValues(alpha: 0.55),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _anagraficaCard(
    AppUser u,
    InstructorGoSummary? go,
    double availWidth,
  ) {
    final wideForm = availWidth >= 460;
    final cols = availWidth >= 640 ? 3 : (availWidth >= 420 ? 2 : 1);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.badge_outlined, size: 17, color: kPrimary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _editing ? 'Modifica anagrafica' : 'Anagrafica e stato',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kText,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_editing)
              _inlineEditForm(wideForm)
            else ...[
              _anagraficaViewGrid(u, cols),
              if (u.userRole == UserRole.instructor && go != null) ...[
                const SizedBox(height: 10),
                const Divider(height: 1, color: kBorder),
                const SizedBox(height: 10),
                _goCurrencySection(u, go, availWidth >= 460),
              ],
              if (widget.courses.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Divider(height: 1, color: kBorder),
                const SizedBox(height: 10),
                Text(
                  u.userRole == UserRole.courseDirector
                      ? 'Corsi diretti'
                      : 'Corsi frequentati',
                  style: const TextStyle(
                    color: kTextDim,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in widget.courses)
                      UserStatusBadge(
                        label: c,
                        color: kPrimary,
                        icon: Icons.school_outlined,
                      ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _anagraficaViewGrid(AppUser u, int cols) {
    final isTeaching = u.userRole == UserRole.instructor ||
        u.userRole == UserRole.courseDirector;
    final items = <(String, String)>[
      ('Cognome e nome', u.fullName.isEmpty ? '—' : u.fullName),
      ('Username', (u.username ?? '').isEmpty ? '—' : u.username!),
      ('Email', (u.email ?? '').isEmpty ? 'Non indicata' : u.email!),
      ('Ruolo', u.userRole.label),
      ('Stato account', u.isActive ? 'Attivo' : 'Disattivato'),
      if (isTeaching)
        (
          'Licenza MAML',
          (u.mamlNumber ?? '').trim().isEmpty ? 'Non indicata' : u.mamlNumber!,
        ),
    ];

    Widget tile((String, String) item) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: kSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: kBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.$1,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: kTextDim,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                item.$2,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: kText,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        );

    if (cols <= 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            tile(items[i]),
          ],
        ],
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < items.length; i += cols) {
      if (i > 0) rows.add(const SizedBox(height: 8));
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var c = 0; c < cols; c++) ...[
                if (c > 0) const SizedBox(width: 8),
                Expanded(
                  child: i + c < items.length
                      ? tile(items[i + c])
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  Widget _goCurrencySection(
    AppUser u,
    InstructorGoSummary go,
    bool wideCard,
  ) {
    final df = DateFormat('dd/MM/yyyy');
    final teachLabel = go.goT && go.teachH < 6
        ? 'Affiancamento'
        : '${_fmtHours(go.teachH)} / 6 h';
    final profLabel = go.goP && go.profH < 35
        ? 'Affiancamento'
        : '${_fmtHours(go.profH)} / 35 h';
    final daaLabel = u.daaExpiry == null
        ? 'Non impostata'
        : '${df.format(u.daaExpiry!)}${go.goDaa ? '' : ' (scaduta)'}';

    // Toni di Stati di servizio: sfondo scuro e bordo acceso, valore bianco.
    Widget metric(String title, String value, Color accent) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: accent == kGo
                ? kGoBg
                : accent == kWarn
                    ? kWarnBg
                    : kNoGoBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: accent, width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: kTextDim, fontSize: 10.5),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        );

    final cards = [
      // Lo stato GO/NO GO è già nel riquadro della testata.
      metric('Lezioni (365 gg)', teachLabel, go.goT ? kGo : kNoGo),
      metric('Aggiorn. (2 anni)', profLabel, go.goP ? kGo : kNoGo),
      if (u.daaExpiry != null)
        metric('DAAA (M10)', daaLabel, go.goDaa ? kGo : kWarn),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Stato operativo istruttore (currency)',
          style: TextStyle(
            color: kTextDim,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        if (wideCard)
          Row(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: cards[i]),
              ],
            ],
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(height: 6),
                cards[i],
              ],
            ],
          ),
        if (u.ojtSummary != null) ...[
          const SizedBox(height: 6),
          Text(
            u.ojtSummary!,
            style: const TextStyle(color: kWarning, fontSize: 11.5),
          ),
        ],
      ],
    );
  }

  Widget _inlineEditForm(bool wideCard) {
    final isTeachingRole = _editRole == UserRole.instructor ||
        _editRole == UserRole.courseDirector;

    Widget pair(Widget left, Widget right) {
      if (!wideCard) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [left, const SizedBox(height: 10), right],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: left),
          const SizedBox(width: 12),
          Expanded(child: right),
        ],
      );
    }

    final cognomeField = LabeledField(
      label: 'Cognome',
      child: TextField(
        controller: _cognomeCtrl,
        style: const TextStyle(color: kText, fontSize: 13),
        decoration: const InputDecoration(isDense: true),
      ),
    );
    final nomeField = LabeledField(
      label: 'Nome',
      child: TextField(
        controller: _nomeCtrl,
        style: const TextStyle(color: kText, fontSize: 13),
        decoration: const InputDecoration(isDense: true),
      ),
    );
    final usernameField = LabeledField(
      label: 'Username',
      child: TextField(
        controller: _usernameCtrl,
        style: const TextStyle(color: kText, fontSize: 13),
        decoration: const InputDecoration(isDense: true),
      ),
    );
    final emailField = LabeledField(
      label: 'Email (opzionale)',
      child: TextField(
        controller: _emailCtrl,
        style: const TextStyle(color: kText, fontSize: 13),
        decoration: const InputDecoration(
          isDense: true,
          hintText: 'nome.cognome@esempio.it',
        ),
      ),
    );
    final roleField = LabeledField(
      label: 'Ruolo',
      child: DropdownButtonFormField<UserRole>(
        key: ValueKey(_editRole),
        initialValue: _editRole,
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
        onChanged: (v) {
          if (v != null) setState(() => _editRole = v);
        },
      ),
    );
    final mamlField = LabeledField(
      label: 'N. MAML',
      child: TextField(
        controller: _mamlCtrl,
        style: const TextStyle(color: kText, fontSize: 13),
        decoration: const InputDecoration(
          isDense: true,
          hintText: 'es. IT.EMAR66.EI000123',
        ),
      ),
    );
    final passwordField = LabeledField(
      label: 'Nuova password (lascia vuoto per non cambiare)',
      child: TextField(
        controller: _passwordCtrl,
        obscureText: _obscurePassword,
        style: const TextStyle(color: kText, fontSize: 13),
        decoration: InputDecoration(
          isDense: true,
          suffixIcon: IconButton(
            tooltip: _obscurePassword ? 'Mostra' : 'Nascondi',
            icon: Icon(
              _obscurePassword
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              size: 18,
              color: kTextDim,
            ),
            onPressed: () =>
                setState(() => _obscurePassword = !_obscurePassword),
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        pair(cognomeField, nomeField),
        const SizedBox(height: 10),
        pair(usernameField, emailField),
        const SizedBox(height: 10),
        if (isTeachingRole) pair(roleField, mamlField) else roleField,
        const SizedBox(height: 10),
        passwordField,
        if (_editError != null) ...[
          const SizedBox(height: 10),
          Text(
            _editError!,
            style: const TextStyle(color: kError, fontSize: 12),
          ),
        ],
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            TextButton(
              onPressed: _savingProfile ? null : _toggleEdit,
              child: const Text('Annulla', style: TextStyle(color: kTextDim)),
            ),
            ElevatedButton.icon(
              onPressed: _savingProfile ? null : _submitEdit,
              icon: _savingProfile
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.save_outlined, size: 16),
              label: const Text('Salva modifiche'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _amcCard(AppUser u, InstructorGoSummary? go) {
    final allQuals = widget.allQualifications;
    final qualGroups = <String, List<AmcQualification>>{};
    for (final q in allQuals) {
      qualGroups.putIfAbsent(q.group, () => []).add(q);
    }

    final live = widget.computeTeachable(_selQuals);
    final theoryList = _qualsDirty
        ? (live.theory.toList()..sort(Conferimento.compareCode))
        : (go?.theoryCodes ??
            (live.theory.toList()..sort(Conferimento.compareCode)));
    final practiceList = _qualsDirty
        ? (live.practice.toList()..sort(Conferimento.compareCode))
        : (go?.practiceCodes ??
            (live.practice.toList()..sort(Conferimento.compareCode)));

    return Card(
      key: _amcKey,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _amcExpanded = !_amcExpanded),
              child: Row(
                children: [
                  const Icon(
                    Icons.workspace_premium_outlined,
                    size: 18,
                    color: kAccent,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Titoli e licenze',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: kText,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _amcExpanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: kTextDim,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _selQuals.isEmpty
                  ? 'Nessuna qualifica selezionata. Tocca i chip qui sotto per assegnare le qualifiche secondo l\'Annesso al paragrafo 3.6 dell\'MTOE.'
                  : '${_selQuals.length} ${_selQuals.length == 1 ? 'qualifica assegnata' : 'qualifiche assegnate'} · sottomoduli insegnabili: ${live.theory.length} teoria · ${live.practice.length} pratica.',
              style: const TextStyle(color: kTextDim, fontSize: 11.5),
            ),
            if (_qualsDirty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: kPrimary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kPrimary.withValues(alpha: 0.55)),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    const Text(
                      'Modifiche ai titoli non ancora salvate',
                      style: TextStyle(
                        color: kText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        TextButton(
                          onPressed: _savingQuals
                              ? null
                              : () => setState(
                                    () => _selQuals = {..._initialQuals},
                                  ),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text(
                            'Annulla',
                            style: TextStyle(color: kTextDim),
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed:
                              _savingQuals ? null : _submitQualifications,
                          icon: _savingQuals
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.save_outlined, size: 15),
                          label: const Text('Salva titoli e licenze'),
                          style: ElevatedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            textStyle: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (_amcExpanded) ...[
              const SizedBox(height: 12),
              if (allQuals.isEmpty)
                const Text(
                  'Nessun criterio di assegnazione delle materie configurato.',
                  style: TextStyle(color: kTextDim, fontSize: 12),
                )
              else
                for (final entry in qualGroups.entries) ...[
                  if (entry.key.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        entry.key,
                        style: const TextStyle(
                          color: kTextDim,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final q in [
                        ...entry.value
                      ]..sort((x, y) => x.label.compareTo(y.label)))
                        _QualToggle(
                          label: q.label,
                          selected: _selQuals.contains(q.id),
                          onTap: _savingQuals
                              ? null
                              : () => setState(() {
                                    if (!_selQuals.remove(q.id)) {
                                      _selQuals.add(q.id);
                                    }
                                  }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
              if (allQuals.isNotEmpty) ...[
                _QualToggle(
                  label: 'Solo teoria (niente pratica)',
                  selected: _selQuals.contains(AmcQualification.soloTeoria),
                  onTap: _savingQuals
                      ? null
                      : () => setState(() {
                            if (!_selQuals.remove(AmcQualification.soloTeoria)) {
                              _selQuals.add(AmcQualification.soloTeoria);
                            }
                          }),
                ),
                const SizedBox(height: 10),
              ],

              // ── Anteprima sottomoduli insegnabili (Teoria / Pratica) ────
              if (theoryList.isNotEmpty || practiceList.isNotEmpty) ...[
                const Divider(height: 1, color: kBorder),
                const SizedBox(height: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () =>
                      setState(() => _showSubmodules = !_showSubmodules),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _qualsDirty
                                ? 'Anteprima sottomoduli abilitati (${theoryList.length} teoria · ${practiceList.length} pratica)'
                                : 'Sottomoduli abilitati (${theoryList.length} teoria · ${practiceList.length} pratica)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: kTextDim,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Icon(
                          _showSubmodules
                              ? Icons.expand_less
                              : Icons.expand_more,
                          size: 16,
                          color: kTextDim,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_showSubmodules) ...[
                  const SizedBox(height: 6),
                  if (theoryList.isNotEmpty) ...[
                    const Text(
                      'Teoria',
                      style: TextStyle(
                        color: kPrimary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        for (final code in theoryList)
                          _submoduleTag(code, kPrimary),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (practiceList.isNotEmpty) ...[
                    const Text(
                      'Pratica',
                      style: TextStyle(
                        color: kAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        for (final code in practiceList)
                          _submoduleTag(code, kAccent),
                      ],
                    ),
                  ],
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _submoduleTag(String code, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Text(
          code,
          style: TextStyle(
            color: color,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
}

/// Qualifica AMC assegnabile: interruttore squadrato (pieno se assegnata),
/// al posto del FilterChip a pillola.
class _QualToggle extends StatelessWidget {
  const _QualToggle({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? kPrimary.withValues(alpha: 0.22) : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: selected ? kPrimary : kBorder),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                const Icon(Icons.check_rounded, size: 14, color: kText),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? kText : kTextDim,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
