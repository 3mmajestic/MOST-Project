part of 'main.dart';

// Key exchange, version 3 (MOST 0.1.27 / 0.3.29 and later). Version 2
// (0.1.24 / 0.3.26) had the same commitment; version 3 adds the signed
// device identity of trust.dart right after it.
//
// Version 1 sent both public keys at once. A man in the middle could then
// try many keys of its own until the two 16-character codes matched: about
// 2^32 attempts (a birthday search), within the 90 seconds of verification.
//
// Since version 2 a commitment comes first, as in ZRTP or Bluetooth pairing:
//   initiator → MOST3-commit SHA-256("MOST-commit-v3" ‖ initiator key)
//   responder → MOST3-key    responder key
//   initiator → MOST3-key    initiator key (must match the commitment)
// Every key is fixed before the other side's key is known, so a man in the
// middle gets a single try per connection: a 1 in 2^64 chance.
//
// Peers with the version 1 or 2 exchange are told to update instead of
// failing with a generic protocol error.

const handshakeCommitPrefix = 'MOST3-commit ';
const handshakeKeyPrefix = 'MOST3-key ';
// No step of the exchange may take longer than this; a peer that connects
// and stays silent must not hold the only connection slot for 90 seconds.
const handshakeStepTimeout = Duration(seconds: 15);

class HandshakeKeys {
  HandshakeKeys(this.shared, this.transcript, this.code);
  final SecretKey shared;
  final List<int> transcript;
  // 16 hexadecimal characters that both people compare.
  final String code;
}

Future<List<int>> keyCommitment(List<int> publicKey) async =>
    (await Sha256().hash([...utf8.encode('MOST-commit-v3'), ...publicKey])).bytes;

// Reads one version 3 line. A bare Base64 key is a version 1 peer and a
// MOST2- line a version 2 peer.
Uint8List parseHandshakeLine(String line, String prefix) {
  if (!line.startsWith(prefix)) {
    if (line.startsWith('MOST2-')) throw const FormatException('Old peer');
    if (!line.startsWith('MOST3-')) {
      try {
        if (base64Decode(line.trim()).length == 32) throw const FormatException('Old peer');
      } on FormatException catch (error) {
        if (error.message == 'Old peer') rethrow;
      }
    }
    throw const FormatException('Invalid handshake');
  }
  final Uint8List bytes;
  try {
    bytes = base64Decode(line.substring(prefix.length));
  } on FormatException {
    throw const FormatException('Invalid handshake');
  }
  if (bytes.length != 32) throw const FormatException('Invalid public key');
  return bytes;
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

String verificationCodeFrom(List<int> bytes) =>
    bytes.take(8).map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();

// Runs the exchange over text lines. [nextLine] returns null when the
// connection ended. Returns null when [active] turned false meanwhile.
Future<HandshakeKeys?> exchangeKeys({
  required bool initiator,
  required Future<String?> Function() nextLine,
  required void Function(String line) sendLine,
  required bool Function() active,
  Duration stepTimeout = handshakeStepTimeout,
}) async {
  Future<String?> next() async {
    try {
      return await nextLine().timeout(stepTimeout);
    } on TimeoutException {
      throw const FormatException('Handshake timeout');
    }
  }

  final algorithm = X25519();
  final pair = await algorithm.newKeyPair();
  final own = (await pair.extractPublicKey()).bytes;
  if (!active()) return null;
  final List<int> commitment, initiatorKey, responderKey;
  if (initiator) {
    commitment = await keyCommitment(own);
    if (!active()) return null;
    sendLine('$handshakeCommitPrefix${base64Encode(commitment)}');
    final line = await next();
    if (line == null || !active()) return null;
    responderKey = parseHandshakeLine(line, handshakeKeyPrefix);
    initiatorKey = own;
    sendLine('$handshakeKeyPrefix${base64Encode(own)}');
  } else {
    final first = await next();
    if (first == null || !active()) return null;
    commitment = parseHandshakeLine(first, handshakeCommitPrefix);
    sendLine('$handshakeKeyPrefix${base64Encode(own)}');
    final line = await next();
    if (line == null || !active()) return null;
    initiatorKey = parseHandshakeLine(line, handshakeKeyPrefix);
    if (!_sameBytes(await keyCommitment(initiatorKey), commitment)) {
      throw const FormatException('Invalid commitment');
    }
    responderKey = own;
  }
  final remote = initiator ? responderKey : initiatorKey;
  if (_sameBytes(remote, own)) throw const FormatException('Invalid public key');
  final shared = await algorithm.sharedSecretKey(
    keyPair: pair, remotePublicKey: SimplePublicKey(remote, type: KeyPairType.x25519));
  if (!usableSharedSecret(await shared.extractBytes())) {
    throw const FormatException('Invalid public key');
  }
  final transcript = <int>[
    ...utf8.encode('MOST-handshake-v3'), ...commitment, ...initiatorKey, ...responderKey,
  ];
  final sas = await Hkdf(hmac: Hmac.sha256(), outputLength: 32)
      .deriveKey(secretKey: shared, nonce: transcript, info: utf8.encode('verification'));
  return HandshakeKeys(shared, transcript, verificationCodeFrom(await sas.extractBytes()));
}
