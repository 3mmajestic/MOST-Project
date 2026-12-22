part of 'main.dart';

// The backdrop of every window shown over MOST: the app stays visible
// underneath, slightly blurred and dimmed, and cannot be used meanwhile.
// Tapping it calls [onDismiss] when the window may be closed that way.
// Shared by Windows and Android.
class Veil extends StatelessWidget {
  const Veil({super.key, this.onDismiss, this.light = false, this.strong = false,
    this.titleBar = Offset.zero});
  final VoidCallback? onDismiss;
  final bool light;
  // For warnings: a little darker.
  final bool strong;
  // The title bar of a window stays clear and usable: the strip at the top,
  // dy high, from dx to the right edge. A sidebar left of dx is covered
  // from its very top, so the logo in it is not cut in half.
  final Offset titleBar;

  @override
  Widget build(BuildContext context) {
    final alpha = (light ? .26 : .42) + (strong ? .14 : 0);
    final veil = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onDismiss,
      child: ClipRect(child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: ColoredBox(color: (light ? const Color(0xff141821) : Colors.black).withValues(alpha: alpha)),
      )),
    );
    return titleBar.dy == 0 ? veil : ClipPath(clipper: _BelowTitleBar(titleBar), child: veil);
  }
}

class _BelowTitleBar extends CustomClipper<Path> {
  const _BelowTitleBar(this.bar);
  final Offset bar;

  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, bar.dx == 0 ? bar.dy : 0)
    ..lineTo(bar.dx, bar.dx == 0 ? bar.dy : 0)
    ..lineTo(bar.dx, bar.dy)
    ..lineTo(size.width, bar.dy)
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();

  @override
  bool shouldReclip(_BelowTitleBar old) => old.bar != bar;
}

// A window over MOST: the veil, then [child] centred, scrolling when it is
// taller than the space, fading and scaling in.
class OverlayWindow extends StatelessWidget {
  const OverlayWindow({super.key, required this.child, this.onDismiss, this.light = false,
    this.maxWidth = 620, this.titleBar = Offset.zero});
  final Widget child;
  final VoidCallback? onDismiss;
  final bool light;
  final double maxWidth;
  final Offset titleBar;

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
    Positioned.fill(child: Veil(onDismiss: onDismiss, light: light, titleBar: titleBar)),
    Padding(padding: EdgeInsets.only(top: titleBar.dy), child: SafeArea(child: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          builder: (context, t, child) => Opacity(opacity: t, child: Transform.scale(scale: .97 + .03 * t, child: child)),
          child: child,
        ),
      ),
    )))),
  ]);
}
