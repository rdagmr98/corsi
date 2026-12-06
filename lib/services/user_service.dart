import '../models/user_models.dart';
import 'gh_db_service.dart';
import 'password_reset.dart';

class UserService {
  final _db = GhDbService();

  List<AppUser> getAllUsers() {
    final users = _db.users.map(AppUser.fromJson).toList();
    users.sort((a, b) => a.fullName.compareTo(b.fullName));
    return users;
  }

  List<AppUser> getByRole(UserRole role) =>
      getAllUsers().where((u) => u.userRole == role && u.isActive).toList();

  List<AppUser> getInstructors() => getByRole(UserRole.instructor);
  List<AppUser> getAttendees() => getByRole(UserRole.attendee);
  List<AppUser> getDirectors() => getByRole(UserRole.courseDirector);

  AppUser? findById(String id) {
    for (final raw in _db.users) {
      if (raw['id'] == id) return AppUser.fromJson(raw);
    }
    return null;
  }

  AppUser? findByUsername(String username) {
    for (final raw in _db.users) {
      if ((raw['username'] as String?)?.toLowerCase() == username.toLowerCase()) {
        return AppUser.fromJson(raw);
      }
    }
    return null;
  }

  bool usernameExists(String username) => findByUsername(username) != null;

  Future<AppUser> createUser({
    required String nome,
    required String cognome,
    required String username,
    required String password,
    required UserRole role,
    String? email,
    List<String>? qualifications,
    String? titolo,
    String? licenza,
    String? mamlNumber,
    String? nascita,
  }) async {
    final users = _db.users.toList();
    final now = DateTime.now().toIso8601String();
    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
    final newUser = {
      'id': id,
      'nome': nome,
      'cognome': cognome,
      'email': email,
      'username': username,
      'password_hash': GhDbService.hashPassword(password),
      'role': role.value,
      'is_active': true,
      if (qualifications != null) 'qualifications': qualifications,
      if (titolo != null && titolo.isNotEmpty) 'titolo': titolo,
      if (licenza != null && licenza.isNotEmpty) 'licenza': licenza,
      if (mamlNumber != null && mamlNumber.isNotEmpty) 'maml_number': mamlNumber,
      // Data e luogo di nascita per i certificati ES-04/05 (cifrati da GhDbService).
      if (nascita != null && nascita.isNotEmpty) 'nascita': nascita,
      'created_at': now,
      'updated_at': now,
    };
    users.add(newUser);
    await _db.saveUsers(users);
    return AppUser.fromJson(newUser);
  }

  Future<void> updateUser(AppUser updated) async {
    final users = _db.users.toList();
    final idx = users.indexWhere((u) => u['id'] == updated.id);
    if (idx < 0) return;
    final next = {
      ...users[idx],
      ...updated.toJson(),
      'updated_at': DateTime.now().toIso8601String(),
    };
    // Niente gradi né forza armata nell'app: spariscono alla prima modifica.
    next..remove('grado')..remove('forza');
    if (updated.titolo == null) next.remove('titolo');
    if (updated.mamlNumber == null) next.remove('maml_number');
    users[idx] = next;
    await _db.saveUsers(users);
  }

  /// Data e luogo di nascita (certificati ES-04/05), cifrati come il nome.
  String birthOf(String userId) =>
      (_db.users.where((u) => u['id'] == userId).firstOrNull?['nascita'] as String?) ?? '';

  Future<void> setBirth(String userId, String birth) async {
    final users = _db.users.toList();
    final idx = users.indexWhere((u) => u['id'] == userId);
    if (idx < 0 || users[idx]['nascita'] == birth) return;
    users[idx] = {...users[idx], 'nascita': birth};
    await _db.saveUsers(users);
  }

  /// L'istruttore prende visione dell'emendamento [n] del MTOE.
  Future<void> ackMtoeAmendment(String userId, int n) async {
    await _db.refresh();
    final users = _db.users.toList();
    final idx = users.indexWhere((u) => u['id'] == userId);
    if (idx < 0) return;
    users[idx] = {
      ...users[idx],
      'mtoe_acks': {...?(users[idx]['mtoe_acks'] as Map?), '$n': _ymd(DateTime.now())},
    };
    await _db.saveUsers(users);
  }

  /// Presa visione del conferimento con decorrenza [decorrenza] (yyyy-MM-dd).
  Future<void> ackConferimento(String userId, String decorrenza) async {
    await _db.refresh();
    final users = _db.users.toList();
    final idx = users.indexWhere((u) => u['id'] == userId);
    if (idx < 0) return;
    users[idx] = {
      ...users[idx],
      'conf_acks': {...?(users[idx]['conf_acks'] as Map?), decorrenza: _ymd(DateTime.now())},
    };
    await _db.saveUsers(users);
  }

  Future<void> updatePassword(String userId, String newPassword, {bool mustChange = false}) =>
      _db.updateUserPassword(userId, GhDbService.hashPassword(newPassword), mustChange: mustChange);

  /// Dal login: marca la riga e avvisa gli admin. Non dice se l'utente esiste.
  /// Restituisce il nome del richiedente da notificare, null se non c'è nulla da fare.
  Future<String?> requestPasswordReset(String username) async {
    await _db.refresh();
    final users = _db.users.toList();
    final idx = resetRequestIndex(users, username);
    if (idx < 0) return null;
    users[idx] = {...users[idx], 'password_reset_requested_at': DateTime.now().toIso8601String()};
    await _db.saveUsers(users);
    return AppUser.fromJson(users[idx]).fullName;
  }

  /// L'admin imposta [tempPassword], da cambiare al primo accesso.
  Future<void> resetPassword(String userId, String tempPassword) async {
    await _db.refresh();
    await updatePassword(userId, tempPassword, mustChange: true);
  }

  /// Chiude una richiesta senza toccare la password (chiunque può inviarne una).
  Future<void> dismissPasswordResetRequest(String userId) async {
    await _db.refresh();
    final users = _db.users.toList();
    final idx = users.indexWhere((u) => u['id'] == userId);
    if (idx < 0) return;
    users[idx] = {...users[idx]}..remove('password_reset_requested_at');
    await _db.saveUsers(users);
  }

  Future<void> deleteUser(String userId) async {
    final users = _db.users.where((u) => u['id'] != userId).toList();
    await _db.saveUsers(users);
  }

  Future<void> deleteUsers(Iterable<String> userIds) async {
    final ids = userIds.toSet();
    if (ids.isEmpty) return;
    final users = _db.users.where((u) => !ids.contains(u['id'])).toList();
    await _db.saveUsers(users);
  }

  Future<void> deactivateUser(String userId) async {
    final users = _db.users.toList();
    final idx = users.indexWhere((u) => u['id'] == userId);
    if (idx < 0) return;
    users[idx] = {
      ...users[idx],
      'is_active': false,
      'updated_at': DateTime.now().toIso8601String(),
    };
    await _db.saveUsers(users);
  }

  static String _ymd(DateTime d) => d.toIso8601String().substring(0, 10);

  /// Attiva/chiude l'OJT. Attivando si azzera la data di fine; chiudendo la
  /// si registra ([ojtEndAt] o oggi) se non c'è già. Tipo, inizio e note
  /// restano nello stato di servizio.
  Future<void> setGoOverride(String userId, bool value,
      {String? ojtKind, DateTime? ojtAt, DateTime? ojtEndAt}) async {
    final users = _db.users.toList();
    final idx = users.indexWhere((u) => u['id'] == userId);
    if (idx < 0) return;
    final updated = Map<String, dynamic>.from(users[idx]);
    updated['go_override'] = value;
    if (value) {
      if (ojtKind != null) updated['ojt_kind'] = ojtKind;
      if (ojtAt != null) updated['ojt_at'] = _ymd(ojtAt);
      updated.remove('ojt_end_at');
    } else if (updated['ojt_at'] != null) {
      updated['ojt_end_at'] ??= _ymd(ojtEndAt ?? DateTime.now());
    }
    updated['updated_at'] = DateTime.now().toIso8601String();
    users[idx] = updated;
    await _db.saveUsers(users);
  }

  /// Modifica manuale dello stato di servizio OJT (admin): tipo, inizio, fine
  /// e note. Con fine vuota l'OJT è in corso (GO attivo), con fine l'OJT è chiuso.
  Future<void> setOjt(String userId,
      {required String kind,
      required DateTime startAt,
      DateTime? endAt,
      String? note,
      String? tutorId,
      bool fresh = false}) async {
    final users = _db.users.toList();
    final idx = users.indexWhere((u) => u['id'] == userId);
    if (idx < 0) return;
    final updated = Map<String, dynamic>.from(users[idx]);
    // Nuovo affiancamento: il precedente (con i suoi periodi) va nello
    // storico, così il fascicolo conserva ogni MTOE-IS-01/02 stampabile.
    if (fresh && updated['ojt_at'] != null) {
      updated['ojt_history'] = [
        ...((updated['ojt_history'] as List?) ?? const []),
        {
          'kind': updated['ojt_kind'],
          'at': updated['ojt_at'],
          'end_at': updated['ojt_end_at'] ?? _ymd(DateTime.now()),
          'tutor_id': updated['ojt_tutor_id'],
          'periods': updated['ojt_periods'] ?? const [],
          'note': updated['ojt_note'],
        },
      ];
      updated.remove('ojt_periods');
    }
    tutorId == null ? updated.remove('ojt_tutor_id') : updated['ojt_tutor_id'] = tutorId;
    updated['ojt_kind'] = kind;
    updated['ojt_at'] = _ymd(startAt);
    endAt == null ? updated.remove('ojt_end_at') : updated['ojt_end_at'] = _ymd(endAt);
    final n = note?.trim() ?? '';
    n.isEmpty ? updated.remove('ojt_note') : updated['ojt_note'] = n;
    updated['go_override'] = endAt == null;
    updated['updated_at'] = DateTime.now().toIso8601String();
    users[idx] = updated;
    await _db.saveUsers(users);
  }

  /// Periodo di affiancamento convalidato da chi lo ha tenuto ([byId]):
  /// teoria in periodi, pratica in volte. L'argomento lo scrive chi convalida.
  Future<void> addOjtPeriod(String userId,
      {required String fase,
      required String argomento,
      required int n,
      required DateTime data,
      required String byId}) async {
    await _db.refresh();
    final users = _db.users.toList();
    final idx = users.indexWhere((u) => u['id'] == userId);
    if (idx < 0) return;
    users[idx] = {
      ...users[idx],
      'ojt_periods': [
        ...((users[idx]['ojt_periods'] as List?) ?? const []),
        {
          'id': DateTime.now().microsecondsSinceEpoch.toString(),
          'fase': fase,
          'argomento': argomento.trim(),
          'n': n,
          'data': _ymd(data),
          'by': byId,
        },
      ],
    };
    await _db.saveUsers(users);
  }

  Future<void> removeOjtPeriod(String userId, String periodId) async {
    await _db.refresh();
    final users = _db.users.toList();
    final idx = users.indexWhere((u) => u['id'] == userId);
    if (idx < 0) return;
    users[idx] = {
      ...users[idx],
      'ojt_periods': [
        for (final p in ((users[idx]['ojt_periods'] as List?) ?? const []))
          if ((p as Map)['id'] != periodId) p,
      ],
    };
    await _db.saveUsers(users);
  }

  Future<void> setCurrencyLostAt(String userId, DateTime? date) async {
    final users = _db.users.toList();
    final idx = users.indexWhere((u) => u['id'] == userId);
    if (idx < 0) return;
    final updated = Map<String, dynamic>.from(users[idx]);
    if (date == null) {
      updated.remove('currency_lost_at');
    } else {
      updated['currency_lost_at'] = date.toIso8601String().substring(0, 10);
    }
    updated['updated_at'] = DateTime.now().toIso8601String();
    users[idx] = updated;
    await _db.saveUsers(users);
  }

  Future<void> setDaaExpiry(String userId, DateTime? expiry) async {
    final users = _db.users.toList();
    final idx = users.indexWhere((u) => u['id'] == userId);
    if (idx < 0) return;
    final updated = Map<String, dynamic>.from(users[idx]);
    // La scadenza sostituita va nello storico: serve a ricostruire la
    // currency M10 alle date passate (PDF di archiviazione).
    final old = updated['daaa_expiry'] as String?;
    final next = expiry?.toIso8601String().substring(0, 10);
    if (old != null && old != next) {
      updated['daaa_history'] = ({
        ...((updated['daaa_history'] as List?) ?? const []).cast<String>(),
        old,
      }.toList()
        ..sort());
    }
    if (expiry == null) {
      updated.remove('daaa_expiry');
    } else {
      updated['daaa_expiry'] = expiry.toIso8601String().substring(0, 10);
    }
    updated['updated_at'] = DateTime.now().toIso8601String();
    users[idx] = updated;
    await _db.saveUsers(users);
  }
}
