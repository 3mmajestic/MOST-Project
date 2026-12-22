part of 'main.dart';

List<(String, int)> parseManifest(Object? data, int count, String name, int size) {
  if (data is! List || count < 2 || count > 100 || data.length != count) return [];
  final rows = <(String,int)>[];
  for (final item in data) {
    if (item is! List || item.length != 2) return [];
    final title = item[0], bytes = item[1];
    if (title is! String || !validTransferName(title) || bytes is! int || !validTransferSize(bytes)) return [];
    rows.add((title, bytes));
  }
  if (rows.first != (name, size) || utf8.encode(jsonEncode(data)).length >= 18000) return [];
  return List.unmodifiable(rows);
}

// A decision covers only the ordered list shown on the first offer.
// The object is discarded on reset, rejection or a mismatched next offer.
class QueueConsent {
  const QueueConsent(this.rows, this.folder, {this.position = 1});
  final List<(String, int)> rows;
  final String folder;
  final int position;
  bool get hasNext => position < rows.length;

  QueueConsent? advance(Map<String, dynamic> offer, String name, int size) {
    final count = offer['count'], index = offer['index'];
    if (!hasNext || reviewExtension(name) != null || offer['repeat'] != true || offer.containsKey('manifest') ||
        count is! int || index is! int || count != rows.length ||
        index != position + 1 || rows[position] != (name, size)) {
      return null;
    }
    return QueueConsent(rows, folder, position: index);
  }
}

extension QueueDecisions on MostHomeState {
  bool get waitingForQueue => canContinue && consent != null;

  void forgetQueue() {
    consent = null;
    manifest = const [];
    acceptGroup = false;
  }

  void finishQueueItem(Socket client) {
    transferTimer?.cancel();
    transferPhase = 'done';
    final pending = consent;
    if (pending == null || !pending.hasNext) {
      forgetQueue();
      return;
    }
    // A sender may pause between files. Expiry restores manual approval
    // without disconnecting the verified session or removing saved files.
    transferTimer = Timer(const Duration(minutes: 2), () {
      if (mounted && identical(connection, client) &&
          identical(consent, pending) && waitingForQueue) {
        update(forgetQueue);
      }
    });
  }
}
