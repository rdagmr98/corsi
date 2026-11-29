import 'package:corsi/models/reference_models.dart';
import 'package:flutter_test/flutter_test.dart';

SubmoduleInfo _s(String code) =>
    SubmoduleInfo(code: code, name: 'n', theoryHours: 1, practicalHours: 0);

void main() {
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
