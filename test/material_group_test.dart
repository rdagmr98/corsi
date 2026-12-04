import 'package:corsi/models/reference_models.dart';
import 'package:flutter_test/flutter_test.dart';

SubmoduleInfo _s(String code) =>
    SubmoduleInfo(code: code, name: 'n', theoryHours: 1, practicalHours: 0);

void main() {
  testByModule();
  test(
      'groupMaterial: file per sottomodulo, moduli vuoti esclusi, resto in Altro',
      () {
    final modules = [
      ModuleInfo(
          number: 50,
          name: 'a',
          theoryHours: 1,
          practicalHours: 0,
          submodules: [_s('50.1'), _s('50.2')]),
      ModuleInfo(
          number: 51,
          name: 'b',
          theoryHours: 1,
          practicalHours: 0,
          submodules: [_s('51.1')]),
      ModuleInfo(
          number: 53,
          name: 'c',
          theoryHours: 1,
          practicalHours: 0,
          submodules: [_s('53.1'), _s('53.2')]),
    ];
    final (found, other) = groupMaterial(
        modules, ['53.2.pdf', '50.1.PDF', 'note.txt', '99.9.pdf', '53.1.pdf']);
    expect([
      for (final (m, subs) in found)
        '${m.number}:${subs.map((s) => s.code).join(',')}'
    ], [
      '50:50.1',
      '53:53.1,53.2'
    ]);
    expect(other, ['99.9']);
  });
}

CourseTypeInfo _t(String id, List<SubmoduleInfo> subs) => CourseTypeInfo(
    id: id,
    code: id.toUpperCase(),
    name: id,
    category: 'B',
    maxAttendees: 1,
    schedule: const ScheduleTemplate(
        mondayThursday: [], friday: [], hoursPerWeek: 0),
    modules: [
      ModuleInfo(
          number: 5,
          name: 'm',
          theoryHours: 1,
          practicalHours: 0,
          submodules: subs)
    ]);

SubmoduleInfo _l(String code, int level) => SubmoduleInfo(
    code: code, name: 'n', theoryHours: 1, practicalHours: 0, level: level);

void testByModule() {
  test('groupMaterialByModule: moduli uniti fra corsi, un PDF per corso col suo livello',
      () {
    final b1 = _t('b1', [_l('5.1', 2), _l('5.3', 1)]);
    final b2 = _t('b2', [_l('5.1', 3), _l('5.2', 2)]);
    final (mods, other) = groupMaterialByModule([
      (b1, ['5.3.pdf', '5.1.pdf', 'x.pdf']),
      (b2, ['5.2.pdf', '5.1.pdf']),
    ]);
    expect(mods.length, 1);
    expect([
      for (final (s, pdfs) in mods.single.$2)
        '${s.code}:${pdfs.map((p) => '${p.type.id}${p.level}').join(',')}'
    ], ['5.1:b12,b23', '5.2:b22', '5.3:b11']);
    expect([for (final p in other) '${p.type.id}/${p.code}'], ['b1/x']);
  });
}
