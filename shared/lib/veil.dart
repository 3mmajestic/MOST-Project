part of 'main.dart';

// The backdrop of every window shown over MOST: the app stays visible
// underneath, slightly blurred and dimmed, and cannot be used meanwhile.
// Tapping it calls [onDismiss] when the window may be closed that way.
// Shared by Windows and Android.
class Veil extends StatelessWidget {
  const Veil({super.key, this.onDismiss, this.light = false, this.strong = false});
  final VoidCallback? onDismiss;
  final bool light;
  // For warnings: a little darker.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final alpha = (light ? .26 : .42) + (strong ? .14 : 0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onDismiss,
      child: ClipRect(child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: ColoredBox(color: (light ? const Color(0xff141821) : Colors.black).withValues(alpha: alpha)),
      )),
    );
  }
}

// A window over MOST: the veil, then [child] centred, scrolling when it is
// taller than the space, fading and scaling in.
class OverlayWindow extends StatelessWidget {
  const OverlayWindow({super.key, required this.child, this.onDismiss, this.light = false,
    this.maxWidth = 620});
  final Widget child;
  final VoidCallback? onDismiss;
  final bool light;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
    Positioned.fill(child: Veil(onDismiss: onDismiss, light: light)),
    SafeArea(child: Center(child: SingleChildScrollView(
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
    ))),
  ]);
}
