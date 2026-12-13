import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:corsi/models/reference_models.dart';
import 'package:corsi/services/amc_docx_export.dart';

const _quals = [
  AmcQualification(id: 'laurea_elettronica', label: 'Ing. elettronica',
      group: 'Laurea ingegneria', theoryOnly: true),
  AmcQualification(id: 'b1.2', label: 'B1.2', group: 'Categoria B1.2'),
  AmcQualification(id: 'b1.3_nh90', label: 'NH90', group: 'Categoria B1.3'),
  AmcQualification(id: 'b1.3_aw169', label: 'AW169', group: 'Categoria B1.3'),
  AmcQualification(id: 'b1.4', label: 'B1.4', group: 'Categoria B1.4'),
  AmcQualification(id: 'b2_uc228', label: 'UC-228', group: 'Categoria B2'),
  AmcQualification(id: 'sv', label: 'Istruttore SV', group: 'Altro',
      theoryOnly: true),
];

void main() {
  test('intestazione a tre righe dalle qualifiche', () {
    expect(AmcDocxExport.heads(_quals), [
      ['Laurea ingegneria', null, 'Elettronica'],
      ['Categoria', 'B1.2', null],
      ['Categoria', 'B1.3', 'NH90'],
      ['Categoria', 'B1.3', 'AW169'],
      ['Categoria', 'B1.4', null],
      ['Categoria', 'B2', 'UC-228'],
      ['Istruttore SV', null, null],
    ]);
    // B1.2 con una seconda colonna: la cella vuota prende il proprio nome
    expect(
        AmcDocxExport.heads(const [
          AmcQualification(id: 'b1.2', label: 'B1.2', group: 'Categoria B1.2'),
          AmcQualification(id: 'x', label: 'X', group: 'Categoria B1.2'),
        ]),
        [
          ['Categoria', 'B1.2', 'B1.2'],
          ['Categoria', 'B1.2', 'X'],
        ]);
  });

  test('export criteri AMC: colonne dalle qualifiche, una riga per codice', () {
    final tpl = File(AmcDocxExport.templateAsset).readAsBytesSync();
    final bytes = AmcDocxExport.buildBytes(tpl, _quals, {
      '12.2': ['b2_uc228', 'b1.3_nh90'],
      '12.3': [],
    }, {
      '12.2': ['b1.4', 'b1.3_aw169'],
    });
    final doc = utf8.decode(ZipDecoder()
        .decodeBytes(bytes)
        .findFile('word/document.xml')!
        .content as List<int>);

    expect(doc.contains('@@'), isFalse);
    expect(RegExp(r'<w:t>12\.2</w:t>').allMatches(doc).length, 2);
    expect(RegExp(r'<w:t>12\.3</w:t>').allMatches(doc).length, 1);
    expect(RegExp('w:fill="000000"').allMatches(doc).length, 4);
    // 5 intestazione + 2 teoria + 5 intestazione + 1 pratica
    expect(RegExp('<w:tr>').allMatches(doc).length, 13);
    // griglia: codice + 7 colonne teoria, codice + 5 pratica (senza lauree e SV)
    expect(RegExp('<w:gridCol ').allMatches(doc).length, 8 + 6);
    expect(RegExp('<w:t>AW169</w:t>').allMatches(doc).length, 2);
    expect(RegExp('<w:t>Istruttore SV</w:t>').allMatches(doc).length, 1);
    // ogni riga di dati della teoria ha codice + 7 celle
    final row = RegExp(r'<w:tr>(?:(?!</w:tr>).)*12\.3(?:(?!</w:tr>).)*</w:tr>',
            dotAll: true)
        .firstMatch(doc)![0]!;
    expect(RegExp('<w:tc>').allMatches(row).length, 8);

    final out = Platform.environment['AMC_DOCX_OUT'];
    if (out != null) File(out).writeAsBytesSync(bytes);
  });
}
