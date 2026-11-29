import 'package:corsi/models/grade_models.dart';
import 'package:corsi/models/reference_models.dart';
import 'package:corsi/models/user_models.dart';
import 'package:corsi/services/grade_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Import degli esiti di Exam 147, con nomi inventati.
void main() {
  AppUser user(String id, String nome, String cognome) =>
      AppUser.fromJson({'id': id, 'nome': nome, 'cognome': cognome, 'role': 'attendee'});
  const modules = [
    ModuleInfo(number: 3, name: 'Electrical Fundamentals', theoryHours: 0, practicalHours: 0),
    ModuleInfo(number: 11, label: '11A', name: 'Aeroplane', theoryHours: 0, practicalHours: 0),
  ];
  final attendees = [user('a', 'Niccolò', "D'Amico"), user('b', 'Anna', 'Bianchi'), user('c', 'Luca', 'Verdi')];
  final file = {
    'formato': 'exam147-esiti',
    'modulo': '11A',
    'data': '2026-09-20',
    'esiti': [
      {'nome': "D'Amico Niccolo", 'voto': 27.5, 'idoneo': true},
      {'nome': 'Bianchi Anna', 'voto': 12.86, 'idoneo': false},
      {'nome': 'Neri Carla', 'voto': 25, 'idoneo': true},
      {'nome': 'Verdi Luca', 'voto': 24, 'idoneo': true, 'recupero': true},
    ],
  };
  Grade exam(String who, double score, String date) => Grade.fromJson({
        'id': '$who$date', 'course_id': 'C', 'attendee_id': who, 'module_number': 11,
        'type': 'esame', 'score': score, 'date': date,
      });

  test('abbina nome e modulo, salta già registrati e non iscritti', () {
    final plan = GradeService.planExam147Import(file,
        courseId: 'C',
        modules: modules,
        attendees: attendees,
        existing: [exam('b', 12.86, '2026-09-20'), exam('c', 10, '2026-06-01'), exam('c', 11, '2026-07-01')],
        enteredBy: 'dc');
    expect(plan.module.number, 11);
    expect([for (final g in plan.add) g['attendee_id']], ['a', 'c']);
    expect(plan.add.last['notes'], 'Exam 147, recupero');
    expect(plan.skipped, ['Bianchi Anna: già registrato', 'Neri Carla: non iscritto al corso']);
    expect(plan.add.map((g) => g['id']).toSet().length, 2);
  });

  test('tentativi esauriti, modulo assente, file estraneo', () {
    final full = [for (final d in ['2026-01-01', '2026-02-01', '2026-03-01']) exam('c', 10, d)];
    final plan = GradeService.planExam147Import(file,
        courseId: 'C', modules: modules, attendees: attendees, existing: full, enteredBy: 'dc');
    expect(plan.skipped, contains("Verdi Luca: tentativi d'esame esauriti"));
    expect(
        () => GradeService.planExam147Import({...file, 'modulo': '7'},
            courseId: 'C', modules: modules, attendees: attendees, existing: [], enteredBy: 'dc'),
        throwsFormatException);
    expect(
        () => GradeService.planExam147Import({'formato': 'altro'},
            courseId: 'C', modules: modules, attendees: attendees, existing: [], enteredBy: 'dc'),
        throwsFormatException);
  });
}
