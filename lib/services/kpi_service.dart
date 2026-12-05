import 'package:intl/intl.dart';

import '../models/course_models.dart';
import '../models/grade_models.dart';
import '../models/reference_models.dart';
import '../models/user_models.dart';
import 'course_service.dart';
import 'grade_service.dart';
import 'questionnaire_service.dart';
import 'reference_service.dart';
import 'schedule_service.dart';
import 'user_service.dart';

String itNum(double v, int dec) => v.toStringAsFixed(dec).replaceAll('.', ',');

/// Fasce MTOE-QU-01, allineate tra Corsi SMAM, Exam 147 e MTOE/IETP.
enum KpiBand {
  nonAccettabile('Non accettabile'),
  buono('Buono'),
  ottimo('Ottimo');

  const KpiBand(this.label);
  final String label;
}

/// I quattro indicatori del MTOE 3.3: titolo, soglie scritte e fascia.
enum KpiIndicator {
  a('Scostamento tra date programmate e svolte delle lezioni, per corso (giorni)',
      'oltre 20', 'da 11 a 20', 'da 0 a 10'),
  b('Qualità percepita: media degli indici dei questionari (indice = totale / 35)',
      'fino a 1,80', 'da 1,81 a 2,50', 'oltre 2,50'),
  c('Media dei voti di accertamenti ed esami di modulo, in trentesimi',
      'sotto 22', 'da 22 a 26,99', 'da 27 a 30'),
  d('Insufficienze per esame di modulo (%)', 'oltre 50', 'da 30 a 50', 'sotto 30');

  const KpiIndicator(this.title, this.na, this.buono, this.ottimo);
  final String title, na, buono, ottimo;

  String threshold(KpiBand b) => switch (b) {
        KpiBand.nonAccettabile => na,
        KpiBand.buono => buono,
        KpiBand.ottimo => ottimo,
      };

  /// Valori arrotondati come vengono scritti (2 decimali, % a 1 decimale).
  KpiBand? band(num? v) {
    if (v == null) return null;
    switch (this) {
      case a:
        return v > 20 ? KpiBand.nonAccettabile : (v >= 11 ? KpiBand.buono : KpiBand.ottimo);
      case b:
        final r = (v * 100).round() / 100;
        return r <= 1.80 ? KpiBand.nonAccettabile : (r <= 2.50 ? KpiBand.buono : KpiBand.ottimo);
      case c:
        final r = (v * 100).round() / 100;
        return r < 22 ? KpiBand.nonAccettabile : (r < 27 ? KpiBand.buono : KpiBand.ottimo);
      case d:
        final r = (v * 10).round() / 10;
        return r > 50 ? KpiBand.nonAccettabile : (r >= 30 ? KpiBand.buono : KpiBand.ottimo);
    }
  }
}

double? _mean(Iterable<double> v) => v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;

/// Indicatori di un modulo nel periodo.
class KpiModule {
  final ModuleInfo info;
  final List<QResponse> responses;
  final List<double> scores;
  final int exams;
  final int fails;

  const KpiModule(this.info, this.responses, this.scores, this.exams, this.fails);

  String get code => 'M${info.displayCode}';
  double? get iq => iqOf(responses);
  double? get avg => _mean(scores);
  double? get failPct => exams == 0 ? null : fails * 100 / exams;
}

/// Indicatori di un corso: moduli con almeno un dato nel periodo.
class KpiCourse {
  final Course course;
  final int? delayDays;
  final List<KpiModule> modules;

  KpiCourse(this.course, this.delayDays, this.modules);

  late final List<QResponse> responses = [for (final m in modules) ...m.responses];
  late final List<double> scores = [for (final m in modules) ...m.scores];
  double? get iq => iqOf(responses);
  double? get avg => _mean(scores);
  int get exams => modules.fold(0, (s, m) => s + m.exams);
  int get fails => modules.fold(0, (s, m) => s + m.fails);
  double? get failPct => exams == 0 ? null : fails * 100 / exams;

  /// Modulo con la % di insufficienze più alta: è quello che apre un'azione (d).
  KpiModule? get worst {
    KpiModule? w;
    for (final m in modules.where((m) => m.exams > 0)) {
      if (w == null || m.failPct! > w.failPct!) w = m;
    }
    return w;
  }
}

/// Analisi di uno o più corsi nel periodo (pagina KPI e MTOE-QU-01).
class KpiAnalysis {
  final List<KpiCourse> courses;
  KpiAnalysis(this.courses);

  late final List<QResponse> responses = [for (final c in courses) ...c.responses];
  late final List<double> scores = [for (final c in courses) ...c.scores];
  double? get iq => iqOf(responses);
  double? get avg => _mean(scores);
  int get exams => courses.fold(0, (s, c) => s + c.exams);
  int get fails => courses.fold(0, (s, c) => s + c.fails);
  double? get failPct => exams == 0 ? null : fails * 100 / exams;

  /// Corso con lo scostamento maggiore (a).
  KpiCourse? get maxDelay {
    KpiCourse? w;
    for (final c in courses.where((c) => c.delayDays != null)) {
      if (w == null || c.delayDays! > w.delayDays!) w = c;
    }
    return w;
  }

  /// Modulo peggiore per insufficienze tra tutti i corsi (d).
  (KpiCourse, KpiModule)? get worst {
    (KpiCourse, KpiModule)? w;
    for (final c in courses) {
      final m = c.worst;
      if (m != null && (w == null || m.failPct! > w.$2.failPct!)) w = (c, m);
    }
    return w;
  }

  /// Modulo con l'indice di qualità più basso (b).
  (KpiCourse, KpiModule)? get lowestIq {
    (KpiCourse, KpiModule)? w;
    for (final c in courses) {
      for (final m in c.modules.where((m) => m.responses.isNotEmpty)) {
        if (w == null || m.iq! < w.$2.iq!) w = (c, m);
      }
    }
    return w;
  }

  /// Esito di un indicatore come si scrive sul MTOE-QU-01 e nella pagina
  /// Analisi: valore per il grafico, testo, nota, fascia.
  ({double? v, String text, String note, KpiBand? band}) result(KpiIndicator k) {
    final many = courses.length > 1;
    String where(KpiCourse c, KpiModule m) => '${m.code}${many ? ' ${c.course.title}' : ''}';
    const nr = 'Non rilevato';
    switch (k) {
      case KpiIndicator.a:
        final w = maxDelay;
        if (w == null) return (v: null, text: nr, note: 'nessun dato di scostamento', band: null);
        return (
          v: w.delayDays!.toDouble(),
          text: '${w.delayDays} gg',
          note: many ? 'massimo: ${w.course.title}' : '',
          band: k.band(w.delayDays),
        );
      case KpiIndicator.b:
        final v = iq, lo = lowestIq;
        if (v == null) return (v: null, text: nr, note: 'nessun questionario', band: null);
        return (
          v: v,
          text: itNum(v, 2),
          note: '${responses.length} questionari'
              '${lo == null ? '' : ', minimo ${where(lo.$1, lo.$2)} ${itNum(lo.$2.iq!, 2)}'}',
          band: k.band(v),
        );
      case KpiIndicator.c:
        final v = avg;
        if (v == null) return (v: null, text: nr, note: 'nessun voto', band: null);
        return (v: v, text: itNum(v, 2), note: '${scores.length} voti', band: k.band(v));
      case KpiIndicator.d:
        final w = worst;
        if (w == null) return (v: null, text: nr, note: 'nessun esame di modulo', band: null);
        return (
          v: w.$2.failPct,
          text: '${itNum(w.$2.failPct!, 1)}%',
          note: 'peggiore ${where(w.$1, w.$2)} (${w.$2.fails}/${w.$2.exams}); '
              'complessivo ${itNum(failPct!, 1)}% ($fails/$exams)',
          band: k.band(w.$2.failPct),
        );
    }
  }
}

/// Dati del modulo MTOE-QU-01. [analysis] null = facsimile per il MTOE
/// (`test/facsimili_test.dart`).
class KpiQu01Data {
  static const defaultTm = 'IL TRAINING MANAGER';
  static const defaultEm = "L'EXAMINATION MANAGER";
  static const defaultQm = 'IL QUALITY MANAGER';

  final String semestre;
  final KpiAnalysis? analysis;
  final String analisiAzioni;
  final String firmaTm;
  final String firmaEm;
  final String firmaQm;

  const KpiQu01Data({
    this.semestre = '',
    this.analysis,
    this.analisiAzioni = '',
    this.firmaTm = '',
    this.firmaEm = '',
    this.firmaQm = '',
  });

  String get corsi => analysis?.courses.map((c) => c.course.title).join(', ') ?? '';
}

class KpiService {
  final _courses = CourseService();
  final _grades = GradeService();
  final _questionnaires = QuestionnaireService();
  final _ref = ReferenceService();
  final _users = UserService();
  final _schedule = ScheduleService();

  /// Scostamento a) del corso: giorni scritti da TM/direttore, altrimenti
  /// ritardo PS (settimane x 7).
  static int? delayOf(Course c) => c.delayDays ?? (c.delayWeeks == null ? null : c.delayWeeks! * 7);

  /// Stima dal planner: giorni fra l'ultima lezione in calendario e la fine
  /// pianificata del corso (0 se in anticipo). Null senza fine o lezioni.
  // ponytail: proxy, l'app non conserva la data originaria di ogni lezione.
  int? plannerDelay(Course c) {
    final end = c.endDate;
    if (end == null) return null;
    DateTime? last;
    for (final l in _schedule.getLessonsForCourse(c.id)) {
      if (last == null || l.date.isAfter(last)) last = l.date;
    }
    if (last == null) return null;
    final d = DateTime(last.year, last.month, last.day)
        .difference(DateTime(end.year, end.month, end.day))
        .inDays;
    return d < 0 ? 0 : d;
  }

  /// Salva lo scostamento a) (giorni null = torna al ritardo PS).
  Future<Course> saveDelay(Course c, int? days, String note) async {
    final up = c.copyWith(delayDays: days, delayNote: note.trim().isEmpty ? null : note.trim());
    await _courses.updateCourse(up);
    return up;
  }

  static (DateTime, DateTime) semesterBounds(int year, int half) => half == 1
      ? (DateTime(year, 1, 1), DateTime(year, 6, 30))
      : (DateTime(year, 7, 1), DateTime(year, 12, 31));

  static String semesterLabel(DateTime? from, DateTime? to) {
    if (from == null && to == null) return 'Intero periodo';
    if (from != null && to != null && from.year == to.year) {
      if (from.month == 1 && from.day == 1 && to.month == 6 && to.day == 30) {
        return '1° semestre ${from.year}';
      }
      if (from.month == 7 && from.day == 1 && to.month == 12 && to.day == 31) {
        return '2° semestre ${from.year}';
      }
    }
    final fmt = DateFormat('dd/MM/yyyy');
    return '${from == null ? '...' : fmt.format(from)} - ${to == null ? '...' : fmt.format(to)}';
  }

  List<Course> coursesForUser({String? directorId, bool allIfAdmin = false}) {
    if (allIfAdmin || directorId == null || directorId.isEmpty) {
      return _courses.getAllCourses();
    }
    return _courses.getCoursesForDirector(directorId);
  }

  /// Frequentatori del corso (nome ordinato) per il filtro KPI.
  List<AppUser> attendeesForCourse(Course course) {
    final out = <AppUser>[];
    for (final id in course.attendeeIds) {
      final u = _users.findById(id);
      if (u != null) out.add(u);
    }
    out.sort((a, b) => a.fullName.compareTo(b.fullName));
    return out;
  }

  /// Indicatori dei [courses] nel periodo. Voti: tutti i tentativi, accertamenti
  /// ed esami con lo stesso peso, insufficienze recuperate incluse (non è la
  /// graduatoria). [attendeeIds] filtra solo i voti (i questionari sono anonimi).
  /// [delayDays] sostituisce lo scostamento salvato sul corso ([delayOf]).
  KpiAnalysis analyze(
    List<Course> courses, {
    DateTime? from,
    DateTime? to,
    Set<String>? attendeeIds,
    Map<String, int?> delayDays = const {},
  }) {
    final dFrom = from == null ? null : DateTime(from.year, from.month, from.day);
    final dTo = to == null ? null : DateTime(to.year, to.month, to.day);
    bool inPeriod(DateTime t) {
      final d = DateTime(t.year, t.month, t.day);
      return !(dFrom != null && d.isBefore(dFrom)) && !(dTo != null && d.isAfter(dTo));
    }

    final filter = attendeeIds == null || attendeeIds.isEmpty ? null : attendeeIds;
    return KpiAnalysis([
      for (final c in courses)
        () {
          final grades = _grades
              .getGradesForCourse(c.id)
              .where((g) => (filter == null || filter.contains(g.attendeeId)) && inPeriod(g.date))
              .toList();
          final mods = _ref
                  .getEffectiveCourseType(c.courseTypeId, c.extensionTypeId, c.mamlCombinationId)
                  ?.modules ??
              const <ModuleInfo>[];
          return KpiCourse(
            c,
            delayDays.containsKey(c.id) ? delayDays[c.id] : delayOf(c),
            [
              for (final m in mods)
                () {
                  final g = grades.where((g) => g.moduleNumber == m.number).toList();
                  final ex = g.where((g) => g.assessmentType == AssessmentType.esame).toList();
                  return KpiModule(
                    m,
                    [
                      ...?_questionnaires
                          .session(c.id, m.number)
                          ?.responses
                          .where((r) => inPeriod(r.date)),
                    ],
                    [for (final x in g) x.score],
                    ex.length,
                    ex.where((x) => !x.isPassing).length,
                  );
                }(),
            ].where((m) => m.responses.isNotEmpty || m.scores.isNotEmpty).toList(),
          );
        }(),
    ]);
  }
}
