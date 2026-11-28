import 'package:intl/intl.dart';

import '../models/course_models.dart';
import '../models/grade_models.dart';
import '../models/reference_models.dart';
import '../models/user_models.dart';
import 'course_service.dart';
import 'grade_service.dart';
import 'questionnaire_service.dart';
import 'reference_service.dart';
import 'user_service.dart';

String _itNum(double v, int dec) => v.toStringAsFixed(dec).replaceAll('.', ',');

/// Dati del modulo MTOE-QU-01 (Indicatori di prestazione). Tutti i campi vuoti =
/// facsimile per il MTOE (`test/facsimili_test.dart`).
class KpiQu01Data {
  static const defaultTm = 'IL TRAINING MANAGER';
  static const defaultEm = "L'EXAMINATION MANAGER";
  static const defaultQm = 'IL QUALITY MANAGER';

  final String semestre;
  final String corsi;
  final String scostamento;
  final String qualitaPercepita;
  final String mediaVoti;
  final String insufficienze;
  final String domandeCritiche;
  final String analisiAzioni;
  final String firmaTm;
  final String firmaEm;
  final String firmaQm;

  const KpiQu01Data({
    this.semestre = '',
    this.corsi = '',
    this.scostamento = '',
    this.qualitaPercepita = '',
    this.mediaVoti = '',
    this.insufficienze = '',
    this.domandeCritiche = '',
    this.analisiAzioni = '',
    this.firmaTm = '',
    this.firmaEm = '',
    this.firmaQm = '',
  });
}

/// Snapshot KPI corso: scostamento, media voti + % insufficienze esami modulo.
class KpiCourseSnapshot {
  final Course course;
  final CourseTypeInfo? typeInfo;
  final DateTime? periodFrom;
  final DateTime? periodTo;

  /// Media aritmetica semplice Σscore/n su **tutti** i tentativi nel periodo
  /// (accertamenti ed esami **stesso peso**). Non usa [AssessmentType.weight]
  /// (1/2), [AttendeeGradeSummary], effectiveScore né solo ultimo tentativo —
  /// quelli restano per la graduatoria / medie modulo.
  final double? averageScore;
  final int gradedAttempts;

  /// % insufficienze su **tutti** i tentativi d'esame modulo nel periodo
  /// (un fail recuperato conta ancora come insufficienza).
  final List<KpiModuleFailRate> failRates;

  const KpiCourseSnapshot({
    required this.course,
    required this.typeInfo,
    required this.periodFrom,
    required this.periodTo,
    required this.averageScore,
    required this.gradedAttempts,
    required this.failRates,
  });

  /// MTOE-QU-01 (a): ritardo registrato nei Dati corso PS (settimane * 7).
  int? get delayDays => course.delayWeeks == null ? null : course.delayWeeks! * 7;

  String get delayBand => KpiService.delayBandOf(delayDays);

  String get averageBand => KpiService.averageBandOf(averageScore);
}

class KpiModuleFailRate {
  final int moduleNumber;
  final String label;
  final int examAttempts;
  final int failures;
  final double failPercent;

  const KpiModuleFailRate({
    required this.moduleNumber,
    required this.label,
    required this.examAttempts,
    required this.failures,
    required this.failPercent,
  });

  String get band =>
      examAttempts == 0 ? 'n/d' : KpiService.failBandOf(failPercent);
}

class KpiService {
  final _courses = CourseService();
  final _grades = GradeService();
  final _questionnaires = QuestionnaireService();
  final _ref = ReferenceService();
  final _users = UserService();

  // ── Fasce MTOE-QU-01 allineate tra Corsi SMAM, Exam 147 e MTOE/IETP ──

  static String delayBandOf(int? days) {
    if (days == null) return 'n/d';
    if (days > 20) return 'Non accettabile (> 20 gg)';
    if (days >= 11) return 'Buono (11–20 gg)';
    return 'Ottimo (0–10 gg)';
  }

  static String iqBandLabel(double? iq) {
    if (iq == null) return 'n/d';
    final v = (iq * 100).round() / 100;
    if (v <= 1.80) return 'Non accettabile (fino a 1,80)';
    if (v <= 2.50) return 'Buono (1,81–2,50)';
    return 'Ottimo (> 2,50)';
  }

  static String averageBandOf(double? avg) {
    if (avg == null) return 'n/d';
    final v = (avg * 100).round() / 100;
    if (v < 22.0) return 'Non accettabile (< 22)';
    if (v < 27.0) return 'Buono (22–26,99)';
    return 'Ottimo (27–30)';
  }

  static String failBandOf(double? pct) {
    if (pct == null) return 'n/d';
    final v = (pct * 10).round() / 10;
    if (v > 50.0) return 'Non accettabile (> 50%)';
    if (v >= 30.0) return 'Buono (30–50%)';
    return 'Ottimo (< 30%)';
  }

  static String shortBand(String band) => band.split(' (').first;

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

  /// [attendeeIds] null o vuoto = tutti i frequentatori del corso.
  KpiCourseSnapshot snapshot(
    Course course, {
    DateTime? from,
    DateTime? to,
    Set<String>? attendeeIds,
  }) {
    final typeInfo = _ref.getEffectiveCourseType(
        course.courseTypeId, course.extensionTypeId, course.mamlCombinationId);

    final dayFrom = from == null
        ? null
        : DateTime(from.year, from.month, from.day);
    final dayTo = to == null ? null : DateTime(to.year, to.month, to.day);
    final filterAtt =
        attendeeIds == null || attendeeIds.isEmpty ? null : attendeeIds;

    bool inScope(Grade g) {
      if (filterAtt != null && !filterAtt.contains(g.attendeeId)) return false;
      final d = DateTime(g.date.year, g.date.month, g.date.day);
      if (dayFrom != null && d.isBefore(dayFrom)) return false;
      if (dayTo != null && d.isAfter(dayTo)) return false;
      return true;
    }

    // Tutti i tentativi nel periodo (fail recuperati inclusi) — non latestAttempts.
    final allGrades =
        _grades.getGradesForCourse(course.id).where(inScope).toList();

    // KPI media: peso uguale accertamento/esame (no AssessmentType.weight).
    double? avg;
    if (allGrades.isNotEmpty) {
      avg = allGrades.map((g) => g.score).reduce((a, b) => a + b) /
          allGrades.length;
    }

    final failRates = <KpiModuleFailRate>[];
    final mods = typeInfo?.modules ?? const <ModuleInfo>[];
    for (final m in mods) {
      // Tutti i tentativi d'esame del modulo: un fail poi recuperato resta
      // nel numeratore (non si tiene solo l'ultimo tentativo per frequentatore).
      final exams = allGrades
          .where((g) =>
              g.moduleNumber == m.number &&
              g.assessmentType == AssessmentType.esame)
          .toList();
      if (exams.isEmpty) continue;
      final fails = exams.where((g) => !g.isPassing).length;
      failRates.add(KpiModuleFailRate(
        moduleNumber: m.number,
        label: 'M${m.displayCode}',
        examAttempts: exams.length,
        failures: fails,
        failPercent: fails * 100.0 / exams.length,
      ));
    }

    return KpiCourseSnapshot(
      course: course,
      typeInfo: typeInfo,
      periodFrom: from,
      periodTo: to,
      averageScore: avg,
      gradedAttempts: allGrades.length,
      failRates: failRates,
    );
  }

  /// Aggrega gli indicatori MTOE-QU-01 (a..d) per uno o più corsi nel periodo
  /// per compilare automaticamente il PDF MTOE-QU-01.
  KpiQu01Data buildQu01Data({
    required List<Course> courses,
    DateTime? from,
    DateTime? to,
    String? semestre,
    Map<String, int?> delayDaysByCourse = const {},
    Set<String>? attendeeIds,
    String domandeCritiche = '',
    String analisiAzioni = '',
    String firmaTm = '',
    String firmaEm = '',
    String firmaQm = '',
  }) {
    final dayFrom =
        from == null ? null : DateTime(from.year, from.month, from.day);
    final dayTo = to == null ? null : DateTime(to.year, to.month, to.day);
    bool inPeriodDate(DateTime d) {
      final day = DateTime(d.year, d.month, d.day);
      if (dayFrom != null && day.isBefore(dayFrom)) return false;
      if (dayTo != null && day.isAfter(dayTo)) return false;
      return true;
    }

    final multi = courses.length > 1;
    final singleAtt = multi ? null : attendeeIds;

    // a) Scostamento temporale lezioni (giorni per corso)
    final delayParts = <String>[];
    for (final c in courses) {
      final days = delayDaysByCourse.containsKey(c.id)
          ? delayDaysByCourse[c.id]
          : (c.delayWeeks == null ? null : c.delayWeeks! * 7);
      if (days == null) continue;
      final val = '$days gg (${shortBand(delayBandOf(days))})';
      delayParts.add(multi ? '${c.title}: $val' : val);
    }

    // b) Qualità percepita (questionari nel periodo)
    final allQ = <QResponse>[];
    final qParts = <String>[];
    for (final c in courses) {
      final mods = _ref
              .getEffectiveCourseType(
                  c.courseTypeId, c.extensionTypeId, c.mamlCombinationId)
              ?.modules ??
          const <ModuleInfo>[];
      for (final m in mods) {
        final s = _questionnaires.session(c.id, m.number);
        if (s == null) continue;
        final rs = s.responses.where((r) => inPeriodDate(r.date)).toList();
        if (rs.isEmpty) continue;
        allQ.addAll(rs);
        final iq = iqOf(rs)!;
        final pref = multi ? '${c.title} M${m.displayCode}' : 'M${m.displayCode}';
        qParts.add('$pref: ${_itNum(iq, 2)} (${shortBand(iqBandLabel(iq))}, n=${rs.length})');
      }
    }
    final iqTot = iqOf(allQ);
    final qualitaStr = iqTot == null
        ? 'Nessun questionario nel periodo'
        : '${_itNum(iqTot, 2)} - ${shortBand(iqBandLabel(iqTot))}'
            '${qParts.length > 1 ? '\n${qParts.join('; ')}' : (qParts.isNotEmpty ? ' (n=${allQ.length})' : '')}';

    // c) Media voti + d) % insufficienze per esame di modulo
    var gradeSum = 0.0;
    var gradeCount = 0;
    final failParts = <String>[];
    for (final c in courses) {
      final snap = snapshot(c, from: from, to: to, attendeeIds: singleAtt);
      if (snap.averageScore != null && snap.gradedAttempts > 0) {
        gradeSum += snap.averageScore! * snap.gradedAttempts;
        gradeCount += snap.gradedAttempts;
      }
      for (final r in snap.failRates) {
        final pref = multi ? '${c.title} ${r.label}' : r.label;
        failParts.add(
            '$pref: ${_itNum(r.failPercent, 1)}% (${r.failures}/${r.examAttempts}, ${shortBand(r.band)})');
      }
    }
    final avgTot = gradeCount == 0 ? null : gradeSum / gradeCount;
    final mediaStr = avgTot == null
        ? 'Nessun voto nel periodo'
        : '${_itNum(avgTot, 2)}/30 - ${shortBand(averageBandOf(avgTot))} ($gradeCount voti)';
    final insuffStr = failParts.isEmpty
        ? 'Nessun esame di modulo nel periodo'
        : failParts.join('\n');

    return KpiQu01Data(
      semestre: (semestre ?? '').trim().isEmpty
          ? semesterLabel(from, to)
          : semestre!.trim(),
      corsi: courses.map((c) => c.title).join(', '),
      scostamento: delayParts.isEmpty ? 'Non rilevato' : delayParts.join('\n'),
      qualitaPercepita: qualitaStr,
      mediaVoti: mediaStr,
      insufficienze: insuffStr,
      domandeCritiche: domandeCritiche.trim(),
      analisiAzioni: analisiAzioni.trim(),
      firmaTm: firmaTm.trim(),
      firmaEm: firmaEm.trim(),
      firmaQm: firmaQm.trim(),
    );
  }
}
