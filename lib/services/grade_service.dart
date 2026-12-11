import '../models/course_models.dart';
import '../models/grade_models.dart';
import '../models/reference_models.dart';
import '../models/user_models.dart';
import 'gh_db_service.dart';
import 'reference_service.dart';

typedef ConfirmedLesson = ({DateTime date, int module, String code, String topic, String type});

class GradeService {
  final _db = GhDbService();
  final _refService = ReferenceService();

  List<Grade> getAllGrades() => _db.grades.map(Grade.fromJson).toList();

  List<Grade> getGradesForCourse(String courseId) =>
      getAllGrades().where((g) => g.courseId == courseId).toList();

  // Ordine preservato dal JSON array: l'utente conferma che i voti sono
  // registrati cronologicamente da sinistra a destra nell'array. Il sort per
  // data inverte i recuperi che hanno date errate (recupero < esame originale).
  List<Grade> getGradesForAttendee(String courseId, String attendeeId) =>
      getGradesForCourse(courseId)
          .where((g) => g.attendeeId == attendeeId)
          .toList();

  List<Grade> getGradesForModule(String courseId, int moduleNumber) =>
      getGradesForCourse(courseId)
          .where((g) => g.moduleNumber == moduleNumber)
          .toList();

  Map<int, AttendeeGradeSummary> getAttendeeSummary(String courseId, String attendeeId) {
    final grades = getGradesForAttendee(courseId, attendeeId);
    final map = <int, List<Grade>>{};
    for (final g in grades) {
      map.putIfAbsent(g.moduleNumber, () => []).add(g);
    }
    final assessmentCounts = _assessmentCountsByModule(courseId);
    return map.map((k, v) => MapEntry(
      k,
      AttendeeGradeSummary(
        attendeeId: attendeeId,
        moduleNumber: k,
        grades: v,
        assessmentCount: assessmentCounts[k] ?? 1,
      ),
    ));
  }

  // Numero di accertamenti previsti per modulo (assessmentCount), dal tipo
  // corso effettivo: serve ad AttendeeGradeSummary per non proporre in
  // aggiunta accertamenti oltre quelli previsti dal programma.
  Map<int, int> _assessmentCountsByModule(String courseId) {
    final raw = _db.courses.where((c) => c['id'] == courseId);
    if (raw.isEmpty) return {};
    final course = Course.fromJson(raw.first);
    final typeInfo =
        _refService.getEffectiveCourseType(course.courseTypeId, course.extensionTypeId, course.mamlCombinationId);
    if (typeInfo == null) return {};
    return {for (final m in typeInfo.modules) m.number: m.assessmentCount};
  }

  Future<Grade> addGrade({
    required String courseId,
    required String attendeeId,
    required int moduleNumber,
    required AssessmentType type,
    int accertamentoNumber = 1,
    required double score,
    required String enteredBy,
    DateTime? date,
    String? notes,
  }) async =>
      (await addGrades(
              courseId: courseId,
              scores: {attendeeId: score},
              moduleNumber: moduleNumber,
              type: type,
              accertamentoNumber: accertamentoNumber,
              enteredBy: enteredBy,
              date: date,
              notes: notes))
          .single;

  /// Voti della stessa prova per più frequentatori, in un solo salvataggio.
  Future<List<Grade>> addGrades({
    required String courseId,
    required Map<String, double> scores,
    required int moduleNumber,
    required AssessmentType type,
    int accertamentoNumber = 1,
    required String enteredBy,
    DateTime? date,
    String? notes,
  }) async {
    final now = DateTime.now();
    var i = 0;
    final add = [
      for (final e in scores.entries)
        <String, dynamic>{
          // +i: sul web DateTime ha la precisione del millisecondo.
          'id': (now.microsecondsSinceEpoch + i++).toRadixString(16),
          'course_id': courseId,
          'attendee_id': e.key,
          'module_number': moduleNumber,
          'type': type.value,
          // l'esame è unico per modulo: il numero ha senso solo per gli accertamenti.
          'accertamento_number': type == AssessmentType.esame ? 1 : accertamentoNumber,
          'score': e.value,
          'date': (date ?? now).toIso8601String().split('T').first,
          'entered_by': enteredBy,
          'notes': notes,
          'created_at': now.toIso8601String(),
        }
    ];
    await _db.saveGrades([..._db.grades, ...add]);
    return add.map(Grade.fromJson).toList();
  }

  Future<void> updateGrade(Grade updated) async {
    final grades = _db.grades.toList();
    final idx = grades.indexWhere((g) => g['id'] == updated.id);
    if (idx < 0) return;
    grades[idx] = updated.toJson();
    await _db.saveGrades(grades);
  }

  Future<void> deleteGrade(String gradeId) async {
    final grades = _db.grades.where((g) => g['id'] != gradeId).toList();
    await _db.saveGrades(grades);
  }

  Future<void> addGradeRecords(List<Map<String, dynamic>> records) async {
    await _db.saveGrades([..._db.grades, ...records]);
  }

  static String _nameKey(String s) {
    const from = 'àáèéìíòóùú', to = 'aaeeiioouu';
    final low = s.toLowerCase().split('').map((c) {
      final i = from.indexOf(c);
      return i < 0 ? c : to[i];
    }).join();
    return (low.split(RegExp(r"[\s'’]+")).where((t) => t.isNotEmpty).toList()..sort()).join(' ');
  }

  /// Esiti di Exam 147 («Esiti per Corsi SMAM.json», esame basic congelato):
  /// voti d'esame da aggiungere al corso, abbinati per nome (in qualunque
  /// ordine, senza accenti) e per modulo. Già registrati, non iscritti e
  /// tentativi esauriti finiscono in [skipped]. Lancia FormatException su un
  /// file che non è di Exam 147 o un modulo che il corso non ha.
  static ({List<Map<String, dynamic>> add, List<String> skipped, ModuleInfo module, DateTime date})
      planExam147Import(Map<String, dynamic> json,
          {required String courseId,
          required List<ModuleInfo> modules,
          required List<AppUser> attendees,
          required List<Grade> existing,
          required String enteredBy,
          DateTime? now}) {
    if (json['formato'] != 'exam147-esiti') {
      throw const FormatException('non è un file di esiti di Exam 147');
    }
    String norm(String c) => c.trim().toUpperCase().replaceFirst(RegExp(r'^M?0*(?=\d)'), '');
    final code = norm('${json['modulo'] ?? ''}');
    final module = modules.where((m) => norm(m.displayCode) == code).firstOrNull;
    if (module == null) throw FormatException('il modulo $code non è nel programma del corso');
    final date = DateTime.parse(json['data'] as String);
    final day = date.toIso8601String().split('T').first;
    final t = now ?? DateTime.now();
    final add = <Map<String, dynamic>>[];
    final skipped = <String>[];
    for (final (i, e) in (json['esiti'] as List).cast<Map<String, dynamic>>().indexed) {
      final name = e['nome'] as String;
      final score = (e['voto'] as num).toDouble();
      final key = _nameKey(name);
      final a = attendees.where((u) => _nameKey('${u.nome} ${u.cognome}') == key).firstOrNull;
      if (a == null) {
        skipped.add('$name: non iscritto al corso');
        continue;
      }
      final exams = existing.where((g) =>
          g.courseId == courseId &&
          g.attendeeId == a.id &&
          g.moduleNumber == module.number &&
          g.assessmentType == AssessmentType.esame);
      if (exams.any((g) => g.date.toIso8601String().startsWith(day) && (g.score - score).abs() < 0.005)) {
        skipped.add('$name: già registrato');
        continue;
      }
      if (exams.length >= AssessmentType.esame.maxAttempts) {
        skipped.add('$name: tentativi d\'esame esauriti');
        continue;
      }
      add.add({
        'id': (t.microsecondsSinceEpoch + i).toRadixString(16),
        'course_id': courseId,
        'attendee_id': a.id,
        'module_number': module.number,
        'type': AssessmentType.esame.value,
        'accertamento_number': 1,
        'score': score,
        'date': day,
        'entered_by': enteredBy,
        'notes': e['recupero'] == true ? 'Exam 147, recupero' : 'Exam 147',
        'created_at': t.toIso8601String(),
      });
    }
    return (add: add, skipped: skipped, module: module, date: date);
  }

  // Bulk import del 2026-06-06: ore di insegnamento 1/2/3BTC duplicano le ore
  // già contate dalle lezioni confermate a calendario (getConfirmedLessonHoursByCourse).
  // Escluse ovunque: non vanno né mostrate né sommate alla currency.
  static const _bulkImportDescriptions = {
    'Ore insegnamento 1BTC',
    'Ore insegnamento 2BTC',
    'Ore insegnamento 3BTC',
  };
  static bool isBulkImportArtifact(Map<String, dynamic> raw) =>
      raw['type'] == 'teaching' && _bulkImportDescriptions.contains(raw['description']);

  // Perdita currency proposta dal rilevamento automatico e non ancora validata
  // (pending) o scartata (rejected): non è uno stato di servizio, resta fuori
  // da storico e riepiloghi. L'admin la vede solo nelle "in attesa di validazione".
  static bool _isUnvalidatedLoss(Map<String, dynamic> raw) =>
      raw['type'] == 'currency_loss' && (raw['status'] ?? 'approved') != 'approved';

  // Instructor updates
  // ponytail: indici per istruttore rifatti solo quando cambia il file
  // (GhDbService ne sostituisce il contenuto a ogni scrittura o refresh).
  // Senza, il cruscotto Stati di servizio riconvertiva tutti gli aggiornamenti
  // e riscandiva tutte le lezioni 7 volte per istruttore: ~8 s a ogni apertura.
  static Object? _updSrc, _lesSrc;
  static var _updIdx = <String, List<InstructorUpdate>>{};
  static var _lesIdx = <String, Map<String, List<ConfirmedLesson>>>{};

  List<InstructorUpdate> getUpdatesForInstructor(String instructorId) {
    final src = _db.rawData('updates.json');
    if (!identical(src, _updSrc)) {
      final idx = <String, List<InstructorUpdate>>{};
      for (final raw in _db.updates) {
        if (isBulkImportArtifact(raw) || _isUnvalidatedLoss(raw)) continue;
        final u = InstructorUpdate.fromJson(raw);
        (idx[u.instructorId] ??= []).add(u);
      }
      for (final l in idx.values) {
        l.sort((a, b) => a.date.compareTo(b.date));
      }
      _updIdx = idx;
      _updSrc = src;
    }
    return List.of(_updIdx[instructorId] ?? const <InstructorUpdate>[]);
  }

  List<InstructorUpdate> getPendingUpdates() =>
      _db.updates.map(InstructorUpdate.fromJson).where((u) => u.isPending).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  /// Ore insegnamento da registrazioni manuali (updates.json), ultimi 365 gg.
  /// Conta solo update approvati (non pending).
  double getManualTeachingHoursRollingYear(String instructorId) {
    final cutoff = DateTime.now().subtract(const Duration(days: 365));
    return getUpdatesForInstructor(instructorId)
        .where((u) => u.isTeaching && u.isApproved && u.date.isAfter(cutoff))
        .fold(0.0, (s, u) => s + u.hours);
  }

  /// Ore di lezione validate dal direttore o confermate dall'istruttore
  /// (1h per lezione a calendario con confirmed=true), per corso,
  /// ultimi 365 giorni.
  Map<String, double> getConfirmedLessonHoursByCourse(String instructorId) {
    final cutoff = DateTime.now().subtract(const Duration(days: 365));
    final map = <String, double>{};
    getConfirmedLessonsByCourse(instructorId).forEach((courseId, lessons) {
      final n = lessons.where((l) => l.date.isAfter(cutoff)).length;
      if (n > 0) map[courseId] = n.toDouble();
    });
    return map;
  }

  /// Tutte le lezioni confermate (1h ciascuna) dell'istruttore, per corso,
  /// dalla più recente. Stessi criteri di [getConfirmedLessonHoursByCourse]
  /// ma senza limite di 365 giorni: la UI separa quelle dentro/fuori finestra.
  /// Sola lettura: è l'indice condiviso.
  Map<String, List<ConfirmedLesson>> getConfirmedLessonsByCourse(String instructorId) {
    final src = _db.rawData('schedules.json');
    if (!identical(src, _lesSrc)) {
      _lesIdx = _indexLessons();
      _lesSrc = src;
    }
    return _lesIdx[instructorId] ?? const <String, List<ConfirmedLesson>>{};
  }

  Map<String, Map<String, List<ConfirmedLesson>>> _indexLessons() {
    final idx = <String, Map<String, List<ConfirmedLesson>>>{};
    for (final raw in _db.schedules) {
      if (raw['confirmed'] != true) continue;
      if (((raw['time_slot'] as num?)?.toInt() ?? 0) <= 0) continue;
      final d = DateTime.tryParse(raw['date'] as String? ?? '');
      if (d == null) continue;
      final map = idx[raw['instructor_id'] as String? ?? ''] ??= {};
      (map[raw['course_id'] as String? ?? ''] ??= []).add((
        date: d,
        module: (raw['module_number'] as num?)?.toInt() ?? 0,
        code: raw['submodule_code'] as String? ?? '${raw['module_number'] ?? ''}',
        topic: raw['topic'] as String? ?? '',
        type: raw['type'] as String? ?? '',
      ));
    }
    for (final map in idx.values) {
      for (final l in map.values) {
        l.sort((a, b) => b.date.compareTo(a.date));
      }
    }
    return idx;
  }

  double getConfirmedLessonHoursRollingYear(String instructorId) =>
      getConfirmedLessonHoursByCourse(instructorId)
          .values
          .fold(0.0, (a, b) => a + b);

  /// Totale ai fini del mantenimento currency: lezioni confermate a
  /// calendario + registrazioni manuali.
  double getTeachingHoursRollingYear(String instructorId) =>
      getConfirmedLessonHoursRollingYear(instructorId) +
      getManualTeachingHoursRollingYear(instructorId);

  /// Giorno in cui le ore di lezione degli ultimi 365 giorni raggiungono
  /// [target] (null se non raggiunte): data di fine OJT.
  DateTime? dateTeachingHoursReached(String instructorId, double target) {
    final cutoff = DateTime.now().subtract(const Duration(days: 365));
    final items = <(DateTime, double)>[
      for (final ls in getConfirmedLessonsByCourse(instructorId).values)
        for (final l in ls)
          if (l.date.isAfter(cutoff)) (l.date, 1.0),
      for (final u in getUpdatesForInstructor(instructorId))
        if (u.isTeaching && u.isApproved && u.date.isAfter(cutoff)) (u.date, u.hours),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    var sum = 0.0;
    for (final (d, h) in items) {
      sum += h;
      if (sum >= target) return d;
    }
    return null;
  }

  /// Eventi (data, ore) che contano per la currency, senza finestra temporale:
  /// servono a ricostruire GO/NO GO a una data passata (currency_loss_service).
  /// Stessi criteri di [getTeachingHoursRollingYear] e
  /// [getProfessionalUpdateHoursLast2Years].
  ({List<(DateTime, double)> teach, List<(DateTime, double)> prof})
      currencyEvents(String instructorId) {
    final ups = getUpdatesForInstructor(instructorId).where((u) => u.isApproved);
    return (
      teach: [
        for (final ls in getConfirmedLessonsByCourse(instructorId).values)
          for (final l in ls) (l.date, 1.0),
        for (final u in ups)
          if (u.isTeaching) (u.date, u.hours),
      ],
      prof: [
        for (final u in ups)
          if (u.isProfessional) (u.date, u.hours),
      ],
    );
  }

  double getProfessionalUpdateHoursLast2Years(String instructorId) {
    final cutoff = DateTime.now().subtract(const Duration(days: 730));
    return getUpdatesForInstructor(instructorId)
        .where((u) => u.isProfessional && u.isApproved && u.date.isAfter(cutoff))
        .fold(0.0, (s, u) => s + u.hours);
  }

  /// GO/NOGO complessivo. Il DAA (aggiornamento normativa aeronautica)
  /// incide solo sul modulo 10: la scadenza NAM non deve rendere NOGO
  /// un istruttore per gli altri moduli.
  /// Presa visione dell'ultimo emendamento del MTOE: senza emendamenti è sempre ok.
  static bool mtoeAcked(AppUser u, Map<String, dynamic>? latest) =>
      latest == null || u.mtoeAcks.containsKey('${latest['n']}');

  /// [ack] false: solo ore e DAAA (la presa visione mancante non è perdita di currency).
  bool isGo(AppUser u, {DateTime? now, int? moduleNumber, bool ack = true}) {
    if (ack && !mtoeAcked(u, _refService.latestMtoeAmendment())) return false;
    final g = ojtGrace(u, now: now);
    final teachOk = getTeachingHoursRollingYear(u.id) >= 6 || g.teach;
    final profOk = getProfessionalUpdateHoursLast2Years(u.id) >= 35 || g.prof;
    if (moduleNumber != 10) return teachOk && profOk;
    final n = now ?? DateTime.now();
    final daaOk = u.daaExpiry == null || u.goOverride || u.daaExpiry!.isAfter(n);
    return teachOk && profOk && daaOk;
  }

  /// Deroga OJT (iniziale o ripristino), ancorata alla data dell'OJT e valida
  /// anche a OJT chiuso (a mano o a 6 h): GO per le 6 h annuali entro 1 anno e
  /// per le 35 h di aggiornamento entro 2 anni. Scaduta la finestra senza ore
  /// maturate l'istruttore è NO GO.
  /// Legacy senza `ojt_at`: OJT attivo = GO finché non maturano le 6 h; OJT già
  /// chiuso = ancora sull'ultimo evento 'ojt' registrato negli aggiornamenti.
  ({bool teach, bool prof}) ojtGrace(AppUser u, {DateTime? now}) =>
      ojtGraceFor(u, now ?? DateTime.now(), lastOjt: lastOjtDate(u.id));

  /// Data dell'ultimo evento OJT (inizio o fine) negli aggiornamenti.
  DateTime? lastOjtDate(String instructorId) {
    final ojt = getUpdatesForInstructor(instructorId).where((u) => u.type == 'ojt');
    return ojt.isEmpty ? null : ojt.last.date;
  }

  static ({bool teach, bool prof}) ojtGraceFor(AppUser u, DateTime n, {DateTime? lastOjt}) {
    final at = ojtAnchor(u, lastOjt);
    if (at == null) return (teach: u.goOverride, prof: u.goOverride);
    return (
      teach: n.isBefore(DateTime(at.year + 1, at.month, at.day)),
      prof: n.isBefore(DateTime(at.year + 2, at.month, at.day)),
    );
  }

  /// Data da cui decorre la deroga OJT (1 anno insegnamento, 2 aggiornamento).
  static DateTime? ojtAnchor(AppUser u, DateTime? lastOjt) =>
      u.ojtAt ?? (u.goOverride ? null : lastOjt);

  /// Id nuovo non presente in [updates]. Su web `microsecondsSinceEpoch` ha
  /// risoluzione al millisecondo: i loop bulk ("Aggiorna ore" su più istruttori)
  /// generavano lo stesso id per istruttori diversi.
  static String newUpdateId(List<Map<String, dynamic>> updates) {
    final ids = updates.map((u) => u['id']).toSet();
    var n = DateTime.now().microsecondsSinceEpoch;
    while (ids.contains(n.toRadixString(16))) {
      n++;
    }
    return n.toRadixString(16);
  }

  /// Indice della voce di [instructorId] con [id]. Il dato storico ha id
  /// duplicati tra istruttori diversi: l'id da solo non identifica la voce.
  static int updateIndex(
          List<Map<String, dynamic>> updates, String id, String instructorId) =>
      updates.indexWhere(
          (u) => u['id'] == id && u['instructor_id'] == instructorId);

  Future<InstructorUpdate> addUpdate({
    required String instructorId,
    required String type,
    required double hours,
    required String description,
    String? courseId,
    DateTime? date,
  }) async {
    final updates = _db.updates.toList();
    final now = DateTime.now();
    final id = newUpdateId(updates);
    final entry = {
      'id': id,
      'instructor_id': instructorId,
      'type': type,
      'course_id': courseId,
      'hours': hours,
      'date': (date ?? now).toIso8601String().split('T').first,
      'description': description,
      'created_at': now.toIso8601String(),
      'status': 'approved',
    };
    updates.add(entry);
    await _db.saveUpdates(updates);
    return InstructorUpdate.fromJson(entry);
  }

  Future<InstructorUpdate> addPendingUpdate({
    required String instructorId,
    required String type,
    required double hours,
    required String description,
    String? courseId,
    DateTime? date,
  }) async {
    final updates = _db.updates.toList();
    final now = DateTime.now();
    final id = newUpdateId(updates);
    final entry = {
      'id': id,
      'instructor_id': instructorId,
      'type': type,
      'course_id': courseId,
      'hours': hours,
      'date': (date ?? now).toIso8601String().split('T').first,
      'description': description,
      'created_at': now.toIso8601String(),
      'status': 'pending',
    };
    updates.add(entry);
    await _db.saveUpdates(updates);
    return InstructorUpdate.fromJson(entry);
  }

  Future<void> approveUpdate(String updateId, String instructorId) =>
      setUpdateStatus(updateId, instructorId, 'approved');

  /// `approved` | `pending` | `rejected`.
  Future<void> setUpdateStatus(
      String updateId, String instructorId, String status) async {
    final updates = _db.updates.toList();
    final idx = updateIndex(updates, updateId, instructorId);
    if (idx < 0) return;
    updates[idx] = {...updates[idx], 'status': status};
    await _db.saveUpdates(updates);
  }

  /// Correzione admin di una voce: tipo, ore, descrizione, data.
  /// `course_id` e stato di approvazione restano invariati.
  Future<void> editUpdate(
    String updateId,
    String instructorId, {
    required String type,
    required double hours,
    required String description,
    required DateTime date,
  }) async {
    final updates = _db.updates.toList();
    final idx = updateIndex(updates, updateId, instructorId);
    if (idx < 0) return;
    updates[idx] = {
      ...updates[idx],
      'type': type,
      'hours': hours,
      'description': description,
      'date': date.toIso8601String().split('T').first,
    };
    await _db.saveUpdates(updates);
  }

  /// Voto di graduatoria: media aritmetica delle medie pesate dei singoli
  /// moduli (non una media piatta su tutti gli accertamenti/esami del corso).
  /// Ogni modulo usa già accertamento×1 / esame×2 su ultimi tentativi passing
  /// ([AttendeeGradeSummary.weightedAverage]); moduli senza voti passing
  /// non entrano nella media.
  double getGraduationScore(String courseId, String attendeeId) {
    final moduleAvgs = getAttendeeSummary(courseId, attendeeId)
        .values
        .map((s) => s.weightedAverage)
        .where((avg) => avg > 0)
        .toList();
    if (moduleAvgs.isEmpty) return 0;
    return moduleAvgs.reduce((a, b) => a + b) / moduleAvgs.length;
  }

  List<({String attendeeId, double score, int rank})> getCourseRanking(
      String courseId, List<String> attendeeIds) {
    final scored = attendeeIds
        .map((id) => (id: id, score: getGraduationScore(courseId, id)))
        .toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return [
      for (var i = 0; i < scored.length; i++)
        (attendeeId: scored[i].id, score: scored[i].score, rank: i + 1),
    ];
  }

  Future<void> deleteUpdate(String updateId, String instructorId) async {
    final updates = _db.updates.toList();
    final idx = updateIndex(updates, updateId, instructorId);
    if (idx < 0) return;
    updates.removeAt(idx);
    await _db.saveUpdates(updates);
  }
}
