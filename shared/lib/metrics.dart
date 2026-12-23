part of 'main.dart';

/// Uses the active per-file stopwatch. Sample only at UI progress ticks.
class TransferMeter {
  final _points = <(int, int)>[(0, 0)];

  void reset() => start(0);

  // A resumed transfer starts with the bytes the recipient already had.
  void start(int bytes) {
    _points
      ..clear()
      ..add((0, bytes));
  }

  void sample(int ms, int bytes) {
    if (ms < _points.last.$1 || bytes < _points.last.$2) reset();
    // Keep the sample just before the window, including gaps in delivery.
    while (_points.length > 1 && _points[1].$1 <= ms - 3000) {
      _points.removeAt(0);
    }
    _points.add((ms, bytes));
  }

  static int progress(int bytes, int total) {
    if (total <= 0 || bytes <= 0) return 0;
    if (bytes >= total) return 100;
    return bytes * 100 ~/ total;
  }

  int? get recent {
    final dt = _points.last.$1 - _points.first.$1;
    if (dt < 500) return null;
    return ((_points.last.$2 - _points.first.$2) * 1000 / dt).round();
  }

  static int? average(int ms, int bytes) =>
      ms < 100 || bytes <= 0 ? null : (bytes * 1000 / ms).round();

  static String megabits(int bytesPerSecond) =>
      '${(bytesPerSecond * 8 / 1000000).toStringAsFixed(1)} Mbit/s';

  static String duration(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = seconds ~/ 60 % 60;
    if (hours > 0) return '$hours h $minutes min';
    if (minutes > 0) return '$minutes min ${seconds % 60} s';
    return '$seconds s';
  }

  String? eta(int total) {
    final speed = recent;
    final remaining = total - _points.last.$2;
    if (speed == null || speed <= 0 || remaining <= 0 || _points.last.$1 < 1000) {
      return null;
    }
    return duration((remaining / speed).ceil());
  }
}

// One line for the transfer screen: while a file moves, and once it is done.
// Exact figures are in the diagnostics.
extension TransferStats on MostHomeState {
  String get liveStats {
    final speed = meter.recent;
    if (speed == null) return tr('Mierzę prędkość…', 'Measuring the speed…');
    final remaining = meter.eta(transferTotal);
    final resumed = TransferMeter.progress(resumedFrom, transferTotal);
    return [
      '${shortSize(speed, english)}/s',
      if (remaining != null) tr('jeszcze ok. $remaining', 'about $remaining left'),
      if (resumedFrom > 0) tr('wznowione od $resumed%', 'resumed at $resumed%'),
    ].join(', ');
  }

  String get finalStats {
    final ms = transferClock.elapsedMilliseconds;
    final speed = TransferMeter.average(ms, transferBytes - resumedFrom);
    if (speed == null) return '';
    final time = ms < 60000
        ? '${(ms / 1000).toStringAsFixed(1).replaceFirst('.', english ? '.' : ',')} s'
        : TransferMeter.duration(ms ~/ 1000);
    return [
      tr('Średnio ${shortSize(speed, false)}/s (${TransferMeter.megabits(speed)})',
        'Average ${shortSize(speed, true)}/s (${TransferMeter.megabits(speed)})'),
      time,
      if (resumedFrom > 0) tr('wznowione od ${shortSize(resumedFrom, false)}', 'resumed at ${shortSize(resumedFrom, true)}'),
    ].join(', ');
  }
}
