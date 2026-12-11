import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../config/gh_config.dart';
import '../utils/local_bin_cache.dart';
import 'crypto_service.dart';
import 'reference_service.dart';

class GhDbService {
  static final GhDbService _instance = GhDbService._internal();
  factory GhDbService() => _instance;
  GhDbService._internal();

  static String get _base =>
      '${GhConfig.apiRoot}/repos/${GhConfig.owner}/${GhConfig.dataRepo}/contents/db';

  final Map<String, Map<String, dynamic>> _cache = {};
  final _crypto = CryptoService();

  // ── Hashing password (PBKDF2-HMAC-SHA256, salt per-utente) ──────────────────
  // Formato corrente: `pbkdf2$<iter>$<saltB64>$<hashB64>`.
  // Formato legacy: SHA-256 esadecimale di (password + salt globale).
  // `verifyPassword` accetta entrambi; i vecchi hash vengono migrati al primo
  // login andato a buon fine (vedi AuthService).
  static const int _pbkdf2Iterations = 10000;

  static String hashPassword(String password) {
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final dk = _pbkdf2(utf8.encode(password), salt, _pbkdf2Iterations, 32);
    return 'pbkdf2\$$_pbkdf2Iterations\$${base64.encode(salt)}\$${base64.encode(dk)}';
  }

  static bool isLegacyHash(String stored) => !stored.startsWith('pbkdf2\$');

  static bool verifyPassword(String password, String stored) {
    if (stored.startsWith('pbkdf2\$')) {
      final parts = stored.split('\$');
      if (parts.length != 4) return false;
      final iter = int.tryParse(parts[1]) ?? 0;
      if (iter <= 0) return false;
      final salt = base64.decode(parts[2]);
      final expected = base64.decode(parts[3]);
      final dk = _pbkdf2(utf8.encode(password), salt, iter, expected.length);
      return _constTimeEquals(dk, expected);
    }
    // Legacy: SHA-256(password + salt globale)
    final legacy = sha256.convert(utf8.encode(password + GhConfig.passwordSalt)).toString();
    return _constTimeEquals(utf8.encode(legacy), utf8.encode(stored));
  }

  static List<int> _pbkdf2(List<int> password, List<int> salt, int iterations, int dkLen) {
    final hmac = Hmac(sha256, password);
    final out = <int>[];
    var block = 1;
    while (out.length < dkLen) {
      final blockSalt = <int>[
        ...salt,
        (block >> 24) & 0xff,
        (block >> 16) & 0xff,
        (block >> 8) & 0xff,
        block & 0xff,
      ];
      var u = hmac.convert(blockSalt).bytes;
      final t = List<int>.from(u);
      for (var i = 1; i < iterations; i++) {
        u = hmac.convert(u).bytes;
        for (var j = 0; j < t.length; j++) {
          t[j] ^= u[j];
        }
      }
      out.addAll(t);
      block++;
    }
    return out.sublist(0, dkLen);
  }

  static bool _constTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  Map<String, dynamic> _encryptUser(Map<String, dynamic> u) => {
    ...u,
    'nome': _crypto.encryptNullable(u['nome'] as String?),
    'cognome': _crypto.encryptNullable(u['cognome'] as String?),
    'email': _crypto.encryptNullable(u['email'] as String?),
    'username': _crypto.encryptNullable(u['username'] as String?),
    if (u.containsKey('nascita')) 'nascita': _crypto.encryptNullable(u['nascita'] as String?),
  };

  Map<String, dynamic> _decryptUser(Map<String, dynamic> u) => {
    ...u,
    'nome': _crypto.decryptNullable(u['nome'] as String?),
    'cognome': _crypto.decryptNullable(u['cognome'] as String?),
    'email': _crypto.decryptNullable(u['email'] as String?),
    'username': _crypto.decryptNullable(u['username'] as String?),
    if (u.containsKey('nascita')) 'nascita': _crypto.decryptNullable(u['nascita'] as String?),
  };

  /// Normalizza `laboratorio.json` conservando tutte le chiavi esistenti
  /// (items, piani, movimenti e qualunque altra chiave futura/sconosciuta).
  static Map<String, dynamic> normalizeLaboratorio(dynamic data) {
    final m = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
    return <String, dynamic>{
      ...m,
      'items': List<dynamic>.from(m['items'] as List? ?? const []),
      'piani': Map<String, dynamic>.from(m['piani'] as Map? ?? const {}),
      'movimenti': List<dynamic>.from(m['movimenti'] as List? ?? const []),
    };
  }

  dynamic _normalizeLoaded(String fileName, dynamic data) {
    if (fileName == 'users.json') {
      final items = List<Map<String, dynamic>>.from(data as List? ?? []);
      return items.map(_decryptUser).toList();
    }
    if (fileName == 'laboratorio.json') {
      return normalizeLaboratorio(data);
    }
    return data;
  }

  static const _files = [
    'reference.json',
    'users.json',
    'courses.json',
    'schedules.json',
    'records.json',
    'grades.json',
    'updates.json',
    'amc.json',
    'notes.json',
    'notifications.json',
    'push_subscriptions.json',
    'questionnaires.json',
    'laboratorio.json',
    'maml_scans.json',
    'certificates.json',
  ];

  /// Cresce a ogni reload o modifica locale di maml_scans.json: i widget MAML
  /// lo ascoltano per aggiornarsi senza ricaricare l'intera schermata.
  final changes = ValueNotifier<int>(0);

  Future<void> init() async {
    _cache.clear();
    ReferenceService.invalidateLabelCache();
    await Future.wait(_files.map((f) async => _cache[f] = await _fetchFile(f)));
    changes.value++;
  }

  /// Riallinea la cache a GitHub senza svuotarla: un solo listing e poi si
  /// scaricano solo i file il cui sha è cambiato. I file con scritture in
  /// coda o in corso si saltano, così i dati ottimistici non vengono mai
  /// sovrascritti con la versione vecchia (e non serve attendere le PUT).
  Future<void> refresh() async {
    // Ritenta in background i salvataggi falliti, senza bloccare il chiamante.
    for (final f in _pending.keys.toList()) {
      _startDrain(f);
    }
    final remote = await _remoteShas();
    if (remote == null) return; // offline: si resta sulla cache
    bool busy(String f) => _pending.containsKey(f) || _drains.containsKey(f);
    final stale = _files
        .where((f) => !busy(f) && (remote[f] ?? '') != _getSha(f))
        .toList();
    await Future.wait(
      stale.map((f) async {
        final entry = await _fetchFile(f);
        if (!busy(f)) _cache[f] = entry; // una scrittura può partire durante il fetch
      }),
    );
    ReferenceService.invalidateLabelCache();
    if (stale.isNotEmpty) changes.value++;
  }

  static String get _blobBase =>
      '${GhConfig.apiRoot}/repos/${GhConfig.owner}/${GhConfig.dataRepo}/git/blobs';

  // L'API GitHub risponde con Cache-Control max-age=60: senza un parametro
  // sempre diverso il browser serve la risposta vecchia di fino a un minuto
  // (dati stale subito dopo un salvataggio).
  Uri _fresh(String url) => Uri.parse(url).replace(queryParameters: {
        '_': DateTime.now().microsecondsSinceEpoch.toString(),
      });

  Future<Map<String, dynamic>> _fetchFile(String fileName) async {
    final res = await http.get(
      _fresh('$_base/$fileName'),
      headers: {
        ...GhConfig.authHeaders(),
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      },
    ).timeout(const Duration(seconds: 30));
    if (res.statusCode == 200) {
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final sha = j['sha'] as String;
      String content;

      final inlineContent = j['content'] as String?;
      if (inlineContent != null && inlineContent.trim().isNotEmpty) {
        // File ≤1MB: content is inline base64 in the metadata response
        content = utf8.decode(base64.decode(inlineContent.replaceAll('\n', '')));
      } else {
        // File >1MB: fetch raw via Git Blobs API
        final blobRes = await http.get(
          Uri.parse('$_blobBase/$sha'),
          headers: {
            ...GhConfig.authHeaders(),
            'Accept': 'application/vnd.github.raw+json',
            'X-GitHub-Api-Version': '2022-11-28',
          },
        ).timeout(const Duration(seconds: 30));
        if (blobRes.statusCode != 200) {
          throw Exception('GitHub blob ${blobRes.statusCode} loading $fileName');
        }
        content = blobRes.body;
      }

      return {
        'data': _normalizeLoaded(fileName, jsonDecode(content)),
        'sha': sha,
      };
    }
    if (res.statusCode == 404) {
      return {
        'data': switch (fileName) {
          'reference.json' => <String, dynamic>{},
          'laboratorio.json' => <String, dynamic>{
              'items': <dynamic>[],
              'piani': <String, dynamic>{},
              'movimenti': <dynamic>[],
            },
          _ => <dynamic>[],
        },
        'sha': '',
      };
    }
    throw Exception('GitHub API ${res.statusCode} loading $fileName');
  }

  dynamic _getData(String f) => _cache[f]?['data'];
  /// Contenuto in cache del file: cambia identità a ogni scrittura o refresh,
  /// serve come chiave per gli indici derivati (GradeService).
  Object? rawData(String f) => _getData(f);
  String _getSha(String f) => _cache[f]?['sha'] as String? ?? '';

  // ── Coda di scrittura ottimistica (file ad alta frequenza) ─────────────────
  // La cache viene aggiornata subito e la PUT su GitHub avviene in background;
  // salvataggi ravvicinati sullo stesso file vengono fusi nell'ultimo payload,
  // quindi N salvataggi consecutivi costano 1-2 PUT invece di N.

  /// Numero di file con scritture in corso o in attesa (per l'indicatore UI).
  static final ValueNotifier<int> pendingSaves = ValueNotifier<int>(0);

  /// Ultimo errore di salvataggio in background (null = tutto ok).
  static final ValueNotifier<String?> saveError = ValueNotifier<String?>(null);

  final Map<String, ({dynamic data, dynamic wire, String msg})> _pending = {};
  final Map<String, Future<void>> _drains = {};

  void _updatePendingCount() {
    pendingSaves.value = {..._drains.keys, ..._pending.keys}.length;
  }

  /// [wire] è il payload effettivamente spedito a GitHub, se diverso da
  /// [data] (es. users.json: cache in chiaro, scrittura cifrata).
  void _enqueueWrite(String fileName, dynamic data, String msg, {dynamic wire}) {
    _cache[fileName] = {'data': data, 'sha': _getSha(fileName)};
    _pending[fileName] = (data: data, wire: wire ?? data, msg: msg);
    saveError.value = null;
    _startDrain(fileName);
  }

  void _startDrain(String fileName) {
    if (!_drains.containsKey(fileName) && _pending.containsKey(fileName)) {
      _drains[fileName] = _drain(fileName).whenComplete(() {
        _drains.remove(fileName);
        _updatePendingCount();
      });
    }
    _updatePendingCount();
  }

  Future<void> _drain(String fileName) async {
    while (_pending.containsKey(fileName)) {
      final job = _pending.remove(fileName)!;
      try {
        await _putLatest(fileName, job.wire, job.msg);
      } catch (e) {
        // Non perdere il payload: se nel frattempo non ne è arrivato uno più
        // recente, rimettilo in coda; verrà ritentato al prossimo salvataggio
        // o da refresh().
        _pending.putIfAbsent(fileName, () => job);
        saveError.value = 'Salvataggio $fileName non riuscito: $e';
        return;
      }
    }
  }

  Future<void> _putLatest(String fileName, dynamic data, String msg) async {
    final newSha = await _putToGitHub(fileName, data, msg);
    // Aggiorna solo lo sha: la cache può già contenere dati più recenti
    // in attesa di scrittura.
    final cur = _cache[fileName];
    _cache[fileName] = {'data': cur?['data'] ?? data, 'sha': newSha};
  }

  /// Tentativi massimi per una scrittura (1 iniziale + retry).
  static const int _maxWriteAttempts = 6;
  final _rng = Random();

  /// PUT su GitHub con retry ed exponential backoff. Ritenta sia sui
  /// conflitti (409, con refresh dello sha) sia sugli errori transitori
  /// (403/429/5xx, timeout, rete assente): con un token condiviso da tutti
  /// gli utenti un rate-limit momentaneo o un hiccup di rete non deve far
  /// fallire il salvataggio al primo colpo. Ritorna lo sha aggiornato.
  /// [merge]: sul 409 non sovrascrive ma lancia [ConflictException], così il
  /// chiamante rilegge il file e riapplica la modifica.
  Future<String> _putToGitHub(String fileName, dynamic data, String msg,
      {bool merge = false}) async {
    for (var attempt = 1; attempt <= _maxWriteAttempts; attempt++) {
      final sha = _getSha(fileName);
      final body = <String, dynamic>{
        'message': msg,
        'content': base64.encode(utf8.encode(jsonEncode(data))),
        if (sha.isNotEmpty) 'sha': sha,
      };

      final http.Response res;
      try {
        res = await http
            .put(
              Uri.parse('$_base/$fileName'),
              headers: {
                ...GhConfig.authHeaders(),
                'Accept': 'application/vnd.github+json',
                'Content-Type': 'application/json',
                'X-GitHub-Api-Version': '2022-11-28',
              },
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 30));
      } catch (e) {
        if (attempt == _maxWriteAttempts) {
          throw Exception('Rete non raggiungibile scrivendo $fileName: $e');
        }
        await _backoff(attempt);
        continue;
      }

      if (res.statusCode == 200 || res.statusCode == 201) {
        return ((jsonDecode(res.body) as Map)['content'] as Map)['sha'] as String;
      }

      final retryable = res.statusCode == 409 ||
          res.statusCode == 403 ||
          res.statusCode == 429 ||
          res.statusCode >= 500;
      if (!retryable ||
          attempt == _maxWriteAttempts ||
          (merge && res.statusCode == 409)) {
        if (res.statusCode == 409) {
          throw ConflictException('Conflitto scrittura dopo $attempt tentativi.');
        }
        throw Exception('GitHub API ${res.statusCode}: ${res.body}');
      }

      if (res.statusCode == 409) {
        await _refreshSha(fileName);
        await _backoff(attempt);
      } else {
        await _waitForRateLimit(res);
      }
    }
    throw Exception('Salvataggio $fileName non riuscito dopo $_maxWriteAttempts tentativi.');
  }

  Future<void> _backoff(int attempt) async {
    final ms = min(1000 * (1 << (attempt - 1)), 16000);
    await Future<void>.delayed(Duration(milliseconds: ms + _rng.nextInt(400)));
  }

  /// Attende secondo l'header Retry-After / X-RateLimit-Reset di GitHub
  /// quando presente (rate-limit primario o secondario), altrimenti applica
  /// un'attesa di default.
  Future<void> _waitForRateLimit(http.Response res) async {
    final retryAfter = int.tryParse(res.headers['retry-after'] ?? '');
    if (retryAfter != null) {
      await Future<void>.delayed(Duration(seconds: retryAfter.clamp(1, 30)));
      return;
    }
    final resetEpoch = int.tryParse(res.headers['x-ratelimit-reset'] ?? '');
    if (resetEpoch != null) {
      final waitSecs = resetEpoch - DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (waitSecs > 0) {
        await Future<void>.delayed(Duration(seconds: waitSecs.clamp(1, 30)));
        return;
      }
    }
    await Future<void>.delayed(const Duration(seconds: 2));
  }

  /// Recupera solo lo sha corrente del file (listing della directory, senza
  /// scaricare il contenuto) mantenendo i dati ottimistici in cache.
  Future<void> _refreshSha(String fileName) async {
    final sha = (await _remoteShas())?[fileName];
    if (sha == null) return;
    _cache[fileName] = {'data': _cache[fileName]?['data'], 'sha': sha};
  }

  /// nome file → sha corrente, da un solo listing della cartella dati.
  /// Null se la rete o l'API non rispondono.
  Future<Map<String, String>?> _remoteShas() async {
    try {
      final res = await http.get(
        _fresh(_base),
        headers: {
          ...GhConfig.authHeaders(),
          'Accept': 'application/vnd.github+json',
          'X-GitHub-Api-Version': '2022-11-28',
        },
      ).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return null;
      return {
        for (final e in (jsonDecode(res.body) as List).cast<Map<String, dynamic>>())
          e['name'] as String: e['sha'] as String,
      };
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeFile(String fileName, dynamic data, String msg,
      {bool merge = false}) async {
    try {
      final newSha = await _putToGitHub(fileName, data, msg, merge: merge);
      _cache[fileName] = {'data': data, 'sha': newSha};
      saveError.value = null;
    } catch (e) {
      saveError.value = 'Salvataggio $fileName non riuscito: $e';
      rethrow;
    }
  }

  // ── Backup settimanale (MTOE §2.7) ─────────────────────────────────────────
  /// Le scansioni MAML sono binari in `maml/`, fuori dal backup: un indice
  /// ripristinato punterebbe a file assenti.
  static const _notBackedUp = {'maml_scans.json'};

  /// I file dati come stanno su GitHub, nomi cifrati con la chiave dell'app.
  Map<String, dynamic> backupFiles() => {
        for (final f in _files)
          if (!_notBackedUp.contains(f))
            f: f == 'users.json' ? users.map(_encryptUser).toList() : _getData(f),
      };

  /// Ricrea dal backup ciò che manca senza toccare né cancellare i dati
  /// presenti. Restituisce le righe ricreate per file.
  Future<Map<String, int>> restoreBackup(Map<String, dynamic> files) async {
    if (pendingSaves.value > 0) {
      throw StateError('salvataggi in corso, riprova tra qualche secondo');
    }
    await refresh();
    final plan = mergeBackup({for (final f in _files) f: _getData(f)}, {
      for (final e in files.entries)
        if (_files.contains(e.key) && !_notBackedUp.contains(e.key))
          e.key: e.key == 'users.json'
              ? [for (final u in e.value as List) _decryptUser(Map<String, dynamic>.from(u as Map))]
              : e.value,
    });
    for (final e in plan.entries) {
      final users = e.key == 'users.json';
      await _writeFile(
          e.key,
          users
              ? [for (final u in e.value.data as List) _encryptUser(u as Map<String, dynamic>)]
              : e.value.data,
          'ripristino da backup');
      if (users) _cache[e.key] = {'data': e.value.data, 'sha': _getSha(e.key)};
    }
    ReferenceService.invalidateLabelCache();
    changes.value++;
    return {for (final e in plan.entries) e.key: e.value.added};
  }

  /// Per ogni file del backup: le righe con id assente (liste) o il file
  /// intero se quello attuale è vuoto (reference/amc). Solo i file da scrivere.
  static Map<String, ({Object data, int added})> mergeBackup(
      Map<String, dynamic> current, Map<String, dynamic> backup) {
    final out = <String, ({Object data, int added})>{};
    for (final e in backup.entries) {
      final cur = current[e.key];
      final b = e.value;
      if (b is List) {
        final ids = {for (final m in cur as List? ?? const []) (m as Map)['id']};
        final add = [for (final m in b) if (!ids.contains((m as Map)['id'])) m];
        if (add.isNotEmpty) out[e.key] = (data: [...?cur, ...add], added: add.length);
      } else if (e.key == 'laboratorio.json' && b is Map) {
        final curMap = cur is Map ? Map<String, dynamic>.from(cur) : const <String, dynamic>{};
        final bMap = Map<String, dynamic>.from(b);
        final curItems = List<dynamic>.from(curMap['items'] as List? ?? const []);
        final curPiani = Map<String, dynamic>.from(curMap['piani'] as Map? ?? const {});
        final curMovs = List<dynamic>.from(curMap['movimenti'] as List? ?? const []);
        final itemIds = {for (final m in curItems) (m as Map)['id']};
        final addItems = [
          for (final m in bMap['items'] as List? ?? const [])
            if (!itemIds.contains((m as Map)['id'])) m,
        ];
        final bPiani = Map<String, dynamic>.from(bMap['piani'] as Map? ?? const {});
        final addPiani = {
          for (final p in bPiani.entries)
            if (!curPiani.containsKey(p.key)) p.key: p.value,
        };
        final movIds = {for (final m in curMovs) (m as Map)['id']};
        final addMovs = [
          for (final m in bMap['movimenti'] as List? ?? const [])
            if (!movIds.contains((m as Map)['id'])) m,
        ];
        final extraKeys = {
          for (final k in bMap.entries)
            if (k.key != 'items' &&
                k.key != 'piani' &&
                k.key != 'movimenti' &&
                !curMap.containsKey(k.key))
              k.key: k.value,
        };
        final added =
            addItems.length + addPiani.length + addMovs.length + extraKeys.length;
        if (added > 0) {
          out[e.key] = (
            data: <String, dynamic>{
              ...curMap,
              ...extraKeys,
              'items': [...curItems, ...addItems],
              'piani': {...curPiani, ...addPiani},
              if (curMap.containsKey('movimenti') || bMap.containsKey('movimenti'))
                'movimenti': [...curMovs, ...addMovs],
            },
            added: added,
          );
        }
      } else if (b is Map && b.isNotEmpty && ((cur as Map?)?.isEmpty ?? true)) {
        out[e.key] = (data: b, added: 1);
      }
    }
    return out;
  }

  int nextId(Iterable<Map<String, dynamic>> existing) {
    final ids = existing.map((e) => e['id']).whereType<int>().toSet();
    var candidate = DateTime.now().microsecondsSinceEpoch;
    while (ids.contains(candidate)) candidate++;
    return candidate;
  }

  Map<String, dynamic> get referenceData =>
      (_getData('reference.json') as Map<String, dynamic>?) ?? {};

  Map<String, dynamic> get amcData =>
      (_getData('amc.json') as Map<String, dynamic>?) ?? {};

  Future<void> saveAmc(Map<String, dynamic> data) =>
      _writeFile('amc.json', data, 'aggiornamento AMC');

  Future<void> saveReference(Map<String, dynamic> data) =>
      _writeFile('reference.json', data, 'aggiornamento tipi corso');

  List<Map<String, dynamic>> get users =>
      List<Map<String, dynamic>>.from(_getData('users.json') as List? ?? []);

  // ponytail: users/courses vanno in coda ottimistica come gli altri file: il
  // chiamante non aspetta la PUT (1-3 s). refresh() non sovrascrive mai i file
  // in coda, quindi niente dati stale; resta solo la finestra di una F5 entro
  // pochi secondi (il browser avvisa, vedi app.dart).
  Future<void> saveUsers(List<Map<String, dynamic>> data) async => _enqueueWrite(
      'users.json', data, 'aggiornamento utenti', wire: data.map(_encryptUser).toList());

  List<Map<String, dynamic>> get courses =>
      List<Map<String, dynamic>>.from(_getData('courses.json') as List? ?? []);

  Future<void> saveCourses(List<Map<String, dynamic>> data) async =>
      _enqueueWrite('courses.json', data, 'aggiornamento corsi');

  List<Map<String, dynamic>> get schedules =>
      List<Map<String, dynamic>>.from(_getData('schedules.json') as List? ?? []);

  Future<void> saveSchedules(List<Map<String, dynamic>> data) async =>
      _enqueueWrite('schedules.json', data, 'aggiornamento pianificazione');

  List<Map<String, dynamic>> get records =>
      List<Map<String, dynamic>>.from(_getData('records.json') as List? ?? []);

  Future<void> saveRecords(List<Map<String, dynamic>> data) async =>
      _enqueueWrite('records.json', data, 'aggiornamento presenze');

  List<Map<String, dynamic>> get grades =>
      List<Map<String, dynamic>>.from(_getData('grades.json') as List? ?? []);

  Future<void> saveGrades(List<Map<String, dynamic>> data) async =>
      _enqueueWrite('grades.json', data, 'aggiornamento voti');

  List<Map<String, dynamic>> get updates =>
      List<Map<String, dynamic>>.from(_getData('updates.json') as List? ?? []);

  Future<void> saveUpdates(List<Map<String, dynamic>> data) async =>
      _enqueueWrite('updates.json', data, 'aggiornamento ore istruttore');

  List<Map<String, dynamic>> get slotNotes =>
      List<Map<String, dynamic>>.from(_getData('notes.json') as List? ?? []);

  Future<void> saveSlotNotes(List<Map<String, dynamic>> data) async =>
      _enqueueWrite('notes.json', data, 'aggiornamento note slot');

  List<Map<String, dynamic>> get notifications =>
      List<Map<String, dynamic>>.from(_getData('notifications.json') as List? ?? []);

  /// Il workflow `push` di corsi-data invia il Web Push solo per i commit con
  /// questo messaggio (letture/cancellazioni non consumano minuti Actions).
  static const pushCommitMsg = 'nuove notifiche';

  /// [fresh]: contiene notifiche nuove. Le scritture ravvicinate vengono fuse
  /// (vedi [_enqueueWrite]), quindi il messaggio "nuove" resta finché non parte.
  // ponytail: se la PUT "nuove" fallisce e ne arriva una più recente, quel push si perde (la notifica no)
  Future<void> saveNotifications(List<Map<String, dynamic>> data, {bool fresh = false}) async =>
      _enqueueWrite('notifications.json', data,
          fresh || _pending['notifications.json']?.msg == pushCommitMsg
              ? pushCommitMsg
              : 'aggiornamento notifiche');

  /// Sottoscrizioni Web Push: `{user_id, endpoint, keys:{p256dh,auth}}`.
  List<Map<String, dynamic>> get pushSubscriptions =>
      List<Map<String, dynamic>>.from(_getData('push_subscriptions.json') as List? ?? []);

  Future<void> savePushSubscriptions(List<Map<String, dynamic>> data) async =>
      _enqueueWrite('push_subscriptions.json', data, 'aggiornamento sottoscrizioni push');

  /// Sessioni questionario qualità percepita (una per corso+modulo).
  List<Map<String, dynamic>> get questionnaires =>
      List<Map<String, dynamic>>.from(_getData('questionnaires.json') as List? ?? []);

  /// Read-modify-write con merge: a ogni conflitto rilegge il file remoto e
  /// riapplica [edit], così le risposte inviate insieme da più frequentatori
  /// non si sovrascrivono (gli altri file fanno last-writer-wins). [edit]
  /// ritorna false se non c'è niente da scrivere, o lancia per annullare.
  Future<void> editQuestionnaires(
          bool Function(List<Map<String, dynamic>> all) edit) =>
      _editMerge('questionnaires.json', 'aggiornamento questionari', edit);

  /// Dotazioni, piani e movimenti di laboratorio (`{"items": [...], "piani": {...}, "movimenti": [...]}`).
  Map<String, dynamic> get laboratorio =>
      normalizeLaboratorio(_getData('laboratorio.json'));

  /// Read-modify-write con merge su `laboratorio.json`, adattato per Map.
  Future<void> editLaboratorio(
          bool Function(Map<String, dynamic> doc) edit) =>
      _editMergeMap('laboratorio.json', 'aggiornamento laboratorio', edit);

  /// Registro dei certificati di riconoscimento (MTOE-ES-04/05): numero
  /// progressivo per anno, moduli e date. Nome e nascita copiati e cifrati:
  /// il certificato resta ristampabile anche dopo l'eliminazione dell'account.
  List<Map<String, dynamic>> get certificates => [
        for (final c in _getData('certificates.json') as List? ?? [])
          _certCrypt(Map<String, dynamic>.from(c as Map), false),
      ];

  /// Con merge come i questionari: due emissioni insieme non prendono lo
  /// stesso numero. [edit] lavora sui record in chiaro.
  Future<void> editCertificates(bool Function(List<Map<String, dynamic>> all) edit) =>
      _editMerge('certificates.json', 'aggiornamento certificati', (raw) {
        final plain = [for (final c in raw) _certCrypt(c, false)];
        if (!edit(plain)) return false;
        raw
          ..clear()
          ..addAll([for (final c in plain) _certCrypt(c, true)]);
        return true;
      });

  Map<String, dynamic> _certCrypt(Map<String, dynamic> c, bool enc) => {
        ...c,
        for (final k in const ['name', 'birth'])
          if (c[k] != null)
            k: enc
                ? _crypto.encryptNullable(c[k] as String?)
                : _crypto.decryptNullable(c[k] as String?),
      };

  Future<void> _editMerge(
      String f, String msg, bool Function(List<Map<String, dynamic>> all) edit) async {
    for (var attempt = 1;; attempt++) {
      _cache[f] = await _fetchFile(f);
      final all = List<Map<String, dynamic>>.from(_getData(f) as List? ?? []);
      if (!edit(all)) return;
      try {
        return await _writeFile(f, all, msg, merge: true);
      } on ConflictException {
        if (attempt == _maxWriteAttempts) rethrow;
        await _backoff(attempt);
      }
    }
  }

  Future<void> _editMergeMap(
      String f, String msg, bool Function(Map<String, dynamic> doc) edit) async {
    for (var attempt = 1;; attempt++) {
      _cache[f] = await _fetchFile(f);
      final raw = _getData(f);
      final doc = f == 'laboratorio.json'
          ? normalizeLaboratorio(raw)
          : (raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{});
      if (!edit(doc)) return;
      try {
        await _writeFile(f, doc, msg, merge: true);
        changes.value++;
        return;
      } on ConflictException {
        if (attempt == _maxWriteAttempts) rethrow;
        await _backoff(attempt);
      }
    }
  }

  /// Indice delle scansioni MAML: un record per utente (`id` = user id) con
  /// `approved` e `pending` = `{path, sha, mime, at, by}` o null.
  List<Map<String, dynamic>> get mamlScans =>
      List<Map<String, dynamic>>.from(_getData('maml_scans.json') as List? ?? []);

  Future<void> saveMamlScans(List<Map<String, dynamic>> data) async {
    await _writeFile('maml_scans.json', data, 'aggiornamento scansioni MAML');
    changes.value++;
  }

  // ── File binari (scansioni MAML), fuori dalla cache JSON ──────────────────
  static String get _root =>
      '${GhConfig.apiRoot}/repos/${GhConfig.owner}/${GhConfig.dataRepo}/contents';

  /// Il materiale didattico vive nel ramo `materiale`, con un solo commit
  /// sostituito a ogni pubblicazione: le sue versioni non pesano sulla storia
  /// di main. Stesso repo, così basta il token dell'app.
  static String? _branch(String path) =>
      path == 'materiale' || path.startsWith('materiale/') ? 'materiale' : null;

  Uri _binUri(String path, {bool fresh = false}) {
    final q = {
      if (_branch(path) != null) 'ref': _branch(path)!,
      if (fresh) '_': DateTime.now().microsecondsSinceEpoch.toString(),
    };
    return Uri.parse('$_root/$path').replace(queryParameters: q.isEmpty ? null : q);
  }

  /// Crea [path] e ne restituisce lo sha, che serve poi per cancellarlo.
  /// Per sovrascrivere un file esistente passare il suo [sha] (da [fileShas]).
  Future<String> putBinary(String path, Uint8List bytes, String msg, {String? sha}) async {
    final body = jsonEncode(
        {'message': msg, 'content': base64.encode(bytes), if (sha != null) 'sha': sha,
          if (_branch(path) != null) 'branch': _branch(path)});
    for (var attempt = 1;; attempt++) {
      final res = await http
          .put(
            _binUri(path),
            headers: {
              ...GhConfig.authHeaders(),
              'Accept': 'application/vnd.github+json',
              'Content-Type': 'application/json',
              'X-GitHub-Api-Version': '2022-11-28',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 120));
      if (res.statusCode == 200 || res.statusCode == 201) {
        return ((jsonDecode(res.body) as Map)['content'] as Map)['sha'] as String;
      }
      final retryable = res.statusCode == 409 || res.statusCode >= 500;
      if (!retryable || attempt == _maxWriteAttempts) {
        throw Exception('Caricamento non riuscito (${res.statusCode})');
      }
      await _backoff(attempt);
    }
  }

  Future<Uint8List> getBinary(String path) async {
    final res = await http
        .get(
          _binUri(path, fresh: true),
          headers: {
            ...GhConfig.authHeaders(),
            'Accept': 'application/vnd.github.raw+json',
            'X-GitHub-Api-Version': '2022-11-28',
          },
        )
        .timeout(const Duration(seconds: 120));
    if (res.statusCode != 200) {
      throw Exception('File non disponibile (${res.statusCode})');
    }
    return res.bodyBytes;
  }

  /// Come [getBinary], ma con cache persistente sul dispositivo (Cache Storage
  /// del browser) indicizzata per [sha]: i byte restano salvati cifrati così
  /// come arrivano da GitHub; se cambia [sha] la vecchia versione viene rimossa.
  Future<Uint8List> getBinaryCached(
    String path, {
    required String sha,
    String? evictPrefix,
  }) async {
    if (sha.isEmpty) return getBinary(path);
    final key = 'bin/$path?sha=$sha';
    final hit = await binCacheGet(key);
    if (hit != null) return hit;
    final bytes = await getBinary(path);
    await binCacheDeletePrefix(evictPrefix ?? 'bin/$path?');
    await binCachePut(key, bytes);
    return bytes;
  }

  /// Nomi di file e sottocartelle in [path] del repo dati; vuoto se non esiste.
  Future<List<String>> listDir(String path) async => (await fileShas(path)).keys.toList();

  /// nome → sha di file e sottocartelle in [path]; vuoto se non esiste.
  Future<Map<String, String>> fileShas(String path) async {
    final res = await http
        .get(
          _binUri(path, fresh: true),
          headers: {
            ...GhConfig.authHeaders(),
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28',
          },
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode == 404) return {};
    if (res.statusCode != 200) {
      throw Exception('Elenco non disponibile (${res.statusCode})');
    }
    return {
      for (final e in (jsonDecode(res.body) as List).cast<Map>())
        e['name'] as String: e['sha'] as String,
    };
  }

  /// Best effort: un file orfano non fa danni, un errore qui non blocca nulla.
  Future<void> deleteBinary(String path, String sha, String msg) async {
    try {
      await http
          .delete(
            _binUri(path),
            headers: {
              ...GhConfig.authHeaders(),
              'Accept': 'application/vnd.github+json',
              'Content-Type': 'application/json',
              'X-GitHub-Api-Version': '2022-11-28',
            },
            body: jsonEncode({'message': msg, 'sha': sha,
              if (_branch(path) != null) 'branch': _branch(path)}),
          )
          .timeout(const Duration(seconds: 30));
    } catch (_) {}
  }

  /// Ogni cambio password chiude la richiesta di reset; [mustChange] obbliga
  /// a sceglierne una nuova al prossimo accesso (password temporanea dell'admin).
  Future<void> updateUserPassword(String userId, String newHash,
      {bool mustChange = false}) async {
    final all = users;
    final idx = all.indexWhere((u) => u['id'] == userId);
    if (idx == -1) throw Exception('Utente non trovato');
    all[idx] = {...all[idx], 'password_hash': newHash,
      'must_change_password': mustChange,
      'updated_at': DateTime.now().toUtc().toIso8601String()}
      ..remove('password_reset_requested_at');
    await saveUsers(all);
  }
}

class ConflictException implements Exception {
  final String message;
  ConflictException(this.message);
  @override
  String toString() => message;
}
