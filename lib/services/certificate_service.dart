import '../models/grade_models.dart';
import '../models/reference_models.dart';
import 'gh_db_service.dart';
import 'grade_service.dart';

/// Certificati di riconoscimento MTOE-ES-04 (corso completo) e ES-05
/// (esami di modulo): registro in corsi-data, numero progressivo per anno.
class CertificateService {
  final _db = GhDbService();
  final _grades = GradeService();

  List<Map<String, dynamic>> forCourse(String courseId) =>
      _db.certificates.where((c) => c['course_id'] == courseId).toList();

  /// Esami di modulo superati, nell'ordine del programma: (codice, titolo,
  /// data dell'esame superato). Conta l'ultimo esame sufficiente.
  List<(String, String, DateTime)> passedExams(
      String courseId, String attendeeId, List<ModuleInfo> modules) {
    final passed = <int, DateTime>{};
    for (final g in _grades.getGradesForAttendee(courseId, attendeeId)) {
      if (g.assessmentType != AssessmentType.esame || !g.isPassing) continue;
      final d = passed[g.moduleNumber];
      if (d == null || g.date.isAfter(d)) passed[g.moduleNumber] = g.date;
    }
    return [
      for (final m in modules)
        if (passed[m.number] != null) (m.displayCode, m.name, passed[m.number]!),
    ];
  }

  /// Numero successivo dell'anno [year] nel registro [all]: `NNN/AAAA`.
  /// I revocati contano: un numero non si riusa mai.
  static (int, String) nextNumber(List<Map<String, dynamic>> all, int year) {
    var seq = 0;
    for (final c in all) {
      if (c['year'] == year && (c['seq'] as num) > seq) seq = (c['seq'] as num).toInt();
    }
    seq++;
    return (seq, '${seq.toString().padLeft(3, '0')}/$year');
  }

  /// Registra il certificato e restituisce il record (con numero assegnato).
  Future<Map<String, dynamic>> issue({
    required bool course,
    required String courseId,
    required String courseTitle,
    required String attendeeId,
    required String name,
    required String birth,
    required List<(String, String, DateTime)> modules,
    required String issuedBy,
    String? replaces,
  }) async {
    final now = DateTime.now();
    late Map<String, dynamic> rec;
    await _db.editCertificates((all) {
      final (seq, number) = nextNumber(all, now.year);
      rec = {
        'id': now.microsecondsSinceEpoch.toRadixString(16),
        'number': number,
        'year': now.year,
        'seq': seq,
        'type': course ? 'ES-04' : 'ES-05',
        'course_id': courseId,
        'course_title': courseTitle,
        'attendee_id': attendeeId,
        'name': name,
        'birth': birth,
        'modules': [
          for (final (code, title, d) in modules)
            {'code': code, 'title': title, 'date': d.toIso8601String().substring(0, 10)},
        ],
        'issued_at': now.toIso8601String().substring(0, 10),
        'issued_by': issuedBy,
        if (replaces != null) 'replaces': replaces,
      };
      all.add(rec);
      return true;
    });
    return rec;
  }

  /// Revoca: il certificato resta nel registro col suo numero.
  Future<void> revoke(String id) => _db.editCertificates((all) {
        final i = all.indexWhere((c) => c['id'] == id);
        if (i < 0 || all[i]['revoked_at'] != null) return false;
        all[i] = {...all[i], 'revoked_at': DateTime.now().toIso8601String().substring(0, 10)};
        return true;
      });
}
