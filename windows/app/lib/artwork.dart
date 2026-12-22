part of 'main.dart';

class _BrandMark extends StatelessWidget {
  const _BrandMark(this.size);
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size), painter: const _LogoPainter(),
  );
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 64);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 64, 64), const Radius.circular(15)),
      Paint()..color = const Color(0xffff793d),
    );
    final arrows = Path()
      ..moveTo(13, 23)..lineTo(50, 23)..lineTo(40, 13)
      ..moveTo(50, 23)..lineTo(40, 33)
      ..moveTo(51, 41)..lineTo(14, 41)..lineTo(24, 31)
      ..moveTo(14, 41)..lineTo(24, 51);
    canvas.drawPath(arrows, Paint()
      ..color = const Color(0xff16110e)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round);
  }
  @override
  bool shouldRepaint(_LogoPainter oldDelegate) => false;
}

class _Flow extends StatefulWidget {
  const _Flow({required this.animate, required this.child});
  final bool animate;
  final Widget child;

  @override
  State<_Flow> createState() => _FlowState();
}

class _FlowState extends State<_Flow> with SingleTickerProviderStateMixin {
  late final AnimationController cycle = AnimationController(
    vsync: this, duration: const Duration(seconds: 9),
  );
  void syncMotion() {
    if (widget.animate && !MediaQuery.disableAnimationsOf(context)) {
      if (!cycle.isAnimating) cycle.repeat();
    } else {
      cycle.stop();
    }
  }
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncMotion();
  }
  @override
  void didUpdateWidget(_Flow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) syncMotion();
  }
  @override
  void dispose() {
    cycle.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: Stack(alignment: Alignment.center, children: [
      Positioned.fill(child: RepaintBoundary(
        child: CustomPaint(painter: _Waves(cycle)),
      )),
      widget.child,
    ]),
  );
}

class _Waves extends CustomPainter {
  _Waves(this.cycle) : super(repaint: cycle);
  final Animation<double> cycle;
  @override
  void paint(Canvas canvas, Size size) {
    final t = cycle.value * 2 * pi;
    final w = size.width, h = size.height;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..shader = const LinearGradient(colors: [
        Color(0x99ff813d), Color(0x09ff9252), Color(0x09ff9252), Color(0x99ff813d),
      ], stops: [0, .35, .65, 1]).createShader(Offset.zero & size);
    for (var i = 0; i < 24; i++) {
      final j = i / 23;
      final a = sin(t + j * 2) * .14;
      final b = cos(t - j * 1.6) * .13;
      final curve = Path()
        ..moveTo(-5, h * (.29 + j * .44 + a))
        ..cubicTo(w * .19, h * (.73 - j * .61 + b), w * .26, h * (.13 + j * .75), w * .49, h * .54)
        ..cubicTo(w * .75, h * (.94 - j * .77), w * .82, h * (.03 + j * .98 + a), w + 5, h * (.13 + j * .7 + b));
      canvas.drawPath(curve, paint);
    }
    final outline = Path()..addRRect(RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(1), const Radius.circular(20),
    ));
    final edge = Paint()..color = const Color(0xbbcf7845)..style = PaintingStyle.stroke..strokeWidth = 1.3;
    for (final m in outline.computeMetrics()) {
      for (double d = 0; d < m.length; d += 14) {
        canvas.drawPath(m.extractPath(d, d + 7), edge);
      }
    }
  }
  @override
  bool shouldRepaint(_Waves oldDelegate) => cycle != oldDelegate.cycle;
}

class _FolderPainter extends CustomPainter {
  const _FolderPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 140, size.height / 120);
    canvas.translate(70, 60);
    canvas.rotate(-.11);
    canvas.translate(-70, -60);
    final back = Path()
      ..moveTo(10, 35)..quadraticBezierTo(10, 25, 20, 25)..lineTo(51, 25)
      ..lineTo(65, 36)..lineTo(120, 36)..quadraticBezierTo(128, 36, 128, 45)
      ..lineTo(125, 96)..lineTo(14, 96)..close();
    canvas.drawShadow(back, const Color(0x9938190d), 8, false);
    canvas.drawPath(back, Paint()..color = const Color(0xffec6a28));
    for (final left in [true, false]) {
      canvas.save();
      canvas.translate(left ? 63 : 79, 52);
      canvas.rotate(left ? -.16 : .23);
      canvas.drawRRect(RRect.fromRectAndRadius(
        const Rect.fromLTWH(-37, -36, 74, 72), const Radius.circular(6)),
        Paint()..color = left ? const Color(0xffffd6b1) : const Color(0xfffff6ed));
      canvas.restore();
    }
    final front = Path()
      ..moveTo(14, 55)..quadraticBezierTo(15, 46, 24, 46)
      ..lineTo(124, 46)..quadraticBezierTo(133, 46, 132, 55)
      ..lineTo(126, 97)..quadraticBezierTo(125, 105, 115, 105)
      ..lineTo(22, 105)..quadraticBezierTo(12, 105, 13, 96)..close();
    canvas.drawPath(front, Paint()..shader = const LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xffffc58d), Color(0xffff7437)],
    ).createShader(front.getBounds()));
    canvas.drawPath(Path()..moveTo(71, 88)..lineTo(71, 62)..lineTo(59, 74)
      ..moveTo(71, 62)..lineTo(83, 74), Paint()
      ..color = const Color(0xfffff8ef)..style = PaintingStyle.stroke
      ..strokeWidth = 6..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
  }
  @override
  bool shouldRepaint(_FolderPainter oldDelegate) => false;
}

class _DevicePainter extends CustomPainter {
  const _DevicePainter(this.laptop);
  final bool laptop;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 108, size.height / 80);
    final metal = Paint()..color = const Color(0xff858997);
    if (laptop) {
      canvas.drawPath(Path()..moveTo(10, 61)..lineTo(98, 61)..lineTo(106, 70)..lineTo(2, 70)..close(), metal);
    } else {
      canvas.drawRect(const Rect.fromLTWH(48, 60, 12, 12), metal);
      canvas.drawRect(const Rect.fromLTWH(36, 72, 36, 3), metal);
    }
    final rim = RRect.fromRectAndRadius(const Rect.fromLTWH(9, 6, 90, 56), const Radius.circular(5));
    canvas.drawRRect(rim, Paint()..color = const Color(0xff17171b));
    canvas.drawRRect(rim, metal..style = PaintingStyle.stroke..strokeWidth = 1);
    const screen = Rect.fromLTWH(13, 10, 82, 48);
    canvas.clipRRect(RRect.fromRectAndRadius(screen, const Radius.circular(2)));
    final colors = laptop
        ? const [Color(0xff662c26),Color(0xffffb57f),Color(0xffd25c36),Color(0xff842b20),Color(0xff411e25)]
        : const [Color(0xff27283e),Color(0xffbab8f1),Color(0xff817fb3),Color(0xff4a486c),Color(0xff262439)];
    canvas.drawRect(screen, Paint()..shader = LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors.take(2).toList(),
    ).createShader(screen));
    for (var i = 1; i < 5; i++) {
      final h = 30.0 + i * 6;
      canvas.drawPath(Path()..moveTo(13, h)..cubicTo(45, h - 36, 61, h + 31, 95, h - 15)
        ..lineTo(95, 60)..lineTo(13, 60)..close(), Paint()..color = colors[i]);
    }
  }
  @override
  bool shouldRepaint(_DevicePainter oldDelegate) => laptop != oldDelegate.laptop;
}
