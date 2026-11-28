enum UserRole { adminMaster, courseDirector, instructor, attendee }

extension UserRoleExt on UserRole {
  String get value => switch (this) {
    UserRole.adminMaster => 'admin_master',
    UserRole.courseDirector => 'course_director',
    UserRole.instructor => 'instructor',
    UserRole.attendee => 'attendee',
  };

  String get label => switch (this) {
    UserRole.adminMaster => 'Admin Master',
    UserRole.courseDirector => 'Direttore Corso',
    UserRole.instructor => 'Istruttore',
    UserRole.attendee => 'Frequentatore',
  };

  bool get isDesktop =>
      this == UserRole.adminMaster || this == UserRole.courseDirector;

  /// Unica rotta (shell) consentita al ruolo.
  String get home => switch (this) {
    UserRole.adminMaster => '/master',
    UserRole.courseDirector => '/director',
    UserRole.instructor => '/instructor',
    UserRole.attendee => '/attendee',
  };

  static UserRole fromString(String s) => switch (s) {
    'admin_master' => UserRole.adminMaster,
    'course_director' => UserRole.courseDirector,
    'instructor' => UserRole.instructor,
    _ => UserRole.attendee,
  };
}

class AppUser {
  final String id;
  final String nome;
  final String cognome;
  final String? email;
  final String? username;
  final String role;
  final bool isActive;
  final bool goOverride;
  final DateTime? daaExpiry;
  // Scadenze DAAA precedenti (la corrente è [daaExpiry]): currency storica M10.
  final List<DateTime> daaHistory;
  // Data perdita currency (null = nessuna registrata / ripristinata senza storico locale).
  final DateTime? currencyLostAt;
  // OJT capacità didattiche: 'iniziale' | 'ripristino' (+ data).
  final String? ojtKind;
  final DateTime? ojtAt;
  // Fine OJT (null = in corso o mai concluso) e note libere dell'admin.
  final DateTime? ojtEndAt;
  final String? ojtNote;
  // Qualifiche AMC (id da reference.amcRules.qualifications); null = mai compilate.
  final List<String>? qualifications;
  // Grado / titolo (frequentatori: es. GRD, CAR. SC; istruttori: abilitazione).
  final String? titolo;
  final String? licenza;
  // Grado militare e numero MAML (istruttori / direttori corso, per conferimento).
  final String? grado;
  final String? mamlNumber;
  /// Forza armata per PS PERSONALE: `EI` (sinistra) o `CC` (destra). Null = EI.
  final String? forza;
  // Sola lettura dalla riga: fuori da toJson, così una modifica con dati
  // vecchi non riapre una richiesta già chiusa.
  final bool passwordResetRequested;
  final bool mustChangePassword;
  /// Presa visione degli emendamenti del MTOE: numero → data `YYYY-MM-DD`.
  /// Sola lettura come sopra: la scrive solo `UserService.ackMtoeAmendment`.
  final Map<String, String> mtoeAcks;
  /// Presa visione del conferimento (MTOE-F-3-4): decorrenza → data. Come sopra.
  final Map<String, String> confAcks;
  /// Affiancamento in corso: tutor, periodi convalidati
  /// `{id, fase: teoria|pratica, argomento, n, data, by}` e affiancamenti
  /// precedenti archiviati. Sola lettura: li scrive solo `UserService`.
  final String? ojtTutorId;
  final List<Map<String, dynamic>> ojtPeriods;
  final List<Map<String, dynamic>> ojtHistory;
  final DateTime createdAt;
  final DateTime updatedAt;

  const AppUser({
    required this.id,
    required this.nome,
    required this.cognome,
    this.email,
    this.username,
    required this.role,
    this.isActive = true,
    this.goOverride = false,
    this.daaExpiry,
    this.daaHistory = const [],
    this.currencyLostAt,
    this.ojtKind,
    this.ojtAt,
    this.ojtEndAt,
    this.ojtNote,
    this.qualifications,
    this.titolo,
    this.licenza,
    this.grado,
    this.mamlNumber,
    this.forza,
    this.passwordResetRequested = false,
    this.mustChangePassword = false,
    this.mtoeAcks = const {},
    this.confAcks = const {},
    this.ojtTutorId,
    this.ojtPeriods = const [],
    this.ojtHistory = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  static String? ojtKindLabel(String? kind) => switch (kind) {
    'iniziale' => 'Affiancamento integrale',
    'ripristino' => 'Affiancamento ad hoc',
    _ => null,
  };

  static String _dmy(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// "OJT di ripristino: 10/03/2026 → 02/05/2026" (fine omessa se in corso);
  /// null se nessun OJT è mai stato registrato.
  String? get ojtSummary {
    if (ojtKind == null && ojtAt == null) return null;
    final label = ojtKindLabel(ojtKind) ?? 'Affiancamento';
    if (ojtAt == null) return label;
    final end = ojtEndAt != null ? ' → ${_dmy(ojtEndAt!)}' : (goOverride ? ' → in corso' : '');
    return '$label: ${_dmy(ojtAt!)}$end';
  }

  UserRole get userRole => UserRoleExt.fromString(role);
  String get fullName => '$cognome $nome'.trim();
  String get displayName => fullName;
  bool get isAdminMaster => role == 'admin_master';

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
    id: j['id'] as String,
    nome: j['nome'] as String? ?? '',
    cognome: j['cognome'] as String? ?? '',
    email: j['email'] as String?,
    username: j['username'] as String?,
    role: j['role'] as String? ?? 'attendee',
    isActive: j['is_active'] as bool? ?? true,
    goOverride: j['go_override'] as bool? ?? false,
    daaExpiry: j['daaa_expiry'] != null
        ? DateTime.tryParse(j['daaa_expiry'] as String)
        : null,
    daaHistory: [
      for (final s in (j['daaa_history'] as List? ?? const []))
        if (DateTime.tryParse(s as String) case final d?) d,
    ],
    currencyLostAt: j['currency_lost_at'] != null
        ? DateTime.tryParse(j['currency_lost_at'] as String)
        : null,
    ojtKind: j['ojt_kind'] as String?,
    ojtAt: j['ojt_at'] != null
        ? DateTime.tryParse(j['ojt_at'] as String)
        : null,
    ojtEndAt: j['ojt_end_at'] != null
        ? DateTime.tryParse(j['ojt_end_at'] as String)
        : null,
    ojtNote: j['ojt_note'] as String?,
    qualifications: j['qualifications'] != null
        ? List<String>.from(j['qualifications'] as List)
        : null,
    titolo: j['titolo'] as String?,
    licenza: j['licenza'] as String?,
    grado: j['grado'] as String?,
    mamlNumber: j['maml_number'] as String?,
    forza: j['forza'] as String?,
    passwordResetRequested: j['password_reset_requested_at'] != null,
    mustChangePassword: j['must_change_password'] == true,
    mtoeAcks: {
      for (final e in ((j['mtoe_acks'] as Map?) ?? const {}).entries)
        '${e.key}': '${e.value}',
    },
    confAcks: {
      for (final e in ((j['conf_acks'] as Map?) ?? const {}).entries)
        '${e.key}': '${e.value}',
    },
    ojtTutorId: j['ojt_tutor_id'] as String?,
    ojtPeriods: [
      for (final p in (j['ojt_periods'] as List? ?? const []))
        Map<String, dynamic>.from(p as Map),
    ],
    ojtHistory: [
      for (final p in (j['ojt_history'] as List? ?? const []))
        Map<String, dynamic>.from(p as Map),
    ],
    createdAt: DateTime.parse(
      j['created_at'] as String? ?? DateTime.now().toIso8601String(),
    ),
    updatedAt: DateTime.parse(
      j['updated_at'] as String? ?? DateTime.now().toIso8601String(),
    ),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'nome': nome,
    'cognome': cognome,
    'email': email,
    'username': username,
    'role': role,
    'is_active': isActive,
    'go_override': goOverride,
    if (daaExpiry != null) 'daaa_expiry': daaExpiry!.toIso8601String().substring(0, 10),
    if (daaHistory.isNotEmpty)
      'daaa_history': [for (final d in daaHistory) d.toIso8601String().substring(0, 10)],
    if (currencyLostAt != null)
      'currency_lost_at': currencyLostAt!.toIso8601String().substring(0, 10),
    if (ojtKind != null) 'ojt_kind': ojtKind,
    if (ojtAt != null) 'ojt_at': ojtAt!.toIso8601String().substring(0, 10),
    if (ojtEndAt != null) 'ojt_end_at': ojtEndAt!.toIso8601String().substring(0, 10),
    if (ojtNote != null) 'ojt_note': ojtNote,
    if (qualifications != null) 'qualifications': qualifications,
    if (titolo != null) 'titolo': titolo,
    if (licenza != null) 'licenza': licenza,
    if (grado != null) 'grado': grado,
    if (mamlNumber != null) 'maml_number': mamlNumber,
    if (forza != null) 'forza': forza,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  static const Object _s = Object();

  AppUser copyWith({
    String? nome,
    String? cognome,
    Object? email = _s,
    Object? username = _s,
    String? role,
    bool? isActive,
    bool? goOverride,
    Object? daaExpiry = _s,
    Object? currencyLostAt = _s,
    Object? ojtKind = _s,
    Object? ojtAt = _s,
    Object? ojtEndAt = _s,
    Object? ojtNote = _s,
    Object? qualifications = _s,
    Object? titolo = _s,
    Object? licenza = _s,
    Object? grado = _s,
    Object? mamlNumber = _s,
    Object? forza = _s,
  }) => AppUser(
    id: id,
    nome: nome ?? this.nome,
    cognome: cognome ?? this.cognome,
    email: identical(email, _s) ? this.email : email as String?,
    username: identical(username, _s) ? this.username : username as String?,
    role: role ?? this.role,
    isActive: isActive ?? this.isActive,
    goOverride: goOverride ?? this.goOverride,
    daaExpiry: identical(daaExpiry, _s) ? this.daaExpiry : daaExpiry as DateTime?,
    currencyLostAt: identical(currencyLostAt, _s)
        ? this.currencyLostAt
        : currencyLostAt as DateTime?,
    ojtKind: identical(ojtKind, _s) ? this.ojtKind : ojtKind as String?,
    ojtAt: identical(ojtAt, _s) ? this.ojtAt : ojtAt as DateTime?,
    ojtEndAt: identical(ojtEndAt, _s) ? this.ojtEndAt : ojtEndAt as DateTime?,
    ojtNote: identical(ojtNote, _s) ? this.ojtNote : ojtNote as String?,
    qualifications: identical(qualifications, _s)
        ? this.qualifications
        : qualifications as List<String>?,
    titolo: identical(titolo, _s) ? this.titolo : titolo as String?,
    licenza: identical(licenza, _s) ? this.licenza : licenza as String?,
    grado: identical(grado, _s) ? this.grado : grado as String?,
    mamlNumber: identical(mamlNumber, _s) ? this.mamlNumber : mamlNumber as String?,
    forza: identical(forza, _s) ? this.forza : forza as String?,
    passwordResetRequested: passwordResetRequested,
    mustChangePassword: mustChangePassword,
    mtoeAcks: mtoeAcks,
    confAcks: confAcks,
    ojtTutorId: ojtTutorId,
    ojtPeriods: ojtPeriods,
    ojtHistory: ojtHistory,
    createdAt: createdAt,
    updatedAt: DateTime.now(),
  );

  bool get isCarabinieri =>
      (forza ?? '').toUpperCase() == 'CC' ||
      RegExp(
        r'(?:^|\b)(?:CAR\.?|CC|CARABINIER)',
        caseSensitive: false,
      ).hasMatch(titolo ?? '');
}
