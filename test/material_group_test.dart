import 'package:corsi/models/reference_models.dart';
import 'package:flutter_test/flutter_test.dart';

SubmoduleInfo _l(String code, int level) => SubmoduleInfo(
    code: code, name: 'n$code', theoryHours: 1, practicalHours: 0, level: level);

CourseTypeInfo _t(String id, List<SubmoduleInfo> subs) => CourseTypeInfo(
    id: id,
    code: id.toUpperCase(),
    name: id,
    category: 'B',
    maxAttendees: 1,
    schedule: const ScheduleTemplate(
        mondayThursday: [], friday: [], hoursPerWeek: 0),
    modules: [
      for (final n in {for (final s in subs) int.parse(s.code.split('.')[0])})
        ModuleInfo(
            number: n,
            name: 'm$n',
            theoryHours: 1,
            practicalHours: 0,
            submodules: [
              for (final s in subs)
                if (s.code.startsWith('$n.')) s
            ])
    ]);

void main() {
  test('groupMaterialByModule: file in sottomodulo anche se più fine o assente nel corso',
      () {
    final b1 = _t('b1', [_l('1.1', 2), _l('1.2', 2), _l('3.1', 1), _l('3.13', 3), _l('4.1', 2)]);
    final b2 = _t('b2', [_l('1.2', 3), _l('3.1', 2)]);
    final d = _t('d', [_l('4.1.2.a', 2), _l('13.4.a', 3), _l('13.4.b', 2)]);
    final (mods, other) = groupMaterialByModule([
      (b1, ['1.2b.pdf', '1.10.pdf', '1.2a.pdf', '4.1.2a.pdf', '3.13.pdf', 'x.pdf']),
      (b2, ['1.2a.pdf', '3.13.pdf', '3.1.pdf']),
      (d, ['4.1.2a.pdf', '13.4.pdf']),
    ]);
    expect({
      for (final (m, rows) in mods)
        m.displayCode: [
          for (final r in rows)
            '${r.code} ${r.name}:${r.pdfs.map((p) => '${p.type.id}${p.level ?? '-'}').join(',')}'
        ]
    }, {
      '1': ['1.2a n1.2:b12,b23', '1.2b n1.2:b12'],
      '3': ['3.1 n3.1:b22', '3.13 n3.13:b13,b2-'],
      '4': ['4.1.2a n4.1.2.a:b12,d2'],
      '13': ['13.4 n13.4.a:d3'],
    });
    expect([for (final (m, _) in mods) m.displayCode], ['1', '3', '4', '13']);
    expect([for (final p in other) '${p.type.id}/${p.code}'], ['b1/1.10', 'b1/x']);
  });

  test('stesso contenuto in più corsi = una voce, etichetta coi livelli', () {
    final b1 = _t('b1', [_l('1.1', 2), _l('5.1', 2)]);
    final b2 = _t('b2', [_l('1.1', 2), _l('5.1', 3)]);
    final mil = _t('mil', [_l('1.1', 3)]);
    final (mods, _) = groupMaterialByModule([
      (b1, ['1.1.pdf', '5.1.pdf']),
      (b2, ['1.1.pdf', '5.1.pdf']),
      (mil, ['1.1.pdf']),
    ], {'b1/1.1.pdf': 'A', 'b2/1.1.pdf': 'A', 'mil/1.1.pdf': 'A', 'b1/5.1.pdf': 'B'});
    final rows = {for (final (_, rs) in mods) for (final r in rs) r.code: r};
    String labels(List<MaterialPdf> p) =>
        materialVersions(p).map(materialVersionLabel).join(' | ');
    expect(labels(rows['1.1']!.pdfs), 'B1 liv. 2 · B2 liv. 2 · MIL liv. 3');
    expect(labels(rows['1.1']!.pdfs.take(2).toList()), 'B1 · B2 · liv. 2');
    // senza impronta (5.1 di b2) il PDF fa storia a sé
    expect(labels(rows['5.1']!.pdfs), 'B1 · liv. 2 | B2 · liv. 3');
  });
}
