part of 'main.dart';

class TransferEntry {
  const TransferEntry(this.filename, this.bytes, this.received, this.at);
  final String filename;
  final int bytes;
  final bool received;
  final DateTime at;

  String encode() => jsonEncode([filename, bytes, received, at.toUtc().toIso8601String()]);

  static TransferEntry? decode(String raw) {
    try {
      final row = jsonDecode(raw);
      if (row is! List || row.length != 4) return null;
      final name = row[0], size = row[1], received = row[2], time = row[3];
      if (name is! String || !validTransferName(name) ||
          size is! int || !validTransferSize(size) ||
          received is! bool || time is! String) {
        return null;
      }
      return TransferEntry(name, size, received, DateTime.parse(time).toLocal());
    } on FormatException {
      return null;
    }
  }
}
