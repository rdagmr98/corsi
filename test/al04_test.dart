import 'dart:convert';
import 'dart:io';

import 'package:corsi/models/reference_models.dart';
import 'package:corsi/services/crypto_service.dart';
import 'package:corsi/services/pdf_export_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// MTOE-AL-04 con dati inventati. Con CORSI_DATA_DIR (clone di corsi-data) e
/// AL04_OUT (file .pdf fuori dal repo) genera la stampa vera, tutti gli istruttori.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('MTOE-AL-04: matrici e criteri', () async {
    final pdf = await PdfExportService.al04Pdf(
      theory: {'5.1': ['a', 'b'], '5.2': ['a'], '11A.3': ['b']},
      practice: {'7.1': ['b']},
      people: {'a': ('ROSSI Mario', 'TI'), 'b': ('DE LUCA Anna', '')},
      rulesTheory: {'5.1': ['b2'], '5.2': ['b2', 'el']},
      quals: const [
        AmcQualification(id: 'b2', label: 'B2', group: 'Categoria B2'),
        AmcQualification(id: 'el', label: 'Elettronica', group: 'Laurea'),
      ],
      names: {'5.1': 'Electronic Instrument Systems'},
    );
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    final out = Platform.environment['FACSIMILI_DIR'];
    if (out != null) File('$out/MTOE-AL-04.pdf').writeAsBytesSync(pdf);
  });

  final dir = Platform.environment['CORSI_DATA_DIR'];
  final dest = Platform.environment['AL04_OUT'];
  test('MTOE-AL-04 dai dati veri (solo in locale)', () async {
    Map<String, dynamic> j(String f) => jsonDecode(File('$dir/db/$f').readAsStringSync());
    Map<String, List<String>> grid(Map m, String k) =>
        (m[k] as Map? ?? {}).map((k, v) => MapEntry(k as String, List<String>.from(v as List)));
    final amc = j('amc.json');
    final ref = j('reference.json');
    final rules = ref['amcRules'] as Map<String, dynamic>;
    // come _submoduleNames() della tab AMC: amc.json, altrimenti i programmi
    final names = Map<String, String>.from(amc['submoduleNames'] as Map? ?? {});
    if (names.isEmpty) {
      for (final ct in ref['courseTypes'] as List) {
        for (final m in ct['modules'] as List) {
          for (final s in m['submodules'] as List) {
            names[s['code'] as String] = s['name'] as String;
          }
        }
      }
    }
    final c = CryptoService();
    final users = jsonDecode(File('$dir/db/users.json').readAsStringSync()) as List;
    final pdf = await PdfExportService.al04Pdf(
      theory: grid(amc, 'theoryGrid'),
      practice: grid(amc, 'practiceGrid'),
      people: {
        for (final u in users.cast<Map<String, dynamic>>())
          u['id'] as String: (
            '${c.decryptNullable(u['cognome'] as String?)?.toUpperCase() ?? ''} '
                '${c.decryptNullable(u['nome'] as String?) ?? ''}',
            (u['titolo'] as String? ?? '').trim(),
          ),
      },
      rulesTheory: grid(rules, 'theory'),
      rulesPractice: grid(rules, 'practice'),
      quals: [for (final q in rules['qualifications'] as List) AmcQualification.fromJson(q)],
      names: names,
      filterInfo: 'Tutti gli istruttori',
    );
    File(dest!).writeAsBytesSync(pdf);
  }, skip: dir == null || dest == null);
}
