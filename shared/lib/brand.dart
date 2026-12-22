part of 'main.dart';

// The name people see, and the logo, one copy for both apps.
//
// The app was called MOST until 0.1.28 / 0.3.30. Only what is seen changed.
// These keep the old name on purpose, because installed apps and older
// versions depend on them: the package and channel ids (pl.majestic.most),
// the protocol texts (MOST3-, MOST-...-v3, most://, most-discovery-1), the
// settings and MOST-xxxx folders, most.exe, and the release feed with its
// file names (MOST-Website, MOST-Windows-..., MOST-Android-...).
const appName = 'Flit';

const brandOrange = Color(0xffff793d);
const brandInk = Color(0xff1b1d25);

// The wing. On a light background it sits on the dark tile of the app icon;
// on a dark one it stands alone, because the tile would disappear.
class BrandMark extends StatelessWidget {
  const BrandMark(this.size, {super.key});
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _WingPainter(tile: Theme.of(context).brightness == Brightness.light),
  );
}

class _WingPainter extends CustomPainter {
  const _WingPainter({required this.tile});
  final bool tile;

  static final _wing = Path()
    ..moveTo(12, 53)
    ..cubicTo(10, 28, 26, 12, 54, 11)
    ..cubicTo(52, 21, 45, 27, 35, 28.5)
    ..cubicTo(40, 28.5, 43, 28, 46, 27)
    ..cubicTo(43, 36, 36, 40.5, 27, 41.5)
    ..cubicTo(31, 41.8, 33, 41.5, 36, 41)
    ..cubicTo(32, 48.5, 22, 50, 12, 53)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 64);
    if (tile) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 64, 64), const Radius.circular(15)),
        Paint()..color = brandInk,
      );
    }
    // The wing is centred at 33, 32 and 42 wide.
    canvas
      ..translate(32, 32)
      ..scale(tile ? .92 : 1.36)
      ..translate(-33, -32)
      ..drawPath(_wing, Paint()..color = brandOrange);
  }

  @override
  bool shouldRepaint(_WingPainter old) => old.tile != tile;
}

// The name as drawn in the logo: DM Sans Bold outlines (SIL Open Font
// License), with an orange dot on the i.
class BrandWord extends StatelessWidget {
  const BrandWord(this.height, {super.key});
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    label: appName,
    child: CustomPaint(
      size: Size(height * _WordPainter.width / _WordPainter.height, height),
      painter: _WordPainter(Theme.of(context).colorScheme.onSurface),
    ),
  );
}

class _WordPainter extends CustomPainter {
  const _WordPainter(this.ink);
  final Color ink;
  static const width = 122.5, height = 72.5;

  static final _letters = Path()
    ..moveTo(6.9, 72.5)..lineTo(6.9, 17.6)..quadraticBezierTo(6.9, 11.3, 9, 7.6)
    ..quadraticBezierTo(11.2, 3.9, 15.1, 2.2)..quadraticBezierTo(19, 0.5, 24.3, 0.5)
    ..lineTo(30.5, 0.5)..lineTo(30.5, 12)..lineTo(26.4, 12)
    ..quadraticBezierTo(23.2, 12, 21.8, 13.3)..quadraticBezierTo(20.4, 14.5, 20.4, 17.6)
    ..lineTo(20.4, 72.5)..close()..moveTo(0, 33.4)..lineTo(0, 22.1)..lineTo(31.3, 22.1)
    ..lineTo(31.3, 33.4)..close()..moveTo(40.2, 72.5)..lineTo(40.2, 0.5)..lineTo(53.7, 0.5)
    ..lineTo(53.7, 72.5)..close()..moveTo(65.4, 72.5)..lineTo(65.4, 22.1)..lineTo(78.9, 22.1)
    ..lineTo(78.9, 72.5)..close()..moveTo(113.3, 72.5)
    ..quadraticBezierTo(108, 72.5, 104.1, 70.8)..quadraticBezierTo(100.1, 69.2, 97.9, 65.3)
    ..quadraticBezierTo(95.7, 61.5, 95.7, 54.8)..lineTo(95.7, 33.4)..lineTo(87.1, 33.4)
    ..lineTo(87.1, 22.1)..lineTo(95.7, 22.1)..lineTo(97.2, 8.4)..lineTo(109.2, 8.4)
    ..lineTo(109.2, 22.1)..lineTo(122.5, 22.1)..lineTo(122.5, 33.4)..lineTo(109.2, 33.4)
    ..lineTo(109.2, 55)..quadraticBezierTo(109.2, 58.4, 110.7, 59.7)
    ..quadraticBezierTo(112.2, 61, 115.8, 61)..lineTo(122.4, 61)..lineTo(122.4, 72.5)..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.height / height)
      ..drawPath(_letters, Paint()..color = ink)
      ..drawCircle(const Offset(72.2, 7.8), 7.8, Paint()..color = brandOrange);
  }

  @override
  bool shouldRepaint(_WordPainter old) => old.ink != ink;
}
