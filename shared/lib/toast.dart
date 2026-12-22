part of 'main.dart';

// In-app notices in the MOST style: a floating card centred at the bottom of
// the window, with an icon that tells success, warning and error apart.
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

SnackBar mostToast(BuildContext context, String text, {required bool light, required Color accent,
    ToastKind? kind, String? actionLabel, VoidCallback? onAction}) {
  final type = kind ?? toastKind(text);
  final tone = switch (type) {
    ToastKind.success => light ? const Color(0xff1f7a4d) : const Color(0xff6fd6a1),
    ToastKind.warning => light ? const Color(0xffa15c00) : const Color(0xffffc46b),
    ToastKind.error => light ? const Color(0xffc4313a) : const Color(0xffff6b70),
    ToastKind.info => accent,
  };
  final icon = switch (type) {
    ToastKind.success => Icons.check_rounded,
    ToastKind.warning => Icons.priority_high_rounded,
    ToastKind.error => Icons.close_rounded,
    ToastKind.info => Icons.info_outline_rounded,
  };
  final panel = light ? Colors.white : const Color(0xff202228);
  final ink = light ? const Color(0xff17181c) : const Color(0xfff4f2ee);
  final screen = MediaQuery.sizeOf(context).width;
  return SnackBar(
    behavior: SnackBarBehavior.floating,
    width: min(440.0, screen - 32),
    elevation: 10,
    backgroundColor: panel,
    duration: Duration(milliseconds: type == ToastKind.error ? 5200 : 3600),
    padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: tone.withValues(alpha: .45))),
    content: Row(children: [
      Container(
        width: 30, height: 30,
        decoration: BoxDecoration(color: tone.withValues(alpha: .15), shape: BoxShape.circle),
        child: Icon(icon, size: 18, color: tone)),
      const SizedBox(width: 12),
      Expanded(child: Text(text, style: TextStyle(color: ink, fontSize: 14, height: 1.35, fontWeight: FontWeight.w500))),
    ]),
    action: actionLabel == null ? null : SnackBarAction(label: actionLabel, textColor: accent, onPressed: onAction ?? () {}),
  );
}
