import 'dart:io';

import 'package:corsi/models/user_models.dart';
import 'package:corsi/services/conferimento.dart';
import 'package:corsi/services/pdf_export_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Moduli MTOE-IS vuoti = facsimili del MTOE. Con la variabile d'ambiente
/// FACSIMILI_DIR li scrive in quella cartella (fuori dal repo).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026);
  final vuoto = AppUser(id: '', nome: '', cognome: '', role: 'instructor', createdAt: now, updatedAt: now);

  test('facsimili MTOE-IS-01..04 e MTOE-QU-01/02 vuoti', () async {
    final pdf = {
      'MTOE-IS-03': await PdfExportService.conferimentoPdf(
          const [ConferimentoData(nome: '', cognome: '', theoryCodes: [], practiceCodes: [])]),
      'MTOE-IS-04': await PdfExportService.serviceRecordPdf(u: vuoto, quals: const [], users: const {}),
      'MTOE-IS-01': await PdfExportService.ojtRecordPdf(u: vuoto, rec: const {'kind': 'integrale'}, users: const {}),
      'MTOE-IS-02': await PdfExportService.ojtRecordPdf(u: vuoto, rec: const {'kind': 'ripristino'}, users: const {}),
      'MTOE-QU-01': await PdfExportService.qu01Pdf(),
      'MTOE-QU-02': await PdfExportService.materialRegisterPdf(const []),
    };
    final out = Platform.environment['FACSIMILI_DIR'];
    for (final e in pdf.entries) {
      expect(String.fromCharCodes(e.value.take(5)), '%PDF-');
      if (out != null) File('$out/${e.key}.pdf').writeAsBytesSync(e.value);
    }
  });
}
