import 'package:corsi/services/pdf_export_service.dart';
import 'package:corsi/services/reference_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('voce del registro: revisione, data e impronta', () {
    final bytes = 'abc'.codeUnits;
    final d = DateTime(2026, 11, 29, 15);
    final first = ReferenceService.materialEntry(null, bytes, d, 'u1');
    expect(first['rev'], 0);
    expect(first['date'], '2026-11-29');
    expect(first['sha256'],
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    expect(first['by'], 'u1');
    expect(ReferenceService.materialEntry(first, bytes, d, 'u1')['rev'], 1);
    expect(ReferenceService.materialEntry(first, bytes, d, 'u1', rev: 5)['rev'], 5);
  });

  test('registro MTOE-QU-02 compilato', () async {
    final pdf = await PdfExportService.materialRegisterPdf([
      ['B1', '1.1 Aritmetica', '2', '29/11/2026', 'ab' * 32],
    ], who: 'Rossi Mario');
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
  });
}
