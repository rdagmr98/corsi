import 'package:corsi/services/schedule_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('amcCode: sottomoduli divisi seguono il criterio intero', () {
    expect(ScheduleService.amcCode('6.3a'), '6.3');
    expect(ScheduleService.amcCode('4.1.2.a'), '4.1');
    expect(ScheduleService.amcCode('13.4.b'), '13.4');
    expect(ScheduleService.amcCode('12.2p'), '12.2');
    expect(ScheduleService.amcCode('11A.3'), '11A.3');
    expect(ScheduleService.amcCode('11B.3P'), '11B.3');
  });
}
