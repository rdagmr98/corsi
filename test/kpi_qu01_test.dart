import 'package:corsi/models/course_models.dart';
import 'package:corsi/models/reference_models.dart';
import 'package:corsi/services/kpi_service.dart';
import 'package:corsi/services/pdf_export_service.dart';
import 'package:corsi/services/questionnaire_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String? b(KpiIndicator k, num v) => k.band(v)?.label;

  test('fasce MTOE-QU-01 a..d senza buchi alle soglie', () {
    expect(b(KpiIndicator.a, 0), 'Ottimo');
    expect(b(KpiIndicator.a, 10), 'Ottimo');
    expect(b(KpiIndicator.a, 11), 'Buono');
    expect(b(KpiIndicator.a, 20), 'Buono');
    expect(b(KpiIndicator.a, 21), 'Non accettabile');

    expect(b(KpiIndicator.b, 1.80), 'Non accettabile');
    expect(b(KpiIndicator.b, 1.81), 'Buono');
    expect(b(KpiIndicator.b, 2.50), 'Buono');
    expect(b(KpiIndicator.b, 2.51), 'Ottimo');

    // 26,50 deve restare Buono, non Ottimo
    expect(b(KpiIndicator.c, 15.0), 'Non accettabile');
    expect(b(KpiIndicator.c, 21.99), 'Non accettabile');
    expect(b(KpiIndicator.c, 22.00), 'Buono');
    expect(b(KpiIndicator.c, 26.50), 'Buono');
    expect(b(KpiIndicator.c, 26.99), 'Buono');
    expect(b(KpiIndicator.c, 27.00), 'Ottimo');

    expect(b(KpiIndicator.d, 29.9), 'Ottimo');
    expect(b(KpiIndicator.d, 30.0), 'Buono');
    expect(b(KpiIndicator.d, 50.0), 'Buono');
    expect(b(KpiIndicator.d, 50.1), 'Non accettabile');
    expect(KpiIndicator.d.band(null), isNull);
  });

  test('semestri MTOE-QU-01', () {
    final (f1, t1) = KpiService.semesterBounds(2026, 1);
    expect(KpiService.semesterLabel(f1, t1), '1° semestre 2026');
    final (f2, t2) = KpiService.semesterBounds(2026, 2);
    expect(KpiService.semesterLabel(f2, t2), '2° semestre 2026');
  });

  // Dati inventati.
  final now = DateTime(2026, 10, 1);
  QResponse resp(double v) => QResponse.fromJson({
        'date': now.toIso8601String(),
        'answers': List.filled(qItems.length, v),
        'services': <int?>[],
      });
  KpiAnalysis sample() {
    const m1 = ModuleInfo(number: 1, name: 'Matematica', theoryHours: 70, practicalHours: 0);
    const m2 = ModuleInfo(number: 2, name: 'Fisica', theoryHours: 100, practicalHours: 0);
    final c = Course(
        id: 'x', courseTypeId: 'b1', title: 'Corso di prova', status: 'active',
        createdBy: 'a', createdAt: now, updatedAt: now);
    return KpiAnalysis([
      KpiCourse(c, 7, [
        KpiModule(m1, [resp(2.6), resp(2.8)], [28, 26, 18], 2, 0),
        KpiModule(m2, [resp(1.6)], [20, 24, 19], 3, 2),
      ]),
    ]);
  }

  test('analisi: totali, modulo peggiore e IQ minimo', () {
    final a = sample();
    expect(a.exams, 5);
    expect(a.fails, 2);
    expect(a.failPct, 40);
    expect(a.worst!.$2.code, 'M2');
    expect(KpiIndicator.d.band(a.worst!.$2.failPct), KpiBand.nonAccettabile);
    expect(a.lowestIq!.$2.code, 'M2');
    expect(a.maxDelay!.delayDays, 7);
    expect(a.avg, closeTo(22.5, 1e-9));
    final d = a.result(KpiIndicator.d);
    expect(d.text, '66,7%');
    expect(d.band, KpiBand.nonAccettabile);
    expect(KpiAnalysis(const []).result(KpiIndicator.b).text, 'Non rilevato');
  });

  test('PDF MTOE-QU-01 vuoto e compilato', () async {
    final empty = await PdfExportService.qu01Pdf();
    expect(String.fromCharCodes(empty.take(5)), '%PDF-');

    final filled = await PdfExportService.qu01Pdf(KpiQu01Data(
      semestre: '2° semestre 2026',
      analysis: sample(),
      domandeCritiche: 'M2 q.14 (58% errate)',
      analisiAzioni: 'Revisione materiale didattico M2.3.',
      firmaTm: 'IL TRAINING MANAGER\nMario Rossi',
    ));
    expect(String.fromCharCodes(filled.take(5)), '%PDF-');
    expect(filled.length, greaterThan(empty.length));
  });
}
