part of 'main.dart';

class TransferEntry {
  const TransferEntry(this.filename, this.bytes, this.received, this.at, {this.device = ''});
  final String filename;
  final int bytes;
  final bool received;
  final DateTime at;
  // The other device's name; empty in entries from before GUI 3.0.
  final String device;

  String encode() => jsonEncode([filename, bytes, received ? "received" : "sent", at.toUtc().toIso8601String(),
    if (device.isNotEmpty) device]);

  static TransferEntry? decode(String raw) {
    try {
      final row = jsonDecode(raw);
      if (row is! List || row.length < 4 || row.length > 5) return null;
      final name = row[0], size = row[1], received = row[2], time = row[3];
      if (name is! String || !validTransferName(name) ||
          size is! int || !validTransferSize(size) ||
          (received != "sent" && received != "received") || time is! String) {
        return null;
      }
      final device = row.length == 5 ? row[4] : '';
      return TransferEntry(name, size, received == "received", DateTime.parse(time).toLocal(),
          device: device is String && validDeviceLabel(device) ? device : '');
    } on FormatException {
      return null;
    }
  }
}
