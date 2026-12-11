enum LessonType { teoria, pratica }

extension LessonTypeExt on LessonType {
  String get value => this == LessonType.teoria ? 'teoria' : 'pratica';
  String get label => this == LessonType.teoria ? 'Teoria' : 'Pratica';

  static LessonType fromString(String s) =>
      s == 'pratica' ? LessonType.pratica : LessonType.teoria;
}

class ScheduledLesson {
  final String id;
  final String courseId;
  final int moduleNumber;
  final String submoduleCode;
  final String topic;
  final String type;
  final DateTime date;
  final int timeSlot;
  final String? instructorId;
  /// Secondo istruttore (pratica con >15 frequentatori).
  final String? instructorId2;
  final bool confirmed;
  // int for base tasks (1-112), String for MIL tasks ("1 m"-"25 m"), null if not set
  final dynamic taskId;
  /// Aula 1–7 (teoria). Null = usa [Course.defaultAula] / default corso.
  final int? aula;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ScheduledLesson({
    required this.id,
    required this.courseId,
    required this.moduleNumber,
    required this.submoduleCode,
    required this.topic,
    required this.type,
    required this.date,
    required this.timeSlot,
    this.instructorId,
    this.instructorId2,
    this.confirmed = false,
    this.taskId,
    this.aula,
    required this.createdAt,
    required this.updatedAt,
  });

  LessonType get lessonType => LessonTypeExt.fromString(type);
  bool get isTheory => type != 'pratica';

  factory ScheduledLesson.fromJson(Map<String, dynamic> j) => ScheduledLesson(
    id: j['id'] as String,
    courseId: j['course_id'] as String,
    moduleNumber: j['module_number'] as int,
    submoduleCode: j['submodule_code'] as String? ?? '',
    topic: j['topic'] as String? ?? '',
    type: j['type'] as String? ?? 'teoria',
    date: DateTime.parse(j['date'] as String),
    timeSlot: j['time_slot'] as int? ?? 1,
    instructorId: j['instructor_id'] as String?,
    instructorId2: j['instructor_id_2'] as String?,
    confirmed: j['confirmed'] as bool? ?? false,
    taskId: j['task_id'],
    aula: _parseAula(j['aula']),
    createdAt: DateTime.parse(
      j['created_at'] as String? ?? DateTime.now().toIso8601String(),
    ),
    updatedAt: DateTime.parse(
      j['updated_at'] as String? ?? DateTime.now().toIso8601String(),
    ),
  );

  static int? _parseAula(dynamic v) {
    if (v == null) return null;
    final n = v is int ? v : int.tryParse(v.toString());
    if (n == null || n < 1 || n > 7) return null;
    return n;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'course_id': courseId,
    'module_number': moduleNumber,
    'submodule_code': submoduleCode,
    'topic': topic,
    'type': type,
    'date': date.toIso8601String().split('T').first,
    'time_slot': timeSlot,
    'instructor_id': instructorId,
    'instructor_id_2': instructorId2,
    'confirmed': confirmed,
    if (taskId != null) 'task_id': taskId,
    if (aula != null) 'aula': aula,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  ScheduledLesson copyWith({
    int? moduleNumber,
    String? submoduleCode,
    String? topic,
    String? type,
    DateTime? date,
    int? timeSlot,
    Object? instructorId = _s,
    Object? instructorId2 = _s,
    bool? confirmed,
    Object? taskId = _s,
    Object? aula = _s,
  }) => ScheduledLesson(
    id: id,
    courseId: courseId,
    moduleNumber: moduleNumber ?? this.moduleNumber,
    submoduleCode: submoduleCode ?? this.submoduleCode,
    topic: topic ?? this.topic,
    type: type ?? this.type,
    date: date ?? this.date,
    timeSlot: timeSlot ?? this.timeSlot,
    instructorId: identical(instructorId, _s) ? this.instructorId : instructorId as String?,
    instructorId2: identical(instructorId2, _s) ? this.instructorId2 : instructorId2 as String?,
    confirmed: confirmed ?? this.confirmed,
    taskId: identical(taskId, _s) ? this.taskId : taskId,
    aula: identical(aula, _s) ? this.aula : aula as int?,
    createdAt: createdAt,
    updatedAt: DateTime.now(),
  );

  static const Object _s = Object();
}

/// Nota del direttore su uno slot, oppure verifica pianificata (esame,
/// accertamento o loro recupero) se [assessment] è valorizzato. Le verifiche
/// stanno qui e non tra le lezioni perché non sono ore di lezione (niente
/// presenze, monte ore, currency), ma come le note compaiono già nelle home,
/// nell'Excel PS, nel PDF settimanale, nell'archivio e nel backup.
class SlotNote {
  final String id;
  final String courseId;
  final DateTime date;
  /// 0 = riga recuperi del planner.
  final int timeSlot;
  final String text;
  /// 'esame' | 'accertamento'; null = nota semplice.
  final String? assessment;
  final int moduleNumber;
  /// Numero dell'accertamento distinto (esame = 1).
  final int number;
  /// 1 = prima prova, k = (k-1)° recupero dopo un'insufficienza.
  final int attempt;
  /// Chi la sostiene; vuoto = tutti i frequentatori del corso.
  final List<String> attendeeIds;

  const SlotNote({
    required this.id,
    required this.courseId,
    required this.date,
    required this.timeSlot,
    required this.text,
    this.assessment,
    this.moduleNumber = 0,
    this.number = 1,
    this.attempt = 1,
    this.attendeeIds = const [],
  });

  bool get isAssessment => assessment != null;

  /// Chiave che lega la verifica ai voti registrati (vedi `gradeSessions`).
  String get assessmentKey => assessmentSessionKey(
      date, moduleNumber, assessment ?? '', number, attempt);

  /// La verifica riguarda [attendeeId]? Le note semplici riguardano tutti.
  bool involves(String attendeeId) =>
      attendeeIds.isEmpty || attendeeIds.contains(attendeeId);

  factory SlotNote.fromJson(Map<String, dynamic> j) => SlotNote(
    id: j['id'] as String,
    courseId: j['course_id'] as String,
    date: DateTime.parse(j['date'] as String),
    timeSlot: j['time_slot'] as int,
    text: j['text'] as String,
    assessment: j['assessment'] as String?,
    moduleNumber: j['module_number'] as int? ?? 0,
    number: j['accertamento_number'] as int? ?? 1,
    attempt: j['attempt'] as int? ?? 1,
    attendeeIds: List<String>.from(j['attendee_ids'] as List? ?? const []),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'course_id': courseId,
    'date': date.toIso8601String().split('T').first,
    'time_slot': timeSlot,
    'text': text,
    if (assessment != null) ...{
      'assessment': assessment,
      'module_number': moduleNumber,
      'accertamento_number': number,
      'attempt': attempt,
      'attendee_ids': attendeeIds,
    },
  };
}

/// Chiave di una sessione di verifica: stesso giorno, modulo, tipo, numero e
/// tentativo. Unisce verifiche pianificate e voti registrati.
String assessmentSessionKey(
        DateTime date, int module, String type, int number, int attempt) =>
    '${date.toIso8601String().split('T').first}|$module|$type|$number|$attempt';

/// Etichetta di una verifica. [short] per le celle strette del planner.
/// Il numero dell'accertamento si mostra solo se il modulo ne ha più d'uno.
String assessmentLabel(String type, int number, int attempt, String moduleCode,
    {bool showNumber = false, bool short = false}) {
  final what = type == 'esame'
      ? (short ? 'Es.' : 'Esame')
      : '${short ? 'Acc.' : 'Accertamento'}${showNumber ? ' $number' : ''}';
  final retake = attempt <= 1
      ? ''
      : short
          ? ' R${attempt - 1}'
          : ' · ${attempt - 1}° recupero';
  return '$what M$moduleCode$retake';
}

class AttendanceRecord {
  final String id;
  final String scheduleId;
  final String courseId;
  final String attendeeId;
  final bool present;
  final String? justification;
  final int? recoveredModule;
  // sottomodulo (es. "6.6") e tipo ("teoria"/"pratica") dell'ora recuperata
  final String? recoveredSubmodule;
  final String? recoveredType;
  final String? confirmedBy;
  final DateTime? confirmedAt;
  /// Solo recuperi: false = programmato ma non ancora validato dal direttore
  /// (non entra nelle statistiche). Assente nei dati storici = validato.
  final bool validated;

  const AttendanceRecord({
    required this.id,
    required this.scheduleId,
    required this.courseId,
    required this.attendeeId,
    required this.present,
    this.justification,
    this.recoveredModule,
    this.recoveredSubmodule,
    this.recoveredType,
    this.confirmedBy,
    this.confirmedAt,
    this.validated = true,
  });

  /// Per i record di recupero (justification == 'recupero'), la vera data
  /// in cui il recupero è stato svolto — incorporata nello schedule_id
  /// sintetico ('recovery:courseId8:attendeeId8:YYYY-MM-DD:mN[:tipo]'),
  /// DIVERSA da confirmedAt che è solo il timestamp di inserimento dati.
  DateTime? get recoveryDate {
    if (justification != 'recupero') return null;
    final parts = scheduleId.split(':');
    if (parts.length < 4) return null;
    return DateTime.tryParse(parts[3]);
  }

  factory AttendanceRecord.fromJson(Map<String, dynamic> j) => AttendanceRecord(
    id: j['id'] as String,
    scheduleId: j['schedule_id'] as String,
    courseId: j['course_id'] as String,
    attendeeId: j['attendee_id'] as String,
    present: j['present'] as bool? ?? false,
    justification: j['justification'] as String?,
    recoveredModule: j['recovered_module'] as int?,
    recoveredSubmodule: j['recovered_submodule'] as String?,
    recoveredType: j['recovered_type'] as String?,
    confirmedBy: j['confirmed_by'] as String?,
    confirmedAt: j['confirmed_at'] != null
        ? DateTime.tryParse(j['confirmed_at'] as String)
        : null,
    validated: j['validated'] as bool? ?? true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'schedule_id': scheduleId,
    'course_id': courseId,
    'attendee_id': attendeeId,
    'present': present,
    'justification': justification,
    'recovered_module': recoveredModule,
    if (recoveredSubmodule != null) 'recovered_submodule': recoveredSubmodule,
    if (recoveredType != null) 'recovered_type': recoveredType,
    'confirmed_by': confirmedBy,
    'confirmed_at': confirmedAt?.toIso8601String(),
    if (!validated) 'validated': false,
  };
}
