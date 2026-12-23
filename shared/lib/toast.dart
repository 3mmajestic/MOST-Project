part of 'main.dart';

// In-app notices: a floating tile centred at the bottom of the window, with an
// icon that tells success, warning and error apart.
// Shared by Windows and Android.
enum ToastKind { info, success, warning, error }

const _errorWords = ['nie udało', 'nie można', 'nie zapisano', 'błąd', 'niedozwolon', 'niedostępn', 'odrzuc',
  'could not', 'failed', 'error', 'unavailable', 'not allowed', 'declined', 'rejected'];
const _successWords = ['skopiowano', 'zmieniono', 'zaktualizowano', 'usunięto', 'zapisano', 'gotowe', 'wysłany',
  'copied', 'updated', 'deleted', 'saved', 'done', 'text sent'];
const _warningWords = ['poczekaj', 'najpierw', 'zakończ', 'sprawdź', 'podaj', 'pominięto', 'rozłączono', 'przerwan', 'anulowano',
  'wait', 'first', 'check', 'use 1', 'skipped', 'disconnected', 'interrupted', 'cancelled'];

ToastKind toastKind(String text) {
  final value = text.toLowerCase();
  if (_errorWords.any(value.contains)) return ToastKind.error;
  if (_warningWords.any(value.contains)) return ToastKind.warning;
  if (_successWords.any(value.contains)) return ToastKind.success;
  return ToastKind.info;
}

SnackBar mostToast(BuildContext context, String text, {required Look look,
    ToastKind? kind, String? actionLabel, VoidCallback? onAction}) {
  final type = kind ?? toastKind(text);
  final tone = switch (type) {
    ToastKind.success => look.good,
    ToastKind.warning => look.warn,
    ToastKind.error => look.bad,
    ToastKind.info => look.accent,
  };
  final icon = switch (type) {
    ToastKind.success => Icons.check_rounded,
    ToastKind.warning => Icons.priority_high_rounded,
    ToastKind.error => Icons.close_rounded,
    ToastKind.info => Icons.info_outline_rounded,
  };
  return SnackBar(
    behavior: SnackBarBehavior.floating,
    width: min(460.0, MediaQuery.sizeOf(context).width - 24),
    elevation: 12,
    // Lighter than the quiet tiles it can lie on.
    backgroundColor: look.inner,
    duration: Duration(milliseconds: type == ToastKind.error ? 5200 : 3600),
    padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    content: Row(children: [
      Container(
        width: 34, height: 34,
        decoration: BoxDecoration(color: tone, borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, size: 20, color: look.light ? Colors.white : tileInk)),
      const SizedBox(width: 12),
      Expanded(child: Text(text, style: TextStyle(color: look.ink, fontFamily: textFont, fontSize: 14.5,
        height: 1.35, fontWeight: FontWeight.w500))),
    ]),
    action: actionLabel == null ? null : SnackBarAction(label: actionLabel, textColor: look.accent, onPressed: onAction ?? () {}),
  );
}
