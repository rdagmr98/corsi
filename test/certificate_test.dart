import 'dart:io';

import 'package:corsi/services/certificate_service.dart';
import 'package:corsi/services/pdf_export_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Certificati MTOE-ES-04/05 con dati inventati. Con FACSIMILI_DIR scrive i
/// facsimili per il manuale; CERT_ADDRESS/CERT_APPROVAL (facoltativi) danno i
/// dati MTO, che nel repo non stanno.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('numerazione progressiva per anno, revocati compresi', () {
    expect(CertificateService.nextNumber([], 2026), (1, '001/2026'));
    final all = [
      {'year': 2025, 'seq': 7},
      {'year': 2026, 'seq': 1},
      {'year': 2026, 'seq': 2, 'revoked_at': '2026-03-01'},
    ];
    expect(CertificateService.nextNumber(all, 2026), (3, '003/2026'));
    expect(CertificateService.nextNumber(all, 2027), (1, '001/2027'));
  });

  test('facsimili ES-04 e ES-05', () async {
    final env = Platform.environment;
    final mods = [
      ('1', 'Mathematics', DateTime(2026, 2, 10)),
      ('2', 'Physics', DateTime(2026, 3, 18)),
      ('3', 'Electrical Fundamentals', DateTime(2026, 5, 4)),
    ];
    for (final course in [true, false]) {
      final pdf = await PdfExportService.certificatePdf(
        course: course,
        number: 'NNN/AAAA',
        date: DateTime(2026, 6, 30),
        fullName: '[FULL NAME]',
        birth: '[DATE AND PLACE OF BIRTH]',
        courseTitle: '[ID COURSE]',
        modules: course ? mods : mods.take(1).toList(),
        address: env['CERT_ADDRESS'] ?? '',
        approval: env['CERT_APPROVAL'] ?? '',
      );
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
      final out = env['FACSIMILI_DIR'];
      if (out != null) File('$out/MTOE-ES-0${course ? 4 : 5}.pdf').writeAsBytesSync(pdf);
    }
  });
}
