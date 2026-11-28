import 'package:corsi/services/kpi_service.dart';
import 'package:corsi/services/pdf_export_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fasce MTOE-QU-01 a..d senza buchi alle soglie', () {
    // a) scostamento giorni
    expect(KpiService.shortBand(KpiService.delayBandOf(0)), 'Ottimo');
    expect(KpiService.shortBand(KpiService.delayBandOf(10)), 'Ottimo');
    expect(KpiService.shortBand(KpiService.delayBandOf(11)), 'Buono');
    expect(KpiService.shortBand(KpiService.delayBandOf(20)), 'Buono');
    expect(KpiService.shortBand(KpiService.delayBandOf(21)), 'Non accettabile');

    // b) qualità percepita
    expect(KpiService.shortBand(KpiService.iqBandLabel(1.80)), 'Non accettabile');
    expect(KpiService.shortBand(KpiService.iqBandLabel(1.81)), 'Buono');
    expect(KpiService.shortBand(KpiService.iqBandLabel(2.50)), 'Buono');
    expect(KpiService.shortBand(KpiService.iqBandLabel(2.51)), 'Ottimo');

    // c) media voti /30 (26,50 deve restare Buono, non Ottimo)
    expect(KpiService.shortBand(KpiService.averageBandOf(15.0)), 'Non accettabile');
    expect(KpiService.shortBand(KpiService.averageBandOf(21.99)), 'Non accettabile');
    expect(KpiService.shortBand(KpiService.averageBandOf(22.00)), 'Buono');
    expect(KpiService.shortBand(KpiService.averageBandOf(26.50)), 'Buono');
    expect(KpiService.shortBand(KpiService.averageBandOf(26.99)), 'Buono');
    expect(KpiService.shortBand(KpiService.averageBandOf(27.00)), 'Ottimo');

    // d) insufficienze %
    expect(KpiService.shortBand(KpiService.failBandOf(29.9)), 'Ottimo');
    expect(KpiService.shortBand(KpiService.failBandOf(30.0)), 'Buono');
    expect(KpiService.shortBand(KpiService.failBandOf(50.0)), 'Buono');
    expect(KpiService.shortBand(KpiService.failBandOf(50.1)), 'Non accettabile');
  });

  test('semestri MTOE-QU-01', () {
    final (f1, t1) = KpiService.semesterBounds(2026, 1);
    expect(KpiService.semesterLabel(f1, t1), '1° semestre 2026');
    final (f2, t2) = KpiService.semesterBounds(2026, 2);
    expect(KpiService.semesterLabel(f2, t2), '2° semestre 2026');
  });

  test('PDF MTOE-QU-01 vuoto e compilato', () async {
    final empty = await PdfExportService.qu01Pdf();
    expect(String.fromCharCodes(empty.take(5)), '%PDF-');

    final filled = await PdfExportService.qu01Pdf(const KpiQu01Data(
      semestre: '2° semestre 2026',
      corsi: '3° Corso BTC',
      scostamento: '7 gg (Ottimo)',
      qualitaPercepita: '2,62 - Ottimo (n=18)',
      mediaVoti: '26,40/30 - Buono (84 voti)',
      insufficienze: 'M1: 12,5% (2/16, Ottimo)\nM2: 33,3% (5/15, Buono)',
      domandeCritiche: 'M2 q.14 (58% errate), M2 q.9 (4 non risposte)',
      analisiAzioni: 'Revisione materiale didattico M2.3.',
    ));
    expect(String.fromCharCodes(filled.take(5)), '%PDF-');
    expect(filled.length, greaterThan(empty.length));
  });
}
