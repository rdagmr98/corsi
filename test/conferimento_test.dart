import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:corsi/models/user_models.dart';
import 'package:corsi/services/conferimento.dart';
import 'package:corsi/services/mtoe_form.dart';
import 'package:corsi/services/pdf_export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('MTOE-IS-03: 2 istruttori, nome, qualifica, moduli', () async {
    const verdi = ConferimentoData(
      nome: 'Luca',
      cognome: 'Verdi',
      mamlNumber: 'IT.EMAR66.EI000000',
      qualifications: ['b1.3_uh212', 'nam'],
      theoryCodes: ['5.12', '5.4', '11A.5', '12.2'],
      practiceCodes: ['3.7'],
    );
    expect(Conferimento.formatName(verdi), 'Luca VERDI');
    expect(Conferimento.formatQualifica(verdi.qualifications), endsWith('e Istruttore NAM'));
    expect(Conferimento.formatQualifica(['sv']), 'Istruttore SV');
    final byMod = Conferimento.byModule(verdi.theoryCodes);
    expect(byMod.keys.toList()..sort(Conferimento.compareCode), ['5', '11A', '12']);
    expect(byMod['5'], ['5.4', '5.12']);

    final pdf = await PdfExportService.conferimentoPdf(const [
      verdi,
      ConferimentoData(nome: 'Mario', cognome: 'Rossi', qualifications: ['sv'], theoryCodes: ['9.1'], practiceCodes: []),
    ], decorrenza: '01/12/2026', firmaTm: 'IL TRAINING MANAGER\nCap. Tizio CAIO');
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
  });

  test('IS-03 + IS-04 in Word: un .docx valido, un modulo per pagina', () {
    const d = ConferimentoData(
        nome: 'Anna', cognome: "D'Amico & Figli", qualifications: ['sv'], theoryCodes: ['9.1'], practiceCodes: []);
    final u = AppUser.fromJson({'id': 'u1', 'nome': 'Anna', 'cognome': "D'Amico & Figli", 'role': 'instructor'});
    final forms = [
      PdfExportService.conferimentoSpec(d, decorrenza: '01/12/2026', firmaTm: 'IL TM\nCap. Tizio CAIO'),
      PdfExportService.serviceRecordSpec(u: u, quals: const [], users: const {}, go: true, teach: 8, upd: 40),
    ];
    final zip = ZipDecoder().decodeBytes(formsDocx(forms));
    expect(zip.files.map((f) => f.name), containsAll(['[Content_Types].xml', '_rels/.rels', 'word/document.xml']));
    final xml = utf8.decode(zip.findFile('word/document.xml')!.content as List<int>);
    expect(xml, contains('MTOE-IS-03'));
    expect(xml, contains('MTOE-IS-04'));
    expect(xml, contains('&amp; FIGLI'));
    expect(xml, contains('Cap. Tizio CAIO'));
    expect('w:type="page"'.allMatches(xml).length, 1);
    expect(xml, contains('>GO<'));
  });

  test('codici in ordine numerico', () {
    final c = ['53.1', '52.10', '52.2', '51.1', '3.1', '1.1', '11B.1', '11A.2', '12.1', '5.12', '5.4'];
    expect(c..sort(Conferimento.compareCode),
        ['1.1', '3.1', '5.4', '5.12', '11A.2', '11B.1', '12.1', '51.1', '52.2', '52.10', '53.1']);
  });

  test('AppUser maml e insegnabili dalla griglia AMC', () {
    final u = AppUser.fromJson({
      'id': 'u1',
      'nome': 'Luca',
      'cognome': 'Verdi',
      'role': 'instructor',
      'maml_number': 'IT.EMAR66.EI000000',
      'titolo': 'TI - ETP',
      'qualifications': ['b1.3_uh212', 'nam'],
    });
    expect(u.toJson()['maml_number'], 'IT.EMAR66.EI000000');
    final cleared = u.copyWith(mamlNumber: null);
    expect(cleared.toJson().containsKey('grado'), isFalse);
    expect(cleared.toJson().containsKey('maml_number'), isFalse);
    expect(cleared.titolo, 'TI - ETP');

    final teach = ConferimentoData.teachable({
      '5.12': ['u1'],
      '5.4': ['u1', 'u2'],
      '6.1': ['u2'],
    }, 'u1');
    expect(teach, ['5.4', '5.12']);

    final data = ConferimentoData.fromUser(u, theoryCodes: ['5.4'], practiceCodes: const []);
    expect(data.cognome, 'Verdi');
    expect(data.qualifications, ['b1.3_uh212', 'nam']);
  });
}
