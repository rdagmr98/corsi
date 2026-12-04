import 'package:corsi/models/schedule_models.dart';
import 'package:corsi/widgets/lesson_tile.dart';
import 'package:flutter_test/flutter_test.dart';

ScheduledLesson _l(String id, int slot,
        {String course = 'c1',
        String sub = '15.17',
        String type = 'teoria',
        dynamic task,
        int day = 4}) =>
    ScheduledLesson(
      id: id,
      courseId: course,
      date: DateTime(2026, 12, day),
      timeSlot: slot,
      moduleNumber: 15,
      submoduleCode: sub,
      topic: '',
      type: type,
      taskId: task,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

List<List<String>> _ids(List<List<ScheduledLesson>> g) => [
      for (final x in g) [for (final l in x) l.id]
    ];

void main() {
  test('ore consecutive uguali in un blocco, in ordine di ora', () {
    expect(_ids(groupLessonBlocks([_l('c', 3), _l('a', 1), _l('b', 2)])), [
      ['a', 'b', 'c'],
    ]);
  });

  test('buco di orario, tipo, task, sottomodulo o giorno diversi spezzano', () {
    expect(
      _ids(groupLessonBlocks([
        _l('a', 1),
        _l('b', 3), // buco
        _l('c', 4, type: 'pratica', task: 2),
        _l('d', 5, type: 'pratica', task: 3), // altro task
        _l('e', 6, type: 'pratica', task: 3, sub: '15.18'), // altro sottomodulo
        _l('f', 1, day: 5), // altro giorno
        _l('g', 0, day: 5), // recupero
      ])),
      [
        ['a'],
        ['b'],
        ['c'],
        ['d'],
        ['e'],
        ['g'],
        ['f'],
      ],
    );
  });

  test('corsi alla stessa ora restano separati, ognuno col suo blocco', () {
    expect(
      _ids(groupLessonBlocks([
        _l('a1', 1),
        _l('b1', 1, course: 'c2'),
        _l('a2', 2),
        _l('b2', 2, course: 'c2'),
        _l('p1', 3, sub: '15.17P'), // suffisso P = stesso sottomodulo
      ])),
      [
        ['a1', 'a2', 'p1'],
        ['b1', 'b2'],
      ],
    );
  });
}
