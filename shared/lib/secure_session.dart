part of 'main.dart';

// The encrypted session after the key exchange (handshake.dart) and the
// identity exchange (trust.dart). Shared by Windows and Android, so the
// security-critical code exists once.
//
// Approval: "approve:<role>", encrypted with the session's approval key and
// bound to the transcript. A device that scanned the other one's QR code adds
// ":qr:<HMAC>", proof that it knows the QR's one-time token (see below).
//
// Frames: AES-256-GCM with one key per direction ("transfer-v1:<role>"). Every
// frame is authenticated with the transcript, the sender's role and its
// sequence number, so a frame cannot be replayed, reordered, reflected back
// or moved into another session.

class ApprovalResult {
  const ApprovalResult({this.qrToken});
  // The QR token that the other device proved, or null for a plain approval.
  final List<int>? qrToken;
  bool get viaQr => qrToken != null;
}

class SecureSession {
  SecureSession._(this.transcript, this.ownRole, this.otherRole, this._approval, this._tx, this._rx)
      : _fastTx = BinaryCipher(_tx), _fastRx = BinaryCipher(_rx);

  static Future<SecureSession> start(HandshakeKeys keys, {required bool initiator}) async {
    final ownRole = initiator ? 'initiator' : 'responder';
    final otherRole = initiator ? 'responder' : 'initiator';
    final kdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    Future<SecretKey> derive(String info) =>
        kdf.deriveKey(secretKey: keys.shared, nonce: keys.transcript, info: utf8.encode(info));
    return SecureSession._(keys.transcript, ownRole, otherRole,
        await derive('approval'), await derive('transfer-v1:$ownRole'), await derive('transfer-v1:$otherRole'));
  }

  final List<int> transcript;
  final String ownRole, otherRole;
  final SecretKey _approval, _tx, _rx;
  final BinaryCipher _fastTx, _fastRx;
  final _cipher = AesGcm.with256bits();
  int _txSequence = 0, _rxSequence = 0;

  // One line (Base64, no line end) that approves this session.
  Future<String> approvalLine({List<int>? qrToken}) async {
    var text = 'approve:$ownRole';
    if (qrToken != null) text += ':qr:${base64Encode(await qrProof(qrToken, transcript, ownRole))}';
    final box = await _cipher.encrypt(utf8.encode(text), secretKey: _approval, aad: transcript);
    return base64Encode(box.concatenation());
  }

  // Reads the other device's approval. [qrTokens] are the tokens of the QR
  // codes this device shows. Throws 'Invalid approval', or 'QR expired' when
  // the other device proved a token that is no longer valid.
  Future<ApprovalResult> readApproval(TransferFrame frame, {Iterable<List<int>> qrTokens = const []}) async {
    if (frame.binary || frame.data.length > 512) throw const FormatException('Approval frame too large');
    final String text;
    try {
      final box = SecretBox.fromConcatenation(base64Decode(frame.text), nonceLength: 12, macLength: 16);
      text = utf8.decode(await _cipher.decrypt(box, secretKey: _approval, aad: transcript));
    } catch (_) {
      throw const FormatException('Invalid approval');
    }
    if (text == 'approve:$otherRole') return const ApprovalResult();
    final prefix = 'approve:$otherRole:qr:';
    if (!text.startsWith(prefix)) throw const FormatException('Invalid approval');
    final List<int> proof;
    try {
      proof = base64Decode(text.substring(prefix.length));
    } on FormatException {
      throw const FormatException('Invalid approval');
    }
    for (final token in qrTokens) {
      if (_sameBytes(await qrProof(token, transcript, otherRole), proof)) return ApprovalResult(qrToken: token);
    }
    throw const FormatException('QR expired');
  }

  List<int> _aad(String role, int sequence, bool binary) => [
    ...transcript, ...utf8.encode('transfer-v1:$role:$sequence'),
    if (binary) ...utf8.encode(':binary64'),
  ];

  // The bytes that carry [message] on the wire: a binary frame for a chunk
  // when [binaryChunks] is on, otherwise one Base64 line. Call in send order.
  Future<List<int>> seal(Map<String, dynamic> message, {required bool binaryChunks}) async {
    final sequence = _txSequence++;
    final binary = binaryChunks && message['type'] == 'chunk';
    final body = binary
        ? _encodeChunk(message['offset'] as int, message['data'] as List<int>)
        : utf8.encode(jsonEncode(message));
    final aad = _aad(ownRole, sequence, binary);
    if (binary) return _fastTx.packet(body, aad);
    final box = await _cipher.encrypt(body, secretKey: _tx, aad: aad);
    return utf8.encode('${base64Encode(box.concatenation())}\n');
  }

  // The next message from the other device. Throws on anything that was not
  // sealed by it for this place in this session.
  Future<Map<String, dynamic>> open(TransferFrame frame) async {
    final aad = _aad(otherRole, _rxSequence++, frame.binary);
    final List<int> clear;
    if (frame.binary) {
      clear = await _fastRx.open(frame.data, aad);
      return _decodeChunk(clear);
    }
    clear = await _cipher.decrypt(
        SecretBox.fromConcatenation(base64Decode(frame.text), nonceLength: 12, macLength: 16),
        secretKey: _rx, aad: aad);
    final message = jsonDecode(utf8.decode(clear));
    if (message is! Map<String, dynamic>) throw const FormatException('Invalid message');
    return message;
  }
}

// ---------------------------------------------------------------------------
// Pairing by QR code.
//
// The QR code of a device carries its address, its identity key and a random
// one-time token: most://connect/<IPv4>?k=<key>&t=<token>. The device that
// scans it connects, checks that the other side signs with that very key
// (else it stops: someone is in the middle) and proves that it saw the QR by
// an HMAC of the session transcript with the token. Only someone who saw the
// screen knows the token, and the proof is good for this session only, so
// both devices approve without comparing the code and remember each other.
// A token is valid for 10 minutes and for one connection.

const pairingPrefix = 'most://connect/';

class PairingCode {
  const PairingCode(this.address, {this.key, this.token});
  final String address;
  final List<int>? key, token;
  bool get verifiable => key != null && token != null;
}

bool _pairingAddress(String raw) {
  final address = InternetAddress.tryParse(raw);
  if (address == null || address.type != InternetAddressType.IPv4 || address.address != raw) return false;
  final b = address.rawAddress;
  return b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
      (b[0] == 192 && b[1] == 168) || (b[0] == 169 && b[1] == 254);
}

String _base64Url(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int>? _fromBase64Url(String? value, int length) {
  if (value == null || value.isEmpty || value.length > 64) return null;
  try {
    final bytes = base64Url.decode(base64Url.normalize(value));
    return bytes.length == length ? bytes : null;
  } on FormatException {
    return null;
  }
}

// The text of a QR code for [address], or null for an address that is not a
// private IPv4 address. Without [key] and [token] it is the older form.
String? pairingQrText(String address, {List<int>? key, List<int>? token}) {
  if (!_pairingAddress(address)) return null;
  if (key == null || token == null) return '$pairingPrefix$address';
  return '$pairingPrefix$address?k=${_base64Url(key)}&t=${_base64Url(token)}';
}

PairingCode? parsePairingQr(String value) {
  if (!value.startsWith(pairingPrefix) || value.length > 256) return null;
  final rest = value.substring(pairingPrefix.length);
  final split = rest.indexOf('?');
  final address = split < 0 ? rest : rest.substring(0, split);
  if (!_pairingAddress(address)) return null;
  if (split < 0) return PairingCode(address);
  final Map<String, String> query;
  try {
    query = Uri.splitQueryString(rest.substring(split + 1));
  } catch (_) {
    return null;
  }
  final key = _fromBase64Url(query['k'], 32), token = _fromBase64Url(query['t'], 16);
  // Both or neither, and nothing else: a half-filled or damaged code is no pairing code.
  if (query.isEmpty || key == null || token == null || query.length != 2) return null;
  return PairingCode(address, key: key, token: token);
}

Future<List<int>> qrProof(List<int> token, List<int> transcript, String role) async =>
    (await Hmac.sha256().calculateMac([...utf8.encode('MOST-qr-v1:$role'), ...transcript],
        secretKey: SecretKey(token))).bytes;

class PairingTokens {
  static const lifetime = Duration(minutes: 10);
  // The code on screen changes earlier than its token expires, so a code
  // scanned in the last moment still works.
  static const shownFor = Duration(minutes: 8);
  final _tokens = <(List<int>, DateTime)>[];

  bool _within(DateTime created, DateTime now, Duration limit) {
    final age = now.difference(created);
    // A clock set back does not make a token last longer.
    return !age.isNegative && age < limit;
  }

  // The token for the QR code shown now; a new one after [shownFor] or use.
  List<int> current(DateTime now) {
    _tokens.removeWhere((entry) => !_within(entry.$2, now, lifetime));
    if (_tokens.isNotEmpty && _within(_tokens.last.$2, now, shownFor)) return _tokens.last.$1;
    final random = Random.secure();
    final token = List<int>.generate(16, (_) => random.nextInt(256));
    _tokens.add((token, now));
    return token;
  }

  // How long the code from [current] stays on screen from [now].
  Duration refreshIn(DateTime now) {
    if (_tokens.isEmpty) return Duration.zero;
    final left = shownFor - now.difference(_tokens.last.$2);
    return left.isNegative ? Duration.zero : left;
  }

  Iterable<List<int>> valid(DateTime now) =>
      [for (final (token, created) in _tokens) if (_within(created, now, lifetime)) token];

  void consume(List<int> token) => _tokens.removeWhere((entry) => _sameBytes(entry.$1, token));
}
