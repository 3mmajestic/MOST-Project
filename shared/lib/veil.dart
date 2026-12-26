part of 'main.dart';

// The backdrop of every window shown over Flit: the app stays visible
// underneath, slightly blurred and dimmed, and cannot be used meanwhile.
// Tapping it calls [onDismiss] when the window may be closed that way.
// Shared by Windows and Android.
class Veil extends StatelessWidget {
  const Veil({super.key, this.onDismiss, this.strong = false});
  final VoidCallback? onDismiss;
  // For warnings: a little darker.
  final bool strong;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onDismiss,
    child: ClipRect(child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
      child: ColoredBox(color: Colors.black.withValues(alpha:
        (Look.of(context).light ? .30 : .50) + (strong ? .14 : 0))),
    )),
  );
}

// A window over Flit: the veil, then [child] centred, scrolling when it is
// taller than the space, fading and scaling in. It stays above the keyboard
// of a phone; when it does not fit there, its end with the buttons shows first.
class OverlayWindow extends StatelessWidget {
  const OverlayWindow({super.key, required this.child, this.onDismiss, this.maxWidth = 620});
  final Widget child;
  final VoidCallback? onDismiss;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
    Positioned.fill(child: Veil(onDismiss: onDismiss)),
    Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(child: Center(child: SingleChildScrollView(
      reverse: MediaQuery.viewInsetsOf(context).bottom > 0,
      padding: const EdgeInsets.all(14),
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
