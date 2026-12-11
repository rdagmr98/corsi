import 'package:corsi/models/grade_models.dart';
import 'package:corsi/models/reference_models.dart';
import 'package:corsi/models/schedule_models.dart';
import 'package:corsi/widgets/check_grades.dart';
import 'package:flutter_test/flutter_test.dart';

Grade _g(String who, String type, double score, String date, {int n = 1}) => Grade(
      id: '$who$date$score',
      courseId: 'c',
      attendeeId: who,
      moduleNumber: 3,
      type: type,
      accertamentoNumber: n,
      score: score,
      date: DateTime.parse(date),
      enteredBy: 'd',
      createdAt: DateTime(2025),
    );

void main() {
  test('verifica in notes.json: andata e ritorno, nota semplice invariata', () {
    final a = SlotNote(
      id: 'x',
      courseId: 'c',
      date: DateTime(2025, 10, 6),
      timeSlot: 0,
      text: 'Esame M3 · 1° recupero',
      assessment: 'esame',
      moduleNumber: 3,
      attempt: 2,
      attendeeIds: const ['b'],
    );
    final back = SlotNote.fromJson(a.toJson());
    expect(back.isAssessment, isTrue);
    expect(back.assessmentKey, '2025-10-06|3|esame|1|2');
    expect(back.involves('b'), isTrue);
    expect(back.involves('z'), isFalse);
    final plain = SlotNote(
        id: 'p', courseId: 'c', date: DateTime(2025, 10, 6), timeSlot: 2, text: 'visita');
    expect(plain.toJson().containsKey('assessment'), isFalse);
    expect(SlotNote.fromJson(plain.toJson()).isAssessment, isFalse);
  });

  test('candidati a prova e recuperi, sessioni di voti per tentativo', () {
    final a = AttendeeGradeSummary(attendeeId: 'a', moduleNumber: 3, grades: [
      _g('a', 'esame', 18, '2025-10-06'),
      _g('a', 'esame', 25, '2025-10-20'),
    ]);
    final b = AttendeeGradeSummary(attendeeId: 'b', moduleNumber: 3, grades: [
      _g('b', 'esame', 20, '2025-10-06'),
    ]);
    expect(isDueFor(null, 'esame', 1, 1), isTrue);
    expect(isDueFor(b, 'esame', 1, 1), isFalse);
    expect(isDueFor(b, 'esame', 1, 2), isTrue);
    expect(isDueFor(a, 'esame', 1, 2), isFalse);
    expect(isDueFor(a, 'esame', 1, 3), isFalse); // superato al 1° recupero
    expect(isDueFor(b, 'accertamento', 1, 1), isTrue);

    // Esame M3 pianificato l'08/10 per tutti; voti inseriti con la data
    // del giorno dopo (09/10): restano sulla verifica, nessun doppione.
    final c1 = SlotNote(
        id: 'c1', courseId: 'c', date: DateTime(2025, 10, 8), timeSlot: 0,
        text: 'Esame M3', assessment: 'esame', moduleNumber: 3);
    // Prima prova di b, assente l'08/10, pianificata il 20/10.
    final c2 = SlotNote(
        id: 'c2', courseId: 'c', date: DateTime(2025, 10, 20), timeSlot: 0,
        text: 'Esame M3', assessment: 'esame', moduleNumber: 3,
        attendeeIds: const ['b']);
    final late = AttendeeGradeSummary(attendeeId: 'a', moduleNumber: 3, grades: [
      _g('a', 'esame', 18, '2025-10-09'),
      _g('a', 'esame', 25, '2025-11-03'), // 1° recupero, non pianificato
    ]);
    final absent = AttendeeGradeSummary(attendeeId: 'b', moduleNumber: 3, grades: [
      _g('b', 'esame', 24, '2025-10-21'),
    ]);
    final m = matchGrades([late, absent], [c1, c2]);
    expect(m.byCheck['c1']!.single.score, 18);
    expect(m.byCheck['c2']!.single.score, 24);
    expect(m.orphans.keys.single, '2025-11-03|3|esame|1|2');
  });

  test('avviso voti: verifica conclusa a fine ora o dal giorno dopo', () {
    const t = ScheduleTemplate(
        mondayThursday: [TimeSlot(slot: 2, start: '09:00', end: '10:00')],
        friday: [],
        hoursPerWeek: 27);
    SlotNote at(int day, int slot) => SlotNote(
        id: 'x', courseId: 'c', date: DateTime(2026, 12, day), timeSlot: slot,
        text: 'Esame M3', assessment: 'esame', moduleNumber: 3);
    final now = DateTime(2026, 12, 10, 9, 30); // giovedì
    expect(checkConcluded(at(9, 0), t, now), isTrue);
    expect(checkConcluded(at(11, 2), t, now), isFalse);
    expect(checkConcluded(at(10, 2), t, now), isFalse);
    expect(checkConcluded(at(10, 2), t, DateTime(2026, 12, 10, 10)), isTrue);
    expect(checkConcluded(at(10, 0), t, DateTime(2026, 12, 10, 23)), isFalse);
  });
}
