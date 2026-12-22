import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

void main() {
  test('Payload rate converts binary bytes to decimal megabits', () {
    expect(TransferMeter.megabits(1048576), '8.4 Mbit/s');
    expect(TransferMeter.megabits(12500000), '100.0 Mbit/s');
  });

  test('Progress does not round unfinished files up to 100 percent', () {
    expect(TransferMeter.progress(0, 0), 0);
    expect(TransferMeter.progress(1, 3), 33);
    expect(TransferMeter.progress(9999999999, 10000000000), 99);
    expect(TransferMeter.progress(300, 300), 100);
  });

  test('Wait for a meaningful sample before showing rate or ETA', () {
    final meter = TransferMeter()..sample(200, 4096);
    expect(meter.recent, isNull);
    meter.sample(500, 8192);
    expect(meter.recent, 16384);
    expect(meter.eta(32768), isNull);
    expect(TransferMeter.average(99, 8192), isNull);
    expect(TransferMeter.average(500, 0), isNull);
  });

  test('Recent speed tracks changes independently of the file average', () {
    final meter = TransferMeter()..sample(1000, 10000);
    for (var i = 1; i <= 30; i++) {
      meter.sample(1000 + i * 100, 10000 + i * 100);
    }
    expect(meter.recent, 1000);
    expect(meter.eta(74001), '1 min 2 s');
    expect(TransferMeter.average(4000, 13000), 3250);
    expect(meter.eta(13000), isNull);
  });

  test('Delivery gaps count and the next file starts fresh', () {
    final meter = TransferMeter()
      ..sample(1000, 10000)
      ..sample(6000, 11000);
    expect(meter.recent, 200);
    meter.reset();
    expect(meter.recent, isNull);
    meter.sample(1000, 1024);
    expect(meter.eta(1024 * 3661), '1 h 1 min');
    meter.sample(5000, 1024);
    expect(meter.eta(4096), isNull);
  });
}
