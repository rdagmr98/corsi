enum CourseStatus { planning, active, completed, archived }

extension CourseStatusExt on CourseStatus {
  String get value => switch (this) {
    CourseStatus.planning => 'planning',
    CourseStatus.active => 'active',
    CourseStatus.completed => 'completed',
    CourseStatus.archived => 'archived',
  };

  String get label => switch (this) {
    CourseStatus.planning => 'Pianificazione',
    CourseStatus.active => 'Attivo',
    CourseStatus.completed => 'Completato',
    CourseStatus.archived => 'Archiviato',
  };

  static CourseStatus fromString(String s) => switch (s) {
    'active' => CourseStatus.active,
    'completed' => CourseStatus.completed,
    'archived' => CourseStatus.archived,
    _ => CourseStatus.planning,
  };
}

class Course {
  final String id;
  final String courseTypeId;
  final String? extensionTypeId; // optional mil extension (e.g. 'b1mil' for a b1 course)
  final String? mamlCombinationId; // VFI combination id for maml courses
  final String title;
  /// DATA INIZIO CORSO (PS D6).
  final DateTime? startDate;
  /// DATA FINE CORSO (PIANIFICATA) (PS J6).
  final DateTime? endDate;
  final String status;
  final List<String> directorIds;
  final List<String> attendeeIds;
  final List<String> instructorIds;
  final List<String> excludedDates; // YYYY-MM-DD days excluded from auto-schedule
  /// Aula default 1–7 (teoria). Null → inferenza 3° BTC = 3.
  final int? defaultAula;
  /// DURATA sul PS (D7), in settimane. Null = cella vuota in export.
  final int? durationWeeks;
  /// EVENTUALE RITARDO (N. SETT.) sul PS (J7). Null = cella vuota.
  final int? delayWeeks;
  /// Scostamento lezioni (MTOE-QU-01 a), giorni, scritto da TM o direttore.
  /// Null = si usa [delayWeeks] x 7.
  final int? delayDays;
  /// Causa dello scostamento, a cura di TM o direttore.
  final String? delayNote;
  final String createdBy;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Course({
    required this.id,
    required this.courseTypeId,
    this.extensionTypeId,
    this.mamlCombinationId,
    required this.title,
    this.startDate,
    this.endDate,
    required this.status,
    this.directorIds = const [],
    this.attendeeIds = const [],
    this.instructorIds = const [],
    this.excludedDates = const [],
    this.defaultAula,
    this.durationWeeks,
    this.delayWeeks,
    this.delayDays,
    this.delayNote,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
  });

  CourseStatus get courseStatus => CourseStatusExt.fromString(status);
  bool get isActive => status == 'active';

  /// 3° BTC (es. "3° Corso BTC", "3BTC") — aula ufficiale 3.
  bool get is3Btc =>
      RegExp(r'3\s*[°º]?\s*.*\bBTC\b|\b3BTC\b', caseSensitive: false)
          .hasMatch(title);

  /// Aula effettiva del corso (campo o default 3 per 3° BTC).
  int? get resolvedDefaultAula {
    if (defaultAula != null && defaultAula! >= 1 && defaultAula! <= 7) {
      return defaultAula;
    }
    if (is3Btc) return 3;
    return null;
  }

  /// Testo DURATA come sul 66_PS (`86  SETTIMANE`, due spazi).
  static String formatDurationWeeks(int weeks) => '$weeks  SETTIMANE';

  /// Valori ufficiali header PS del 3° BTC (Desktop `66_PS … 2026.09.07.xlsx`).
  static final DateTime btc3Start = DateTime(2025, 3, 10);
  static final DateTime btc3PlannedEnd = DateTime(2027, 2, 28);
  static const int btc3DurationWeeks = 86;

  factory Course.fromJson(Map<String, dynamic> j) {
    final title = j['title'] as String;
    final rawAula = j['default_aula'];
    int? defAula;
    if (rawAula != null) {
      final n = rawAula is int ? rawAula : int.tryParse(rawAula.toString());
      if (n != null && n >= 1 && n <= 7) defAula = n;
    }
    int? parsePosInt(dynamic raw) {
      if (raw == null) return null;
      final n = raw is int ? raw : int.tryParse(raw.toString());
      if (n == null || n < 0) return null;
      return n;
    }
    return Course(
      id: j['id'] as String,
      courseTypeId: j['course_type_id'] as String,
      extensionTypeId: j['extension_type_id'] as String?,
      mamlCombinationId: j['maml_combination_id'] as String?,
      title: title,
      startDate: j['start_date'] != null
          ? DateTime.tryParse(j['start_date'] as String)
          : null,
      endDate: j['end_date'] != null
          ? DateTime.tryParse(j['end_date'] as String)
          : null,
      status: j['status'] as String? ?? 'planning',
      directorIds: List<String>.from(j['director_ids'] as List? ?? []),
      attendeeIds: List<String>.from(j['attendee_ids'] as List? ?? []),
      instructorIds: List<String>.from(j['instructor_ids'] as List? ?? []),
      excludedDates: List<String>.from(j['excluded_dates'] as List? ?? []),
      defaultAula: defAula,
      durationWeeks: parsePosInt(j['duration_weeks']),
      delayWeeks: parsePosInt(j['delay_weeks']),
      delayDays: parsePosInt(j['delay_days']),
      delayNote: j['delay_note'] as String?,
      createdBy: j['created_by'] as String? ?? '',
      createdAt: DateTime.parse(
        j['created_at'] as String? ?? DateTime.now().toIso8601String(),
      ),
      updatedAt: DateTime.parse(
        j['updated_at'] as String? ?? DateTime.now().toIso8601String(),
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'course_type_id': courseTypeId,
    if (extensionTypeId != null) 'extension_type_id': extensionTypeId,
    if (mamlCombinationId != null) 'maml_combination_id': mamlCombinationId,
    'title': title,
    'start_date': startDate?.toIso8601String().split('T').first,
    'end_date': endDate?.toIso8601String().split('T').first,
    'status': status,
    'director_ids': directorIds,
    'attendee_ids': attendeeIds,
    'instructor_ids': instructorIds,
    'excluded_dates': excludedDates,
    if (defaultAula != null) 'default_aula': defaultAula,
    // Sempre presenti così il clear in UI sovrascrive il merge updateCourse.
    'duration_weeks': durationWeeks,
    'delay_weeks': delayWeeks,
    'delay_days': delayDays,
    'delay_note': delayNote,
    'created_by': createdBy,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  Course copyWith({
    String? courseTypeId,
    Object? extensionTypeId = _s,
    Object? mamlCombinationId = _s,
    String? title,
    Object? startDate = _s,
    Object? endDate = _s,
    String? status,
    List<String>? directorIds,
    List<String>? attendeeIds,
    List<String>? instructorIds,
    List<String>? excludedDates,
    Object? defaultAula = _s,
    Object? durationWeeks = _s,
    Object? delayWeeks = _s,
    Object? delayDays = _s,
    Object? delayNote = _s,
  }) => Course(
    id: id,
    courseTypeId: courseTypeId ?? this.courseTypeId,
    extensionTypeId: identical(extensionTypeId, _s) ? this.extensionTypeId : extensionTypeId as String?,
    mamlCombinationId: identical(mamlCombinationId, _s) ? this.mamlCombinationId : mamlCombinationId as String?,
    title: title ?? this.title,
    startDate: identical(startDate, _s) ? this.startDate : startDate as DateTime?,
    endDate: identical(endDate, _s) ? this.endDate : endDate as DateTime?,
    status: status ?? this.status,
    directorIds: directorIds ?? this.directorIds,
    attendeeIds: attendeeIds ?? this.attendeeIds,
    instructorIds: instructorIds ?? this.instructorIds,
    excludedDates: excludedDates ?? this.excludedDates,
    defaultAula: identical(defaultAula, _s) ? this.defaultAula : defaultAula as int?,
    durationWeeks: identical(durationWeeks, _s) ? this.durationWeeks : durationWeeks as int?,
    delayWeeks: identical(delayWeeks, _s) ? this.delayWeeks : delayWeeks as int?,
    delayDays: identical(delayDays, _s) ? this.delayDays : delayDays as int?,
    delayNote: identical(delayNote, _s) ? this.delayNote : delayNote as String?,
    createdBy: createdBy,
    createdAt: createdAt,
    updatedAt: DateTime.now(),
  );

  static const Object _s = Object();
}
