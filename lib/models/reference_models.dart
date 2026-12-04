import '../services/conferimento.dart';

class PracticalTask {
  final int id;
  // Numero del task come riportato nel programma addestrativo ufficiale (riparte da 1
  // per ogni tipo corso). `id` invece resta univoco su tutto reference.json ed è usato
  // internamente per i lookup (schedules, taskName) — non toccarlo per allineare al PDF.
  final int programTaskId;
  final String name;
  final double plannedHours;

  const PracticalTask({required this.id, int? programTaskId, this.name = '', required this.plannedHours})
      : programTaskId = programTaskId ?? id;

  factory PracticalTask.fromJson(Map<String, dynamic> j) => PracticalTask(
    id: (j['id'] as num).toInt(),
    programTaskId: (j['programTaskId'] as num?)?.toInt(),
    name: j['name'] as String? ?? '',
    plannedHours: (j['plannedHours'] as num?)?.toDouble() ?? 0,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'programTaskId': programTaskId,
    if (name.isNotEmpty) 'name': name,
    'plannedHours': plannedHours,
  };
}

class SubmoduleInfo {
  final String code;
  final String name;
  final int theoryHours;
  final int practicalHours;
  final int? level;
  final List<String> topics;
  final List<PracticalTask> practicalTasks;
  // Numero del modulo che deve essere completamente schedulato prima di questo.
  // Usato per l'ordinamento "per differenza" (es. 11A dipende da 12, 11B da 11).
  final int? perDifferenzaOf;

  const SubmoduleInfo({
    required this.code,
    required this.name,
    required this.theoryHours,
    required this.practicalHours,
    this.level,
    this.topics = const [],
    this.practicalTasks = const [],
    this.perDifferenzaOf,
  });

  factory SubmoduleInfo.fromJson(Map<String, dynamic> j) => SubmoduleInfo(
    code: j['code'] as String,
    name: j['name'] as String,
    theoryHours: j['theoryHours'] as int? ?? 0,
    practicalHours: j['practicalHours'] as int? ?? 0,
    level: j['level'] as int?,
    topics: List<String>.from(j['topics'] as List? ?? []),
    practicalTasks: (j['practicalTasks'] as List? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(PracticalTask.fromJson)
        .toList(),
    perDifferenzaOf: j['perDifferenzaOf'] as int?,
  );

  Map<String, dynamic> toJson() => {
    'code': code,
    'name': name,
    'theoryHours': theoryHours,
    'practicalHours': practicalHours,
    if (level != null) 'level': level,
    if (topics.isNotEmpty) 'topics': topics,
    if (practicalTasks.isNotEmpty)
      'practicalTasks': practicalTasks.map((t) => t.toJson()).toList(),
    if (perDifferenzaOf != null) 'perDifferenzaOf': perDifferenzaOf,
  };
}

class ModuleInfo {
  final int number;
  // Etichetta da mostrare al posto del numero (es. '11A' per il modulo 11,
  // '11B' per il modulo 18). Se assente si mostra il numero.
  final String? label;
  final String name;
  final int theoryHours;
  final int practicalHours;
  final int examQuestions;
  final int examMinutes;
  // Numero di accertamenti distinti richiesti per il modulo prima dell'esame
  // finale (es. 2 = 1° e 2° accertamento, ciascuno recuperabile fino a
  // AssessmentType.accertamento.maxAttempts volte). Da file 'voti graduatoria'.
  final int assessmentCount;
  final List<SubmoduleInfo> submodules;

  const ModuleInfo({
    required this.number,
    this.label,
    required this.name,
    required this.theoryHours,
    required this.practicalHours,
    this.examQuestions = 0,
    this.examMinutes = 0,
    this.assessmentCount = 1,
    this.submodules = const [],
  });

  int get totalHours => theoryHours + practicalHours;

  String get displayCode => label ?? '$number';

  factory ModuleInfo.fromJson(Map<String, dynamic> j) => ModuleInfo(
    number: j['number'] as int,
    label: j['label'] as String?,
    name: j['name'] as String,
    theoryHours: j['theoryHours'] as int? ?? 0,
    practicalHours: j['practicalHours'] as int? ?? 0,
    examQuestions: j['examQuestions'] as int? ?? 0,
    examMinutes: j['examMinutes'] as int? ?? 0,
    assessmentCount: j['assessmentCount'] as int? ?? 1,
    submodules: (j['submodules'] as List? ?? [])
        .map((s) => SubmoduleInfo.fromJson(s as Map<String, dynamic>))
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    'number': number,
    if (label != null) 'label': label,
    'name': name,
    'theoryHours': theoryHours,
    'practicalHours': practicalHours,
    'examQuestions': examQuestions,
    'examMinutes': examMinutes,
    'assessmentCount': assessmentCount,
    'submodules': submodules.map((s) => s.toJson()).toList(),
  };
}

class TimeSlot {
  final int slot;
  final String start;
  final String end;

  const TimeSlot({required this.slot, required this.start, required this.end});

  factory TimeSlot.fromJson(Map<String, dynamic> j) => TimeSlot(
    slot: j['slot'] as int,
    start: j['start'] as String,
    end: j['end'] as String,
  );

  Map<String, dynamic> toJson() => {'slot': slot, 'start': start, 'end': end};
}

class ScheduleTemplate {
  final List<TimeSlot> mondayThursday;
  final List<TimeSlot> friday;
  final int hoursPerWeek;

  const ScheduleTemplate({
    required this.mondayThursday,
    required this.friday,
    required this.hoursPerWeek,
  });

  factory ScheduleTemplate.fromJson(Map<String, dynamic> j) => ScheduleTemplate(
    mondayThursday: (j['mondayThursday'] as List? ?? [])
        .map((s) => TimeSlot.fromJson(s as Map<String, dynamic>))
        .toList(),
    friday: (j['friday'] as List? ?? [])
        .map((s) => TimeSlot.fromJson(s as Map<String, dynamic>))
        .toList(),
    hoursPerWeek: j['hoursPerWeek'] as int? ?? 27,
  );

  List<TimeSlot> slotsForWeekday(int weekday) =>
      weekday == DateTime.friday ? friday : mondayThursday;

  Map<String, dynamic> toJson() => {
    'mondayThursday': mondayThursday.map((s) => s.toJson()).toList(),
    'friday': friday.map((s) => s.toJson()).toList(),
    'hoursPerWeek': hoursPerWeek,
  };
}

class VfiModuleHours {
  final int moduleNumber;
  final int theoryHours;
  final int practicalHours;

  const VfiModuleHours({
    required this.moduleNumber,
    required this.theoryHours,
    required this.practicalHours,
  });

  factory VfiModuleHours.fromJson(Map<String, dynamic> j) => VfiModuleHours(
    moduleNumber: j['number'] as int,
    theoryHours: j['theoryHours'] as int? ?? 0,
    practicalHours: j['practicalHours'] as int? ?? 0,
  );

  Map<String, dynamic> toJson() => {
    'number': moduleNumber,
    'theoryHours': theoryHours,
    if (practicalHours > 0) 'practicalHours': practicalHours,
  };
}

class VfiCombination {
  final String id;
  final String inputLicense;
  final String outputLicense;
  final int weeks;
  final List<VfiModuleHours> moduleHours;

  const VfiCombination({
    required this.id,
    required this.inputLicense,
    required this.outputLicense,
    required this.weeks,
    required this.moduleHours,
  });

  String get label => '$inputLicense → $outputLicense';

  factory VfiCombination.fromJson(Map<String, dynamic> j) => VfiCombination(
    id: j['id'] as String,
    inputLicense: j['inputLicense'] as String,
    outputLicense: j['outputLicense'] as String,
    weeks: j['weeks'] as int? ?? 12,
    moduleHours: (j['moduleHours'] as List? ?? [])
        .map((m) => VfiModuleHours.fromJson(m as Map<String, dynamic>))
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'inputLicense': inputLicense,
    'outputLicense': outputLicense,
    'weeks': weeks,
    'moduleHours': moduleHours.map((m) => m.toJson()).toList(),
  };
}

class CourseTypeInfo {
  final String id;
  final String code;
  final String name;
  final String category;
  final int maxAttendees;
  final ScheduleTemplate schedule;
  final List<ModuleInfo> modules;
  final List<VfiCombination> vfiCombinations;

  const CourseTypeInfo({
    required this.id,
    required this.code,
    required this.name,
    required this.category,
    required this.maxAttendees,
    required this.schedule,
    required this.modules,
    this.vfiCombinations = const [],
  });

  int get totalTheoryHours =>
      modules.fold(0, (s, m) => s + m.theoryHours);
  int get totalPracticalHours =>
      modules.fold(0, (s, m) => s + m.practicalHours);
  int get totalHours => totalTheoryHours + totalPracticalHours;
  int get estimatedWeeks => (totalHours / schedule.hoursPerWeek).ceil();

  factory CourseTypeInfo.fromJson(Map<String, dynamic> j) => CourseTypeInfo(
    id: j['id'] as String,
    code: j['code'] as String,
    name: j['name'] as String,
    category: j['category'] as String,
    maxAttendees: j['maxAttendees'] as int? ?? 28,
    schedule: ScheduleTemplate.fromJson(j['schedule'] as Map<String, dynamic>),
    modules: (j['modules'] as List? ?? [])
        .map((m) => ModuleInfo.fromJson(m as Map<String, dynamic>))
        .toList(),
    vfiCombinations: (j['vfiCombinations'] as List? ?? [])
        .map((c) => VfiCombination.fromJson(c as Map<String, dynamic>))
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'code': code,
    'name': name,
    'category': category,
    'maxAttendees': maxAttendees,
    'schedule': schedule.toJson(),
    'modules': modules.map((m) => m.toJson()).toList(),
    if (vfiCombinations.isNotEmpty)
      'vfiCombinations': vfiCombinations.map((c) => c.toJson()).toList(),
  };
}

class GradingRules {
  final int scale;
  final double passThreshold;
  final double passScore;
  final int assessmentWeight;
  final int examWeight;

  const GradingRules({
    required this.scale,
    required this.passThreshold,
    required this.passScore,
    required this.assessmentWeight,
    required this.examWeight,
  });

  factory GradingRules.fromJson(Map<String, dynamic> j) => GradingRules(
    scale: j['scale'] as int? ?? 30,
    passThreshold: (j['passThreshold'] as num?)?.toDouble() ?? 0.75,
    passScore: (j['passScore'] as num?)?.toDouble() ?? 22.5,
    assessmentWeight: j['assessmentWeight'] as int? ?? 1,
    examWeight: j['examWeight'] as int? ?? 2,
  );
}

// Qualifica istruttore secondo l'Annesso MTOE 3.6 (regole AMC).
class AmcQualification {
  final String id;
  final String label;
  final String group;

  const AmcQualification({
    required this.id,
    required this.label,
    required this.group,
  });

  factory AmcQualification.fromJson(Map<String, dynamic> j) => AmcQualification(
    id: j['id'] as String,
    label: j['label'] as String,
    group: j['group'] as String? ?? '',
  );
}

class InstructorCurrencyRules {
  final int teachingHoursPerYear;
  final int professionalUpdateHoursPer2Years;

  const InstructorCurrencyRules({
    required this.teachingHoursPerYear,
    required this.professionalUpdateHoursPer2Years,
  });

  factory InstructorCurrencyRules.fromJson(Map<String, dynamic> j) =>
      InstructorCurrencyRules(
        teachingHoursPerYear: j['teachingHoursPerYear'] as int? ?? 6,
        professionalUpdateHoursPer2Years:
            j['professionalUpdateHoursPer2Years'] as int? ?? 35,
      );
}

/// Sottomoduli di [modules] con un file in [files] (nome = codice + `.pdf`),
/// raggruppati per modulo, più i file che non corrispondono a nessun codice.
(List<(ModuleInfo, List<SubmoduleInfo>)>, List<String>) groupMaterial(
  List<ModuleInfo> modules,
  List<String> files,
) {
  final codes = {
    for (final f in files)
      if (f.toLowerCase().endsWith('.pdf')) f.substring(0, f.length - 4),
  };
  final found = <(ModuleInfo, List<SubmoduleInfo>)>[];
  for (final m in modules) {
    final subs = m.submodules.where((s) => codes.contains(s.code)).toList();
    if (subs.isNotEmpty) found.add((m, subs));
  }
  final seen = {
    for (final (_, subs) in found)
      for (final s in subs) s.code,
  };
  return (
    found,
    [
      for (final c in codes)
        if (!seen.contains(c)) c,
    ]..sort(),
  );
}

/// Un PDF del materiale: corso, codice del file e livello del sottomodulo in
/// quel corso (null per i file che non sono sottomoduli).
typedef MaterialPdf = ({CourseTypeInfo type, String code, int? level});

/// Materiale di più corsi per modulo e sottomodulo: per ogni sottomodulo i
/// corsi che ne hanno il PDF, ciascuno col suo livello. I moduli dei diversi
/// corsi si uniscono per [ModuleInfo.displayCode]; i file che non sono
/// sottomoduli del loro corso vanno nel secondo elenco.
(List<(ModuleInfo, List<(SubmoduleInfo, List<MaterialPdf>)>)>, List<MaterialPdf>)
    groupMaterialByModule(List<(CourseTypeInfo, List<String>)> dirs) {
  final mods =
      <String, (ModuleInfo, Map<String, (SubmoduleInfo, List<MaterialPdf>)>)>{};
  final other = <MaterialPdf>[];
  for (final (t, files) in dirs) {
    final (found, rest) = groupMaterial(t.modules, files);
    for (final (m, subs) in found) {
      final e = mods.putIfAbsent(m.displayCode, () => (m, {}));
      for (final s in subs) {
        e.$2
            .putIfAbsent(s.code, () => (s, []))
            .$2
            .add((type: t, code: s.code, level: s.level));
      }
    }
    other.addAll([for (final c in rest) (type: t, code: c, level: null)]);
  }
  return (
    [
      for (final (m, subs) in mods.values)
        (
          m,
          subs.values.toList()
            ..sort((a, b) => Conferimento.compareCode(a.$1.code, b.$1.code)),
        ),
    ]..sort((a, b) =>
        Conferimento.compareCode(a.$1.displayCode, b.$1.displayCode)),
    other,
  );
}
