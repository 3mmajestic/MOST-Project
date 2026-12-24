part of 'main.dart';

// The port that finds other devices, kept open through a bad moment of the
// network. dart:io closes a datagram socket for good once a single packet
// cannot leave, and that happens to healthy devices: without a gateway there
// is no way to 255.255.255.255, and for a few seconds without Wi-Fi no way to
// anywhere. This port opens again, and only the address that failed rests for
// a while. Other devices notice nothing: the port and the packets are the same.

// Replaced by tests.
Future<RawDatagramSocket> Function({required bool broadcast}) bindDiscovery = _bindDiscovery;
// Whether reading the broadcast addresses starts a program.
bool costlyTargets = Platform.isWindows;

Future<RawDatagramSocket> _bindDiscovery({required bool broadcast}) async {
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 45873, reuseAddress: false);
  try {
    if (broadcast) socket.broadcastEnabled = true;
    return socket;
  } catch (_) {
    socket.close();
    rethrow;
  }
}

class DiscoveryPort extends Stream<RawSocketEvent> implements RawDatagramSocket {
  DiscoveryPort._(this._socket, this._bind, this._onFailed, this._onReopened, this._now);

  // Throws when the port cannot be opened. Later the stream reports only that
  // it could not be opened again.
  static Future<DiscoveryPort> open(Future<RawDatagramSocket> Function() bind, {
    required void Function(String? address, Object error) onFailed,
    required void Function() onReopened,
    DateTime Function() now = DateTime.now,
  }) async => DiscoveryPort._(await bind(), bind, onFailed, onReopened, now);

  static const rest = Duration(seconds: 30);
  // Between two openings, whatever keeps failing.
  static const pause = Duration(seconds: 1);
  static const attempts = 5;

  final Future<RawDatagramSocket> Function() _bind;
  final void Function(String? address, Object error) _onFailed;
  final void Function() _onReopened;
  final DateTime Function() _now;

  late final _events = StreamController<RawSocketEvent>(sync: true, onListen: () => _attach(_socket), onCancel: close);
  StreamSubscription<RawSocketEvent>? _listening;
  RawDatagramSocket _socket;
  DateTime? _reopenedAt;
  int reopened = 0; // so many times
  bool _ready = false, _closed = false;
  final _resting = <String, DateTime>{};
  final _unsent = Queue<String>();

  void _attach(RawDatagramSocket socket) {
    _socket = socket;
    _ready = true;
    _listening = socket.listen((event) {
      if (event == RawSocketEvent.read) _events.add(event);
    }, onError: _failed, onDone: _reopen);
  }

  // Whether a packet to this address has a chance now.
  bool takes(String address) {
    final since = _resting[address];
    if (since == null) return _ready;
    final age = _now().difference(since);
    return _ready && (age.isNegative || age >= rest); // negative: the clock was set back
  }

  @override
  int send(List<int> buffer, InternetAddress address, int port) {
    if (!takes(address.address)) return 0;
    final count = _socket.send(buffer, address, port);
    if (count > 0) return count;
    // Either the system is busy, or this packet failed. A failure is reported
    // in the microtask that dart:io has just scheduled, so before this one.
    _unsent.add(address.address);
    scheduleMicrotask(_unsent.removeFirst);
    return 0;
  }

  void _failed(Object error) {
    final address = _unsent.firstOrNull; // none when the trouble is not a packet
    if (address != null) {
      if (_resting.length >= 256) _resting.clear();
      _resting[address] = _now();
    }
    _ready = false;
    _onFailed(address, error);
  }

  // The socket is closed now and its port free.
  Future<void> _reopen() async {
    _ready = false;
    for (var attempt = 1; !_closed; attempt++) {
      final last = _reopenedAt;
      if (attempt > 1 || last != null && _now().difference(last) < pause) await Future<void>.delayed(pause);
      if (_closed) return;
      final RawDatagramSocket socket;
      try {
        socket = await _bind();
      } catch (error, trace) {
        if (attempt < attempts) continue;
        if (!_closed) _events.addError(error, trace);
        return;
      }
      if (_closed) {
        socket.close();
        return;
      }
      _reopenedAt = _now();
      reopened++;
      _attach(socket);
      _onReopened();
      return;
    }
  }

  // Every address gets a new chance: the network changed, or somebody asked.
  void wake() => _resting.clear();

  @override
  void close() {
    _closed = true;
    _ready = false;
    unawaited(_listening?.cancel());
    _socket.close();
  }

  @override
  StreamSubscription<RawSocketEvent> listen(void Function(RawSocketEvent event)? onData,
      {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _events.stream.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  Datagram? receive() => _socket.receive();

  @override
  int get port => _socket.port;

  // The rest of the interface is not used here.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

extension Discovery on MostHomeState {
  Future<DiscoveryPort> openDiscovery({bool broadcast = true}) => DiscoveryPort.open(
    () => bindDiscovery(broadcast: broadcast), onFailed: _portFailed, onReopened: _portReopened);

  void _portFailed(String? address, Object error) {
    final reason = error is SocketException ? error.osError?.message ?? error.message : '$error';
    networkLog(address == null ? 'UDP stream: $reason' : 'Błąd TX → $address: $reason');
  }

  void _portReopened() {
    final port = socket;
    if (!mounted || port is! DiscoveryPort) return;
    networkLog('UDP uruchomione na porcie ${port.port}');
    if (broadcastTargets.any(port.takes)) {
      announce();
    } else if (!noNetwork || !costlyTargets || port.reopened % 4 == 0) {
      // Nobody to announce to: perhaps there is a new network by now. Without
      // an address Windows is asked every fourth time, so every two minutes:
      // often enough for two computers joined by a cable, see noNetwork.
      unawaited(refreshDiscovery());
    }
  }

  // Nowhere to look around: no address, no network to announce in and nobody
  // in sight. The address alone does not decide, because dart:io leaves out
  // the kind that two computers joined by a cable give themselves.
  bool get noNetwork => noAddress && peers.isEmpty;

  void noteNetwork({required bool hasAddress}) {
    final none = !hasAddress && broadcastTargets.length < 2;
    if (none != noAddress) update(() => noAddress = none);
  }

  void wakeDiscovery() {
    final port = socket;
    if (port is DiscoveryPort) port.wake();
  }
}
