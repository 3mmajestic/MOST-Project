part of 'main.dart';

// Trusted devices (protocol version 3).
//
// Every MOST installation has a long-term Ed25519 identity key. After the
// key exchange each side signs the session transcript with it and sends the
// public key and the signature, encrypted with a key of this session. The
// signature covers both ephemeral keys and the commitment, so it cannot be
// replayed in another session or relayed by a man in the middle.
//
// The first time, people compare the 16-character code as before and may
// remember the device. Next time a remembered device proves its identity
// with the signature and its side is approved automatically. A side that
// does not trust the other one still asks for the code, so trust is never
// one-sided. A device that shows the name of a trusted device with another
// key gets a clear warning.

const identityPrefix = 'MOST3-id ';

class DeviceIdentity {
  DeviceIdentity._(this._pair, this.publicKey);
  final SimpleKeyPair _pair;
  final List<int> publicKey;

  static Future<DeviceIdentity> fromSeed(List<int> seed) async {
    final pair = await Ed25519().newKeyPairFromSeed(seed);
    final public = await pair.extractPublicKey();
    return DeviceIdentity._(pair, public.bytes);
  }

  Future<List<int>> sign(List<int> message) async =>
      (await Ed25519().sign(message, keyPair: _pair)).bytes;
}

// 20 hexadecimal characters of SHA-256 of the public key, in groups of 4.
Future<String> identityFingerprint(List<int> publicKey) async {
  final digest = await Sha256().hash([...utf8.encode('MOST-identity-fingerprint'), ...publicKey]);
  final hex = digest.bytes.take(10).map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
  return [for (var i = 0; i < hex.length; i += 4) hex.substring(i, i + 4)].join(' ');
}

// Seals the identity seed with the operating system, so the key is not kept
// in plain preferences: DPAPI on Windows (bound to the Windows account),
// Android Keystore on Android (a key that never leaves the system).
abstract class SeedVault {
  String get name;
  // The sealed text, or null when the system cannot seal now.
  Future<String?> seal(List<int> seed);
  // The seed, or null when this system can never open the sealed text (it
  // was damaged, or sealed elsewhere). Throws when it cannot open it now.
  Future<List<int>?> open(String sealed);
}

// Holds this installation's identity. The seed is generated once. With a
// vault it is kept sealed by the system ('identitySealed'), otherwise in the
// app's private preferences ('identitySeed').
class IdentityStore {
  String? _seed, _sealed;
  SeedVault? _vault;
  void Function(String seed)? _save;
  void Function(String sealed)? _saveSealed;
  void Function()? _dropPlain, _dropSealed;
  Future<DeviceIdentity>? _ready;
  Future<String>? _fingerprint;
  List<int>? _seedBytes;
  // The public key once the identity is loaded, for the QR code.
  List<int>? readyKey;
  // The vault that protects the key now, or null when it is kept in plain
  // preferences.
  String? protection;
  // A sealed key existed but this system could not open it (for example a
  // backup restored under another account): the identity is new.
  bool sealedLost = false;
  // The system could not open the sealed key now. The identity is new for
  // this run only: nothing is saved, and the next start tries again.
  bool temporary = false;
  Duration retryDelay = const Duration(milliseconds: 300);
  // The key came from plain preferences (an installation from before the
  // vault): its trusted-devices list may still have no HMAC.
  bool fromPlain = false;

  void load(String? seed, {
    void Function(String seed)? save,
    String? sealed,
    SeedVault? vault,
    void Function(String sealed)? saveSealed,
    void Function()? dropPlain,
    void Function()? dropSealed,
  }) {
    _seed = seed;
    _save = save;
    _sealed = sealed;
    _vault = vault;
    _saveSealed = saveSealed;
    _dropPlain = dropPlain;
    _dropSealed = dropSealed;
  }

  // A new identity (Settings → Security): a new seed, sealed like the old
  // one. Devices that trusted the old key ask for the code again.
  Future<DeviceIdentity> renew() async {
    try {
      await identity;
    } catch (_) {
      // The old identity could not be loaded; the new one replaces it anyway.
    }
    final random = Random.secure();
    final seed = List<int>.generate(32, (_) => random.nextInt(256));
    final vault = _vault;
    protection = null;
    if (vault != null) {
      try {
        final box = await vault.seal(seed);
        final back = box == null ? null : await vault.open(box);
        if (box != null && back != null && _sameBytes(back, seed)) {
          _saveSealed?.call(box);
          _dropPlain?.call();
          protection = vault.name;
        }
      } catch (_) {
        protection = null;
      }
    }
    if (protection == null) {
      // Never leave the old sealed key behind to be loaded at the next start.
      _dropSealed?.call();
      _save?.call(base64Encode(seed));
    }
    _seedBytes = seed;
    fromPlain = false;
    sealedLost = false;
    temporary = false;
    final id = await DeviceIdentity.fromSeed(seed);
    readyKey = id.publicKey;
    _ready = Future.value(id);
    _fingerprint = null;
    return id;
  }

  Future<DeviceIdentity> get identity => _ready ??= _open().then((id) {
    readyKey = id.publicKey;
    return id;
  });
  Future<String> get fingerprint => _fingerprint ??= identity.then((id) => identityFingerprint(id.publicKey));

  // The key of the trusted-devices list's HMAC, derived from the seed.
  Future<List<int>> get trustKey async {
    await identity;
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
        secretKey: SecretKey(_seedBytes!), nonce: utf8.encode('MOST'), info: utf8.encode('MOST-trust-list-v1'));
    return key.extractBytes();
  }

  Future<DeviceIdentity> _open() async {
    final vault = _vault;
    List<int>? seed;
    if (_sealed != null && vault != null) {
      // A system vault can fail for a moment (Android Keystore does while the
      // phone starts), so it gets three tries.
      var failed = false;
      for (var attempt = 0; attempt < 3; attempt++) {
        if (attempt > 0) await Future<void>.delayed(retryDelay);
        try {
          seed = await vault.open(_sealed!);
          failed = false;
        } catch (_) {
          seed = null;
          failed = true;
        }
        if (seed != null) break;
      }
      if (seed != null && seed.length == 32) {
        protection = vault.name;
      } else if (failed) {
        // Never replace a sealed key that may open next time.
        temporary = true;
        final random = Random.secure();
        final once = List<int>.generate(32, (_) => random.nextInt(256));
        _seedBytes = once;
        securityLog.add(SecurityLevel.warning,
            'Sejf systemu jest chwilowo niedostępny. Do ponownego uruchomienia Flit używa tymczasowego klucza i nie rozpoznaje zaufanych urządzeń.',
            'The system vault is unavailable for now. Until it is restarted, Flit uses a temporary key and does not recognise trusted devices.');
        return DeviceIdentity.fromSeed(once);
      } else {
        seed = null;
        sealedLost = true;
      }
    }
    var plain = false;
    if (seed == null) {
      try {
        seed = _seed == null ? null : base64Decode(_seed!);
      } on FormatException {
        seed = null;
      }
      plain = seed != null && seed.length == 32;
      if (!plain) seed = null;
      fromPlain = plain;
    }
    final fresh = seed == null;
    if (seed == null) {
      final random = Random.secure();
      seed = List<int>.generate(32, (_) => random.nextInt(256));
    }
    if (protection == null && vault != null) {
      // Seal, and check that the sealed text opens, before the plain copy goes.
      try {
        final box = await vault.seal(seed);
        final back = box == null ? null : await vault.open(box);
        if (box != null && back != null && _sameBytes(back, seed)) {
          _saveSealed?.call(box);
          if (plain) _dropPlain?.call();
          protection = vault.name;
        }
      } catch (_) {
        protection = null;
      }
    }
    if (protection == null && fresh) _save?.call(base64Encode(seed));
    _seedBytes = seed;
    return DeviceIdentity.fromSeed(seed);
  }
}

class PeerIdentity {
  PeerIdentity(this.key, this.fingerprint);
  // Base64 of the Ed25519 public key.
  final String key;
  final String fingerprint;
}

class TrustedDevice {
  TrustedDevice({required this.key, required this.name, required this.fingerprint,
    required this.added, required this.seen, this.auto = false});
  final String key, fingerprint;
  String name;
  final DateTime added;
  DateTime seen;
  // Its plain files are received without a question (auto_receive.dart).
  bool auto;

  String encode() => jsonEncode({
    'key': key, 'name': name, 'fingerprint': fingerprint,
    'added': added.toUtc().millisecondsSinceEpoch, 'seen': seen.toUtc().millisecondsSinceEpoch,
    // An older version ignores this and drops it: then it asks again.
    if (auto) 'auto': true,
  });

  static TrustedDevice? decode(String raw) {
    try {
      final row = jsonDecode(raw);
      if (row is! Map) return null;
      final key = row['key'], name = row['name'], fingerprint = row['fingerprint'];
      final added = row['added'], seen = row['seen'];
      if (key is! String || base64Decode(key).length != 32 || name is! String || name.length > 64 ||
          fingerprint is! String || fingerprint.length > 32 || added is! int || seen is! int) {
        return null;
      }
      return TrustedDevice(key: key, name: name, fingerprint: fingerprint,
        added: DateTime.fromMillisecondsSinceEpoch(added, isUtc: true),
        seen: DateTime.fromMillisecondsSinceEpoch(seen, isUtc: true),
        auto: row['auto'] == true);
    } on FormatException {
      return null;
    }
  }
}

class TrustStore extends ChangeNotifier {
  static const limit = 50;
  final devices = <TrustedDevice>[];
  void Function(List<String> rows)? persist;
  // Integrity: an HMAC of the saved rows, with a key derived from the
  // identity seed, saved as the list's last row ("#mac:<Base64>") so the
  // list and its HMAC are written at once. A list changed outside MOST is
  // dropped.
  static const macRow = '#mac:';
  List<String> _rows = const [];
  String? _storedMac;
  List<int>? _macKey;
  int _generation = 0;
  Future<void>? _ready;
  // Done once the list's integrity was checked: wait for it, when set,
  // before [find]. (Null when the list is not protected, as in tests.)
  Future<void>? get ready => _ready;
  // The saved list did not match its HMAC and was cleared.
  bool tampered = false;
  // This run has only a temporary identity: the saved list stays untouched.
  bool _frozen = false;

  void load(Iterable<String> saved) {
    final rows = saved.toList();
    final mac = rows.isNotEmpty && rows.last.startsWith(macRow) ? rows.removeLast().substring(macRow.length) : null;
    _rows = rows.where((row) => !row.startsWith(macRow)).toList();
    // A stray HMAC row in the middle never matches.
    _storedMac = rows.length == _rows.length ? mac : '';
    devices
      ..clear()
      ..addAll(_rows.map(TrustedDevice.decode).whereType<TrustedDevice>().take(limit));
    notifyListeners();
  }

  static Future<String> _mac(List<int> key, List<String> rows) async => base64Encode((await Hmac.sha256()
      .calculateMac(utf8.encode(['MOST-trust-list-v1', ...rows].join('\n')), secretKey: SecretKey(key))).bytes);

  // Checks the loaded list against its HMAC. A list without an HMAC is
  // accepted only from an installation that had no HMAC yet ([acceptLegacy]:
  // the key still came from plain preferences), and then saved with one.
  // [keyLost]: the old identity could not be opened, so its list cannot be
  // checked and is cleared. [keyTemporary]: it may open next time, so the
  // saved list is neither used nor changed in this run.
  void protect(Future<List<int>> key, {bool Function()? acceptLegacy, bool Function()? keyLost,
      bool Function()? keyTemporary}) => _ready = _protect(key, acceptLegacy, keyLost, keyTemporary);

  Future<void> _protect(Future<List<int>> keyFuture, bool Function()? acceptLegacy, bool Function()? keyLost,
      bool Function()? keyTemporary) async {
    // The list as it was saved, before anything this run changes.
    final rows = _rows, stored = _storedMac;
    try {
      final key = await keyFuture;
      if (keyTemporary?.call() ?? false) {
        _frozen = true;
        devices.clear();
        notifyListeners();
        return;
      }
      if (keyLost?.call() ?? false) {
        final had = rows.isNotEmpty;
        devices.clear();
        _macKey = key;
        if (had) {
          securityLog.add(SecurityLevel.warning,
              'Nie udało się otworzyć klucza tożsamości z sejfu systemu, więc powstał nowy. Zaufane urządzenia zostały zapomniane: połącz się, porównując kod.',
              'The identity key in the system vault could not be opened, so a new one was created. Trusted devices were forgotten: connect and compare the code.');
        }
        _save();
        return;
      }
      final valid = stored == null
          ? rows.isEmpty || (acceptLegacy?.call() ?? false)
          : await _mac(key, rows) == stored;
      if (!valid) {
        tampered = true;
        devices.clear();
        securityLog.add(SecurityLevel.warning,
            'Lista zaufanych urządzeń została zmieniona poza Flit. Wyczyszczono ją: połącz się ponownie, porównując kod.',
            'The trusted-devices list was changed outside Flit. It was cleared: connect again and compare the code.');
      }
      _macKey = key;
      final stale = prune(DateTime.now());
      if (tampered || stored == null || stale > 0) _save();
      notifyListeners();
    } catch (_) {
      // Unchecked lists are not trusted; the saved one stays for a later start.
      devices.clear();
      notifyListeners();
    }
  }

  void _save() {
    if (_frozen) {
      notifyListeners();
      return;
    }
    final rows = devices.map((d) => d.encode()).toList();
    _rows = rows;
    final key = _macKey;
    if (key == null) {
      persist?.call(rows);
    } else {
      // The list and its HMAC are written together; only the newest list.
      final generation = ++_generation;
      unawaited(_mac(key, rows).then((mac) {
        if (generation != _generation) return;
        _storedMac = mac;
        persist?.call([...rows, '$macRow$mac']);
      }));
    }
    notifyListeners();
  }

  TrustedDevice? find(String key) {
    for (final device in devices) {
      if (device.key == key) return device;
    }
    return null;
  }

  // Only a hint for the list of nearby devices: names come from the network,
  // and the key is checked when connecting.
  bool knowsName(String name) => devices.any((d) => d.name.toLowerCase() == name.toLowerCase());

  // A trusted device with this name but another key: a warning sign.
  bool impersonates(String name, String key) =>
      devices.any((d) => d.key != key && d.name.toLowerCase() == name.toLowerCase());

  // Whether the device with this key is the one called [name]. Not certain
  // when another trusted one has the same name, unless that one was not seen
  // since this one was added: the same device, with Flit installed again.
  bool goesBy(String key, String name) {
    bool called(TrustedDevice d) => d.name.toLowerCase() == name.toLowerCase();
    final known = find(key);
    return known != null && called(known) &&
        !devices.any((d) => d.key != key && called(d) && !d.seen.isBefore(known.added));
  }

  void remember(PeerIdentity peer, String name) {
    final now = DateTime.now();
    final known = find(peer.key);
    if (known != null) {
      known.name = name;
      known.seen = now;
    } else {
      devices.insert(0, TrustedDevice(key: peer.key, name: name, fingerprint: peer.fingerprint, added: now, seen: now));
      while (devices.length > limit) {
        devices.removeLast();
      }
    }
    _save();
  }

  void touch(String key) {
    final known = find(key);
    if (known == null) return;
    known.seen = DateTime.now();
    _save();
  }

  // Receiving from this device without a question. Only for a device that is
  // on the list.
  void receiveAlone(String key, bool value) {
    final known = find(key);
    if (known == null || known.auto == value) return;
    known.auto = value;
    _save();
  }

  void remove(String key) {
    devices.removeWhere((d) => d.key == key);
    _save();
  }

  void clear() {
    devices.clear();
    _save();
  }

  // A device not seen for [staleAfter] is forgotten: it connects with the
  // code again. Returns how many were removed; the caller saves.
  static const staleAfter = Duration(days: 90);
  int prune(DateTime now) {
    final stale = devices.where((d) => now.difference(d.seen) > staleAfter).toList();
    for (final device in stale) {
      devices.remove(device);
      securityLog.add(SecurityLevel.info,
          'Zapomniano „${device.name}”: nieużywane od ponad 90 dni',
          'Forgot “${device.name}”: unused for over 90 days');
    }
    return stale.length;
  }

  // After a new identity: no device is trusted any more, and the list's
  // HMAC key changes with the seed.
  Future<void> restart(Future<List<int>> key) => _ready = _restart(key);

  Future<void> _restart(Future<List<int>> keyFuture) async {
    devices.clear();
    _rows = const [];
    _storedMac = null;
    tampered = false;
    _frozen = false;
    _macKey = null;
    try {
      _macKey = await keyFuture;
    } catch (_) {
      _macKey = null;
    }
    _save();
  }
}

// Failed handshakes from one address (wrong key, forged approval, a QR code
// that does not match, a peer that stops answering): after [limit] within
// [window], new connections from it are refused for [pause]. The code
// comparison protects every session anyway; this stops someone on the
// network from trying again and again.
class AttemptGuard {
  AttemptGuard({this.limit = 5, this.window = const Duration(minutes: 10), this.pause = const Duration(minutes: 10)});
  final int limit;
  final Duration window, pause;
  final _failures = <String, List<DateTime>>{};
  final _blocked = <String, DateTime>{};

  // Records a failure; true when the address is blocked from now on.
  bool failed(String address, DateTime now) {
    final recent = (_failures[address] ?? <DateTime>[])
      ..removeWhere((at) => now.difference(at) > window)
      ..add(now);
    _failures[address] = recent;
    if (_failures.length > 256) _failures.remove(_failures.keys.first);
    if (recent.length < limit) return false;
    _failures.remove(address);
    _blocked[address] = now.add(pause);
    if (_blocked.length > 256) _blocked.remove(_blocked.keys.first);
    return true;
  }

  // How long new connections from [address] are still refused, or null.
  Duration? blockedFor(String address, DateTime now) {
    final until = _blocked[address];
    if (until == null) return null;
    if (!now.isBefore(until)) {
      _blocked.remove(address);
      return null;
    }
    return until.difference(now);
  }

  // A session with this address was approved on both sides.
  void succeeded(String address) {
    _failures.remove(address);
    _blocked.remove(address);
  }
}

List<int> _identityMessage(String role, List<int> transcript) =>
    [...utf8.encode('MOST-identity-v3:$role'), ...transcript];

// Sends this device's identity and reads the other one's, both encrypted
// with a key of this session and signed over its transcript. Returns null
// when the connection ended or [active] turned false.
Future<PeerIdentity?> exchangeIdentity({
  required bool initiator,
  required SecretKey shared,
  required List<int> transcript,
  required DeviceIdentity own,
  required Future<String?> Function() nextLine,
  required void Function(String line) sendLine,
  required bool Function() active,
  Duration stepTimeout = handshakeStepTimeout,
}) async {
  final ownRole = initiator ? 'initiator' : 'responder';
  final otherRole = initiator ? 'responder' : 'initiator';
  final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32)
      .deriveKey(secretKey: shared, nonce: transcript, info: utf8.encode('identity-v3'));
  final cipher = AesGcm.with256bits();
  final signature = await own.sign(_identityMessage(ownRole, transcript));
  final payload = utf8.encode(jsonEncode({'key': base64Encode(own.publicKey), 'sig': base64Encode(signature)}));
  final box = await cipher.encrypt(payload, secretKey: key, aad: [...transcript, ...utf8.encode('identity:$ownRole')]);
  if (!active()) return null;
  sendLine('$identityPrefix${base64Encode(box.concatenation())}');

  final String? line;
  try {
    line = await nextLine().timeout(stepTimeout);
  } on TimeoutException {
    throw const FormatException('Handshake timeout');
  }
  if (line == null || !active()) return null;
  if (!line.startsWith(identityPrefix)) throw const FormatException('Invalid identity');
  final Map<String, dynamic> row;
  final List<int> peerKey, peerSignature;
  try {
    final sealed = SecretBox.fromConcatenation(base64Decode(line.substring(identityPrefix.length)),
        nonceLength: 12, macLength: 16);
    final clear = await cipher.decrypt(sealed, secretKey: key, aad: [...transcript, ...utf8.encode('identity:$otherRole')]);
    final decoded = jsonDecode(utf8.decode(clear));
    if (decoded is! Map<String, dynamic>) throw const FormatException('Invalid identity');
    row = decoded;
    final k = row['key'], s = row['sig'];
    if (k is! String || s is! String) throw const FormatException('Invalid identity');
    peerKey = base64Decode(k);
    peerSignature = base64Decode(s);
  } catch (_) {
    throw const FormatException('Invalid identity');
  }
  if (peerKey.length != 32 || peerSignature.length != 64 || _sameBytes(peerKey, own.publicKey)) {
    throw const FormatException('Invalid identity');
  }
  final valid = await Ed25519().verify(_identityMessage(otherRole, transcript),
      signature: Signature(peerSignature, publicKey: SimplePublicKey(peerKey, type: KeyPairType.ed25519)));
  if (!valid) throw const FormatException('Invalid identity');
  return PeerIdentity(base64Encode(peerKey), await identityFingerprint(peerKey));
}

// Shown with the code to compare: that the other device is trusted, a
// warning for a known name with another key, a trusted key that may belong to
// another device than the chosen one, or the choice to remember it.
class TrustNotice extends StatelessWidget {
  const TrustNotice({super.key, required this.english, required this.trusted, required this.warning,
    required this.fingerprint, required this.remember, required this.onRemember, this.chosen = '', this.knownAs});
  final bool english, trusted, warning, remember;
  final String? fingerprint;
  final ValueChanged<bool> onRemember;
  final String chosen;
  final String? knownAs; // the name of the trusted key, only while it is in doubt

  String t(String pl, String en) => english ? en : pl;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    Widget words(IconData icon, String title, String detail) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, size: 26),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 2),
        Text(detail, style: const TextStyle(fontSize: 14, height: 1.4)),
      ])),
    ]);
    final known = knownAs, same = known?.toLowerCase() == chosen.toLowerCase();
    // A name that another trusted device has stays with that one.
    final choice = !trusted && (known == null || !same && !warning);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (warning) ...[
        TileBox(color: riskRed, ink: Colors.white, padding: const EdgeInsets.all(16), child: words(
          Icons.gpp_maybe_outlined, t('Uwaga: inny klucz', 'Warning: a different key'),
          t('Urządzenie podaje nazwę zaufanego urządzenia, ale ma inny klucz. Porównaj kod bardzo uważnie albo odrzuć połączenie.',
            'This device uses the name of a trusted device but has another key. Compare the code very carefully or reject the connection.'))),
        const SizedBox(height: 10),
      ],
      if (trusted) PanelTile(padding: const EdgeInsets.all(16), child: words(
        Icons.verified_rounded, t('Zaufane urządzenie', 'Trusted device'),
        t('Tożsamość potwierdzona podpisem${fingerprint == null ? '' : ' ($fingerprint)'}. Jeśli drugie urządzenie prosi o kod, porównaj go tam.',
          'Identity confirmed by its signature${fingerprint == null ? '' : ' ($fingerprint)'}. If the other device asks for the code, compare it there.')))
      else if (known != null) PanelTile(padding: const EdgeInsets.all(16), child: words(
        Icons.help_outline_rounded, t('Czy to „$chosen”?', 'Is this “$chosen”?'), same
            ? t('Masz kilka zaufanych urządzeń o tej nazwie. Sprawdź, czy ten sam kod widać na tym, do którego wysyłasz. Nadaj im różne nazwy, żeby Flit nie musiał pytać.',
                'You have several trusted devices with this name. Check that the one you are sending to shows the same code. Give them different names, so that Flit need not ask.')
            : t('Flit zna to urządzenie pod nazwą „$known”. Sprawdź, czy ten sam kod widać na tym, do którego wysyłasz.',
                'Flit knows this device as “$known”. Check that the one you are sending to shows the same code.'))),
      if (choice && known != null) const SizedBox(height: 10),
      if (choice) PanelTile(
        key: const ValueKey('trust-remember'),
        padding: const EdgeInsets.fromLTRB(12, 10, 18, 10),
        onTap: () => onRemember(!remember),
        child: Row(children: [
          Checkbox(value: remember, onChanged: (value) => onRemember(value ?? false)),
          const SizedBox(width: 4),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t('Zapamiętaj to urządzenie', 'Remember this device'),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
            Text(t('Następnym razem połączysz się bez kodu.', 'Next time you connect without the code.'),
              style: TextStyle(color: look.muted, fontSize: 14, height: 1.35)),
          ])),
        ]),
      ),
    ]);
  }
}
