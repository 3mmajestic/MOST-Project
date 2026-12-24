part of 'main.dart';

// Local transfer diagnostics. Stage times of the last transfers are kept in
// memory only, until MOST closes. Nothing is sent anywhere. The copied
// report holds no file names, paths, addresses, verification codes or keys.

class TransferRecord {
  TransferRecord({required this.sent, required this.size, required this.at});
  final bool sent;
  final int size;
  final DateTime at;
  bool binary = false, ok = false;
  int chunks = 0, peak = 0, resumedFrom = 0;
  // prepare: sender only, SHA-256 before the offer. wait: offer to acceptance.
  // transfer: active sending or receiving, pauses excluded. finish: after the
  // last block until the save is confirmed. total: the whole operation.
  int? prepareMs, waitMs, transferMs, finishMs, totalMs;

  // Only the bytes that really moved in this session.
  int? get average => TransferMeter.average(transferMs ?? 0, size - resumedFrom);
  int get blockBytes => binary ? binaryChunkBytes : chunkBytes;
  bool get backgroundHash => size >= FileDigest.backgroundBytes;
}

class TransferDiagnostics {
  static const keep = 10;
  final records = <TransferRecord>[];
  final _clock = Stopwatch();
  TransferRecord? _active;
  int _mark = 0;

  TransferRecord? get active => _active;

  int _lap() {
    final now = _clock.elapsedMilliseconds;
    final lap = now - _mark;
    _mark = now;
    return lap;
  }

  void begin({required bool sent, required int size}) {
    abort();
    _active = TransferRecord(sent: sent, size: size, at: DateTime.now());
    _mark = 0;
    _clock
      ..reset()
      ..start();
  }

  void prepared() {
    final row = _active;
    if (row != null && row.prepareMs == null) row.prepareMs = _lap();
  }

  void accepted({required bool binary, int resumedFrom = 0}) {
    final row = _active;
    if (row == null || row.waitMs != null) return;
    row.waitMs = _lap();
    row.binary = binary;
    row.resumedFrom = resumedFrom;
  }

  void chunk() {
    final row = _active;
    if (row != null) row.chunks++;
  }

  void speed(int? bytesPerSecond) {
    final row = _active;
    if (row != null && bytesPerSecond != null) row.peak = max(row.peak, bytesPerSecond);
  }

  // activeMs comes from the transfer clock, which stops during pauses.
  void transferred(int activeMs) {
    final row = _active;
    if (row == null || row.transferMs != null) return;
    row.transferMs = activeMs;
    _lap();
  }

  void finish() {
    final row = _active;
    if (row == null) return;
    row.finishMs = _lap();
    row.ok = true;
    _store(row);
  }

  // A transfer that ended without confirmation. Offers that were never
  // accepted are not recorded.
  void abort() {
    final row = _active;
    if (row == null) return;
    if (row.waitMs == null) {
      _active = null;
      _clock.stop();
      return;
    }
    _store(row);
  }

  void clear() => records.clear();

  void _store(TransferRecord row) {
    row.totalMs = _clock.elapsedMilliseconds;
    _clock.stop();
    _active = null;
    records.insert(0, row);
    if (records.length > keep) records.removeLast();
  }
}

String diagnosticSeconds(int? ms) => ms == null ? '—' : '${(ms / 1000).toStringAsFixed(1)} s';

// Rows shown for one transfer, also used by the report.
List<(String, String)> diagnosticRows(TransferRecord r, String Function(String pl, String en) tr) {
  final average = r.average;
  return [
    (tr('Kierunek', 'Direction'), r.sent ? tr('Wysłano', 'Sent') : tr('Odebrano', 'Received')),
    (tr('Wynik', 'Result'), r.ok ? tr('Zapis potwierdzony', 'Save confirmed') : tr('Przerwany', 'Interrupted')),
    (tr('Rozmiar', 'Size'), sizeLabel(r.size)),
    if (r.resumedFrom > 0) (tr('Wznowiono od', 'Resumed at'), sizeLabel(r.resumedFrom)),
    (tr('Tryb', 'Mode'), r.binary
        ? tr('Binarny · bloki ${r.blockBytes ~/ 1024} KiB', 'Binary · ${r.blockBytes ~/ 1024} KiB blocks')
        : tr('Zgodności · bloki ${r.blockBytes ~/ 1024} KiB (Base64)', 'Compatibility · ${r.blockBytes ~/ 1024} KiB blocks (Base64)')),
    (tr('Szyfrowanie', 'Encryption'), r.binary
        ? tr('AES-256-GCM natywne (BoringSSL)', 'AES-256-GCM native (BoringSSL)')
        : 'AES-256-GCM (Dart)'),
    ('SHA-256', r.backgroundHash ? tr('W tle, osobny rdzeń', 'Background, separate core') : tr('Na miejscu', 'Inline')),
    if (r.sent) (tr('Przygotowanie pliku', 'File preparation'), diagnosticSeconds(r.prepareMs)),
    (r.sent ? tr('Oczekiwanie na odbiorcę', 'Waiting for recipient') : tr('Decyzja o odbiorze', 'Accept decision'),
      diagnosticSeconds(r.waitMs)),
    (tr('Przesyłanie (bez pauz)', 'Transfer (no pauses)'), diagnosticSeconds(r.transferMs)),
    (tr('Średnia prędkość', 'Average speed'),
      average == null ? '—' : '${sizeLabel(average)}/s · ${TransferMeter.megabits(average)}'),
    (tr('Najwyższa prędkość (3 s)', 'Peak speed (3 s)'),
      r.peak == 0 ? '—' : '${sizeLabel(r.peak)}/s · ${TransferMeter.megabits(r.peak)}'),
    (r.sent ? tr('Zapis u odbiorcy i potwierdzenie', 'Recipient save and confirmation')
        : tr('Weryfikacja SHA-256 i zapis', 'SHA-256 check and save'), diagnosticSeconds(r.finishMs)),
    (tr('Cała operacja', 'Whole operation'), diagnosticSeconds(r.totalMs)),
    (tr('Bloki', 'Blocks'), '${r.chunks}'),
  ];
}

String diagnosticReport(List<TransferRecord> records, String platform,
    String Function(String pl, String en) tr, {String version = appVersion}) {
  final out = StringBuffer('Flit · $platform $version · ${tr('diagnostyka transferu', 'transfer diagnostics')}\n');
  if (records.isEmpty) out.writeln(tr('Brak zapisanych transferów.', 'No recorded transfers.'));
  for (var i = 0; i < records.length; i++) {
    out.writeln('\n#${i + 1}');
    for (final (label, value) in diagnosticRows(records[i], tr)) {
      out.writeln('$label: $value');
    }
  }
  return out.toString();
}
