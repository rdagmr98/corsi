import 'package:corsi/models/grade_models.dart';
import 'package:corsi/models/schedule_models.dart';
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

    final s = gradeSessions([a, b]);
    expect(s['2025-10-06|3|esame|1|1']!.length, 2);
    expect(s['2025-10-20|3|esame|1|2']!.single.score, 25);
  });
}
