import 'package:flutter/material.dart';

// An optional hint for the device list. Never use UDP metadata to authorise
// a connection, construct a file path or fetch an image.
class PhoneProfile {
  const PhoneProfile(this.model);
  final String model;

  static String clean(Object? input) {
    if (input is! String || input.length > 96 ||
        RegExp(r'[\x00-\x1f\x7f-\x9f\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff]').hasMatch(input)) {
      return '';
    }
    final text = input.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.isEmpty || text.length > 64 ||
        const {'unknown', 'null', 'undefined'}.contains(text.toLowerCase())) {
      return '';
    }
    return text;
  }

  static String hardware(Object? maker, Object? product) {
    final brand = clean(maker);
    final model = clean(product);
    if (model.isEmpty || brand.isEmpty ||
        model.toLowerCase().startsWith(brand.toLowerCase())) {
      return model;
    }
    final full = '$brand $model';
    return full.length <= 64 ? full : model;
  }

  static PhoneProfile? parse(Map packet) {
    if (packet['device'] != 'android') return null;
    return PhoneProfile(clean(packet['model']));
  }

  Map<String, String> packet() {
    final label = clean(model);
    return {'device': 'android', if (label.isNotEmpty) 'model': label};
  }
}

// A single local icon for every phone, drawn in the style of the computer
// illustration (dark frame, lit screen with layered hills). The model is
// shown separately.
class PhoneIcon extends StatelessWidget {
  const PhoneIcon({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(size * .62, size),
    painter: const PhonePainter(),
  );
}

class PhonePainter extends CustomPainter {
  const PhonePainter();

  @override
  void paint(Canvas canvas, Size size) {
    // Designed on a 62 x 100 grid.
    canvas.scale(size.width / 62, size.height / 100);
    final metal = Paint()..color = const Color(0xff858997);
    final body = RRect.fromRectAndRadius(const Rect.fromLTWH(4, 2, 54, 96), const Radius.circular(10));
    canvas.drawRRect(body, Paint()..color = const Color(0xff17171b));
    canvas.drawRRect(body, Paint()..color = metal.color..style = PaintingStyle.stroke..strokeWidth = 1.2);
    // Side buttons.
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(57.5, 22, 2.5, 12), const Radius.circular(1)), metal);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(57.5, 38, 2.5, 8), const Radius.circular(1)), metal);
    const screen = Rect.fromLTWH(8, 11, 46, 79);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(screen, const Radius.circular(5)));
    const colors = [Color(0xff27283e), Color(0xffbab8f1), Color(0xff817fb3), Color(0xff4a486c), Color(0xff262439)];
    canvas.drawRect(screen, Paint()..shader = const LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xff27283e), Color(0xffbab8f1)],
    ).createShader(screen));
    for (var i = 1; i < 5; i++) {
      final h = screen.top + screen.height * (.36 + i * .1);
      canvas.drawPath(Path()
        ..moveTo(screen.left, h)
        ..cubicTo(screen.left + screen.width * .39, h - 30, screen.left + screen.width * .59, h + 26, screen.right, h - 12)
        ..lineTo(screen.right, screen.bottom)..lineTo(screen.left, screen.bottom)..close(), Paint()..color = colors[i]);
    }
    canvas.restore();
    // Camera notch.
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(24, 5.5, 14, 2.5), const Radius.circular(1.25)), metal);
  }

  @override
  bool shouldRepaint(PhonePainter oldDelegate) => false;
}
