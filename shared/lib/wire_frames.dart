part of 'main.dart';

const binaryChunkBytes = 64 * 1024;
const _overhead = 12 + 16 + 8; // GCM nonce, tag and encrypted offset

class TransferFrame {
  TransferFrame(this.data, this.binary);
  final Uint8List data;
  final bool binary;

  String get text {
    if (binary) throw const FormatException('Expected text');
    return utf8.decode(data);
  }
}

// Legacy lines are Base64 and never begin with NUL. The new data-only
// frame begins with NUL and a big-endian size. No unbounded allocations.
Stream<TransferFrame> transferFrames(Stream<List<int>> input) async* {
  final header = Uint8List(5);
  final line = BytesBuilder();
  var headerUsed = 0, used = 0;
  Uint8List? payload;
  await for (final packet in input) {
    var i = 0;
    while (i < packet.length) {
      if (payload != null) {
        final n = min(payload.length - used, packet.length - i);
        payload.setRange(used, used + n, packet, i);
        used += n;
        i += n;
        if (used == payload.length) {
          yield TransferFrame(payload, true);
          used = 0;
          payload = null;
        }
      } else if (headerUsed != 0 || (line.isEmpty && packet[i] == 0)) {
        final n = min(5 - headerUsed, packet.length - i);
        header.setRange(headerUsed, headerUsed + n, packet, i);
        headerUsed += n;
        i += n;
        if (headerUsed == 5) {
          final length = ByteData.sublistView(header).getUint32(1);
          if (length <= _overhead || length > binaryChunkBytes + _overhead) {
            throw const FormatException('Invalid binary frame length');
          }
          payload = Uint8List(length);
          headerUsed = 0;
        }
      } else {
        final newline = packet.indexOf(10, i);
        final end = newline < 0 ? packet.length : newline;
        if (line.length + end - i > 48000) throw const FormatException('Text frame too large');
        line.add(packet.sublist(i, end));
        i = end;
        if (newline >= 0) {
          i++;
          yield TransferFrame(line.takeBytes(), false);
        }
      }
    }
  }
  if (line.isNotEmpty || headerUsed != 0 || payload != null) {
    throw const FormatException('Incomplete frame');
  }
}

Stream<String> boundedHandshakeLines(Stream<List<int>> input) =>
    transferFrames(input).map((frame) => frame.text);

Uint8List _encodeChunk(int offset, List<int> data) {
  if (offset < 0 || data.isEmpty || data.length > binaryChunkBytes) {
    throw const FormatException('Invalid chunk');
  }
  final plain = Uint8List(8 + data.length);
  ByteData.sublistView(plain).setUint64(0, offset);
  plain.setRange(8, plain.length, data);
  return plain;
}

// One native key per session direction. Preserve the v1 nonce, ciphertext,
// tag and authenticated sequence so existing peers can read the same frames.
class BinaryCipher {
  BinaryCipher(this._key);
  final SecretKey _key;
  final _algorithm = AesGcm.with256bits();
  late final Future<native.AesGcmSecretKey> _native = _import();

  Future<native.AesGcmSecretKey> _import() async =>
      native.AesGcmSecretKey.importRawKey(await _key.extractBytes());

  Future<Uint8List> packet(List<int> clear, List<int> aad) async {
    final nonce = _algorithm.newNonce();
    final sealed = await (await _native).encryptBytes(clear, nonce, additionalData: aad);
    final result = Uint8List(5 + nonce.length + sealed.length);
    ByteData.sublistView(result).setUint32(1, result.length - 5);
    result.setRange(5, 17, nonce);
    result.setRange(17, result.length, sealed);
    return result;
  }

  Future<List<int>> open(Uint8List data, List<int> aad) async {
    if (data.length <= _overhead || data.length > binaryChunkBytes + _overhead) {
      throw const FormatException('Invalid binary frame length');
    }
    return (await _native).decryptBytes(
      Uint8List.sublistView(data, 12), Uint8List.sublistView(data, 0, 12),
      additionalData: aad,
    );
  }
}

Map<String, dynamic> _decodeChunk(List<int> clear) {
  final bytes = clear is Uint8List ? clear : Uint8List.fromList(clear);
  if (bytes.length <= 8 || bytes.length > binaryChunkBytes + 8) {
    throw const FormatException('Invalid chunk');
  }
  return <String, dynamic>{
    'type': 'chunk',
    'offset': ByteData.sublistView(bytes).getUint64(0),
    'data': Uint8List.sublistView(bytes, 8),
  };
}
