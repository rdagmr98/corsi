import 'package:corsi/services/gh_db_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ripristino dal backup: ricrea solo ciò che manca.
void main() {
  test('aggiunge le righe con id assente, non tocca le presenti', () {
    final plan = GhDbService.mergeBackup({
      'grades.json': [
        {'id': 'a', 'score': 30},
      ],
      'reference.json': {'courseTypes': []},
      'amc.json': <String, dynamic>{},
      'notes.json': [
        {'id': 'n'},
      ],
    }, {
      'grades.json': [
        {'id': 'a', 'score': 10},
        {'id': 'b', 'score': 25},
      ],
      'reference.json': {'courseTypes': [1]},
      'amc.json': {'x': 1},
      'notes.json': [
        {'id': 'n'},
      ],
      'courses.json': [
        {'id': 'c'},
      ],
    });
    expect(plan.keys.toSet(), {'grades.json', 'amc.json', 'courses.json'});
    expect(plan['grades.json']!.data, [
      {'id': 'a', 'score': 30},
      {'id': 'b', 'score': 25},
    ]);
    expect(plan['grades.json']!.added, 1);
    expect(plan['amc.json']!.data, {'x': 1});
    expect(plan['courses.json']!.added, 1);
  });
}
