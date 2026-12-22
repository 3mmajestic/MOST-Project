import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

String pl(String pl, String en) => pl;

void main() {
  test('Stages of a confirmed send are recorded once, newest first', () async {
    final d = TransferDiagnostics();
    d.begin(sent: true, size: 5 * 1024 * 1024);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    d.prepared();
    d.accepted(binary: true);
    d.accepted(binary: false);
    for (var i = 0; i < 80; i++) {
      d.chunk();
    }
    d.speed(40 * 1024 * 1024);
    d.speed(20 * 1024 * 1024);
    d.transferred(2000);
    d.finish();
    final r = d.records.single;
    expect(d.active, isNull);
    expect(r.ok, isTrue);
    expect(r.binary, isTrue);
    expect(r.chunks, 80);
    expect(r.peak, 40 * 1024 * 1024);
    expect(r.prepareMs, greaterThanOrEqualTo(15));
    expect(r.transferMs, 2000);
    expect(r.average, (5 * 1024 * 1024 * 1000 / 2000).round());
    expect(r.totalMs, greaterThanOrEqualTo(r.prepareMs!));
    expect(r.backgroundHash, isTrue);
    expect(r.blockBytes, 64 * 1024);
  });

  test('Unaccepted offers are dropped, interrupted transfers are kept', () {
    final d = TransferDiagnostics();
    d.begin(sent: true, size: 100);
    d.abort();
    expect(d.records, isEmpty);
    d.begin(sent: false, size: 100);
    d.accepted(binary: false);
    d.begin(sent: false, size: 200);
    expect(d.records.single.ok, isFalse);
    expect(d.records.single.size, 100);
    expect(d.active?.size, 200);
  });

  test('Only the last ten transfers are kept', () {
    final d = TransferDiagnostics();
    for (var i = 0; i < 14; i++) {
      d.begin(sent: true, size: i + 1);
      d.accepted(binary: true);
      d.finish();
    }
    expect(d.records, hasLength(TransferDiagnostics.keep));
    expect(d.records.first.size, 14);
  });

  test('The report has stage rows and no private details', () {
    final d = TransferDiagnostics();
    d.begin(sent: false, size: 1326291000);
    d.accepted(binary: true);
    d.transferred(22600);
    d.finish();
    final report = diagnosticReport(d.records, 'Android', pl);
    expect(report, contains('Flit · Android $appVersion'));
    expect(report, contains('Odebrano'));
    expect(report, contains('Binarny · bloki 64 KiB'));
    expect(report, contains('Przesyłanie (bez pauz): 22.6 s'));
    expect(report, isNot(contains('Przygotowanie pliku')));
    expect(RegExp(r'\d+\.\d+\.\d+\.\d+').hasMatch(report.replaceAll(appVersion, '')), isFalse);
    expect(diagnosticReport(const [], 'Android', pl), contains('Brak zapisanych transferów.'));
  });
}
