import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user_models.dart';
import '../services/auth_service.dart';
import '../services/gh_db_service.dart';
import '../services/notification_service.dart';

final authProvider = ChangeNotifierProvider((ref) => AuthProvider());

class AuthProvider extends ChangeNotifier {
  final _auth = AuthService();
  final _db = GhDbService();

  AppUser? _user;
  bool _loading = false;
  bool _dbInitialized = false;
  String? _error;
  int _unreadCount = 0;

  AppUser? get currentUser => _user;
  bool get isLoading => _loading;
  bool get dbInitialized => _dbInitialized;
  String? get error => _error;
  bool get isLoggedIn => _user != null;
  int get unreadCount => _unreadCount;

  void setUnreadCount(int v) {
    _unreadCount = v;
    notifyListeners();
  }

  void decrementUnread() {
    if (_unreadCount > 0) {
      _unreadCount--;
      notifyListeners();
    }
  }

  Future<void> initDb() async {
    if (_dbInitialized) return;
    await _db.init();
    _dbInitialized = true;
    notifyListeners();
  }

  Future<bool> login(String username, String password) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      if (!_dbInitialized) {
        await _db.init();
        _dbInitialized = true;
      } else {
        // La password reimpostata da un admin deve valere anche con il login già aperto.
        await _db.refresh();
      }
      final user = _auth.login(username, password);
      if (user == null) {
        _error = 'Credenziali non valide.';
        _loading = false;
        notifyListeners();
        return false;
      }
      _user = user;
      _unreadCount = _db.notifications
          .where((n) => n['user_id'] == user.id && n['is_read'] != true)
          .length;
      _loading = false;
      notifyListeners();
      // ponytail: solo l'id utente nel browser, mai la password
      final prefs = await SharedPreferences.getInstance();
      prefs.setString(_uidKey, user.id);
      _remember(prefs, user.id);
      _setupNotifications(user.id).ignore();
      return true;
    } catch (e) {
      _error = 'Errore di connessione: $e';
      _loading = false;
      notifyListeners();
      return false;
    }
  }

  static const _uidKey = 'corsi_uid';
  static const _accountsKey = 'corsi_accounts';

  /// Account entrati su questo dispositivo (solo id): si passa dall'uno
  /// all'altro senza password, come in AVES Tecnici. «Esci» toglie il proprio.
  /// Con `linked_accounts` sulla riga utente (come AVES) entrano anche quelli
  /// collegati: vale solo dall'account che li elenca, mai al contrario.
  List<String> _saved = const [];

  void _remember(SharedPreferences prefs, String uid) {
    final row = _db.users.where((u) => u['id'] == uid).firstOrNull;
    final linked = (row?['linked_accounts'] as List?)?.cast<String>() ?? [];
    _saved = {...?prefs.getStringList(_accountsKey), uid, ...linked}.toList();
    prefs.setStringList(_accountsKey, _saved);
  }

  List<AppUser> get otherAccounts => [
        for (final raw in _db.users)
          if (raw['id'] != _user?.id &&
              _saved.contains(raw['id']) &&
              raw['is_active'] != false)
            AppUser.fromJson(raw),
      ];

  /// Passa a un altro account già entrato su questo dispositivo.
  Future<AppUser?> switchAccount(String uid) async {
    final raw = _db.users
        .where((u) => u['id'] == uid && u['is_active'] != false)
        .firstOrNull;
    if (raw == null) return null;
    _user = AppUser.fromJson(raw);
    _unreadCount = _db.notifications
        .where((n) => n['user_id'] == uid && n['is_read'] != true)
        .length;
    final prefs = await SharedPreferences.getInstance();
    prefs.setString(_uidKey, uid);
    _remember(prefs, uid);
    notifyListeners();
    _setupNotifications(uid).ignore();
    return _user;
  }

  /// Ripristina la sessione salvata (id utente) dopo un reload della pagina.
  Future<bool> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = prefs.getString(_uidKey);
    if (uid == null) return false;
    try {
      await initDb();
    } catch (_) {
      return false;
    }
    final raw = _db.users
        .where((u) => u['id'] == uid && u['is_active'] != false)
        .firstOrNull;
    if (raw == null) {
      await prefs.remove(_uidKey);
      return false;
    }
    _user = AppUser.fromJson(raw);
    _remember(prefs, uid);
    _unreadCount = _db.notifications
        .where((n) => n['user_id'] == uid && n['is_read'] != true)
        .length;
    notifyListeners();
    _setupNotifications(uid).ignore();
    return true;
  }

  /// Best-effort, non bloccante: pulizia notifiche legacy, permesso di sistema,
  /// sottoscrizione push del dispositivo e riepilogo delle non lette.
  Future<void> _setupNotifications(String userId) async {
    try {
      final svc = NotificationService();
      await svc.pruneLegacy();
      _unreadCount = svc.getUnreadCount(userId);
      notifyListeners();
      await svc.registerPushSubscription(userId);
      await svc.syncBrowserNotifications(userId);
    } catch (_) {}
  }

  Future<void> reloadDb() async {
    await _db.refresh();
    if (_user != null) {
      _unreadCount = _db.notifications
          .where((n) => n['user_id'] == _user!.id && n['is_read'] != true)
          .length;
    }
    notifyListeners();
  }

  /// [keepAccount]: «Aggiungi account», la sessione si chiude ma l'account
  /// resta tra quelli del cambio account.
  Future<void> signOut({bool keepAccount = false}) async {
    final prefs = await SharedPreferences.getInstance();
    prefs.remove(_uidKey);
    if (!keepAccount && _user != null) {
      _saved = [..._saved]..remove(_user!.id);
      prefs.setStringList(_accountsKey, _saved);
    }
    _user = null;
    _unreadCount = 0;
    _dbInitialized = false;
    notifyListeners();
  }
}
