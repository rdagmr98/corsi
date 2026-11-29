import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:intl/intl.dart';

import 'attendance_service.dart';
import 'course_service.dart';
import 'gh_db_service.dart';
import 'grade_service.dart';
import 'pdf_export_service.dart';
import 'reference_service.dart';
import 'schedule_service.dart';
import 'user_service.dart';

/// Backup settimanale (MTOE §2.7): zip con tutti i dati, ripristinabile
/// dall'app, e il registro PDF di ogni corso non archiviato. Il TM lo salva
/// nella cartella corsi del file server.
class BackupService {
  static const format = 'corsi-smam-backup';
  static const dataFile = 'corsi-smam-backup.json';
  static const maxAgeDays = 7;
  final _db = GhDbService();

  Map<String, dynamic> get _info =>
      Map<String, dynamic>.from(_db.referenceData['backup'] as Map? ?? const {});

  /// Ultimo backup scaricato (null = mai).
  DateTime? get lastAt => DateTime.tryParse('${_info['at']}');
  String get lastBy => '${_info['by'] ?? ''}';

  bool get due => lastAt == null || DateTime.now().difference(lastAt!).inDays >= maxAgeDays;

  Future<({Uint8List bytes, String name})> build(String by) async {
    await _db.refresh();
    final now = DateTime.now();
    final zip = Archive();
    void add(String name, List<int> bytes) => zip.addFile(ArchiveFile(name, bytes.length, bytes));

    add(dataFile, utf8.encode(jsonEncode({
      'format': format,
      'version': 1,
      'created_at': now.toIso8601String(),
      'by': by,
      'files': _db.backupFiles(),
    })));

    final ref = ReferenceService();
    final users = UserService();
    final allUsers = users.getAllUsers();
    final grades = GradeService();
    final attendance = AttendanceService();
    for (final c in CourseService().getAllCourses().where((c) => c.status != 'archived')) {
      add(
          'registri/${c.title.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}.pdf',
          await PdfExportService.courseReportPdf(
            course: c,
            typeInfo: ref.getEffectiveCourseType(c.courseTypeId, c.extensionTypeId, c.mamlCombinationId),
            lessons: ScheduleService().getLessonsForCourse(c.id),
            attendees: allUsers.where((u) => c.attendeeIds.contains(u.id)).toList(),
            directors: allUsers.where((u) => c.directorIds.contains(u.id)).toList(),
            instructors: users.getInstructors(),
            gradeService: grades,
            attendanceService: attendance,
          ));
    }
    add('LEGGIMI.txt', utf8.encode('Backup Corsi SMAM del ${DateFormat('dd/MM/yyyy HH:mm').format(now)} ($by).\r\n'
        '$dataFile: tutti i dati dell\'app, nomi cifrati. Si ripristina dall\'app '
        '(Admin, Ripristina da backup): ricrea solo i dati mancanti, non modifica quelli presenti.\r\n'
        'registri/: registro PDF di ogni corso in pianificazione, attivo o concluso.\r\n'
        'Le scansioni MAML non sono incluse (restano nell\'archivio dati dell\'app).\r\n'));

    return (
      bytes: Uint8List.fromList(ZipEncoder().encode(zip)!),
      name: 'Backup_Corsi_SMAM_${DateFormat('yyyy-MM-dd').format(now)}.zip',
    );
  }

  /// Da chiamare dopo il download: azzera il promemoria per tutti gli admin.
  Future<void> markDone(String by) async {
    await _db.refresh();
    await _db.saveReference({
      ..._db.referenceData,
      'backup': {'at': DateTime.now().toIso8601String(), 'by': by},
    });
  }

  /// Ripristino dallo zip del backup; messaggio di riepilogo per l'utente.
  Future<String> restore(Uint8List zipBytes) async {
    final entry = ZipDecoder().decodeBytes(zipBytes).findFile(dataFile);
    if (entry == null) throw const FormatException('non è un backup Corsi SMAM');
    final j = jsonDecode(utf8.decode(entry.content as List<int>)) as Map<String, dynamic>;
    if (j['format'] != format) throw const FormatException('non è un backup Corsi SMAM');
    final added = await _db.restoreBackup(Map<String, dynamic>.from(j['files'] as Map));
    if (added.isEmpty) return 'Nessun dato mancante: niente da ripristinare';
    return 'Ripristinati: ${added.entries.map((e) => '${e.key.replaceAll('.json', '')} ${e.value}').join(', ')}';
  }
}
