part of 'main.dart';

// The pieces of GUI 3.0 (look.dart): tiles, their buttons and titles. They
// know nothing about the app, only how things look. The screens are put
// together in screens.dart.

// A coloured tile. With [onTap] the whole tile is a button. [art] holds
// Positioned drawings under the content.
class TileBox extends StatelessWidget {
  const TileBox({super.key, required this.color, required this.child, this.ink = tileInk, this.onTap,
    this.radius = 28, this.padding = const EdgeInsets.all(20), this.art = const [], this.outline});
  final Color color, ink;
  final Widget child;
  final VoidCallback? onTap;
  final double radius;
  final EdgeInsets padding;
  final List<Widget> art;
  // A ring around a tile that is about to take dropped files.
  final Color? outline;

  @override
  Widget build(BuildContext context) {
    final ring = outline;
    final content = IconTheme.merge(
      data: IconThemeData(color: ink),
      child: DefaultTextStyle.merge(style: TextStyle(color: ink), child: Padding(padding: padding, child: child)),
    );
    final body = art.isEmpty ? content : Stack(fit: StackFit.passthrough, children: [...art, content]);
    return Material(
      color: color,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius),
        side: ring == null ? BorderSide.none : BorderSide(color: ring, width: 4)),
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? body : InkWell(
        onTap: onTap,
        overlayColor: WidgetStateProperty.resolveWith((states) => ink.withValues(alpha:
            states.contains(WidgetState.pressed) ? .12 : states.contains(WidgetState.focused) ? .16
              : states.contains(WidgetState.hovered) ? .06 : 0)),
        child: body),
    );
  }
}

// A quiet tile in the colour of the theme.
class PanelTile extends StatelessWidget {
  const PanelTile({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(20)});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return TileBox(color: look.panel, ink: look.ink, onTap: onTap, padding: padding, child: child);
  }
}

// A title that takes the room it gets: scaled down to fit, never cut off.
// Line breaks come from the caller (inTwoLines).
class BigTitle extends StatelessWidget {
  const BigTitle(this.text, {super.key, required this.size, this.weight = FontWeight.w800,
    this.alignment = Alignment.bottomLeft});
  final String text;
  final double size;
  final FontWeight weight;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Semantics(header: true, child: FittedBox(
    fit: BoxFit.scaleDown, alignment: alignment,
    child: Text(text, softWrap: false, style: displayStyle(size, weight: weight)),
  ));
}

// Text that shrinks instead of wrapping: labels of buttons.
class OneLine extends StatelessWidget {
  const OneLine(this.text, {super.key, this.style, this.alignment = Alignment.centerLeft});
  final String text;
  final TextStyle? style;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => FittedBox(fit: BoxFit.scaleDown, alignment: alignment,
    child: Text(text, softWrap: false, style: style));
}

// The buttons of a screen: a tile with an icon and a few words. Without a
// colour it is quiet. [big] is for the one thing the screen is about.
// [tall] fills the height next to a big tile: the icon becomes its drawing.
class ActionTile extends StatelessWidget {
  const ActionTile({super.key, required this.label, required this.onPressed, this.glyph, this.color,
    this.big = false, this.tall = false, this.chevron = false});
  final String label;
  final VoidCallback? onPressed;
  final Glyph? glyph;
  final Color? color;
  final bool big, tall, chevron;

  ActionTile stretched() => ActionTile(key: key, label: label, onPressed: onPressed, glyph: glyph, color: color,
    big: big, tall: true);

  Widget _tall(Look look, Color fill, Color ink) {
    final icon = glyph;
    final shade = color == null ? look.inner : color == brandOrange ? orangeShade
        : deviceTones.where((tone) => tone.tile == color).firstOrNull?.shade ?? Color.lerp(fill, tileInk, .12)!;
    return FilledButton(
      onPressed: onPressed, clipBehavior: Clip.antiAlias,
      style: FilledButton.styleFrom(
        backgroundColor: fill, foregroundColor: ink,
        disabledBackgroundColor: Color.lerp(fill, look.bg, .5), disabledForegroundColor: Color.lerp(ink, fill, .35),
        minimumSize: const Size(0, 170), padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(40)),
        textStyle: displayStyle(64, weight: FontWeight.w800),
      ),
      child: Stack(fit: StackFit.expand, children: [
        if (icon != null) Positioned(right: -46, top: -30, child: LineIcon(icon, size: 330, weight: 1.6,
          color: onPressed == null ? Color.lerp(shade, look.bg, .5) : shade)),
        Padding(padding: const EdgeInsets.fromLTRB(36, 24, 36, 32), child: Align(alignment: Alignment.bottomLeft,
          child: OneLine(label.length < 16 ? label : inTwoLines(label), alignment: Alignment.bottomLeft))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final fill = color ?? look.panel;
    final ink = color == null ? look.ink : color == riskRed ? Colors.white : tileInk;
    if (tall) return _tall(look, fill, ink);
    final icon = glyph;
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: fill, foregroundColor: ink,
        disabledBackgroundColor: Color.lerp(fill, look.bg, .5), disabledForegroundColor: Color.lerp(ink, fill, .35),
        iconColor: ink, disabledIconColor: Color.lerp(ink, fill, .35),
        minimumSize: Size(0, big ? 88 : 72),
        padding: EdgeInsets.symmetric(horizontal: big ? 24 : 20, vertical: 10),
        alignment: Alignment.centerLeft,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        textStyle: displayStyle(big ? 28 : 20),
      ),
      child: Row(children: [
        if (icon != null) ...[LineIcon(icon, size: big ? 34 : 26, weight: big ? 1.8 : 2), SizedBox(width: big ? 16 : 12)],
        Expanded(child: OneLine(label)),
        if (chevron) ...[const SizedBox(width: 8), const LineIcon(Glyph.next, size: 26)],
      ]),
    );
  }
}

// A round icon button. The label is its tooltip and what a screen reader says.
class RoundButton extends StatelessWidget {
  const RoundButton(this.glyph, {super.key, required this.label, required this.onPressed,
    this.fill, this.ink, this.size = 48});
  final Glyph glyph;
  final String label;
  final VoidCallback? onPressed;
  final Color? fill, ink;
  final double size;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final color = ink ?? look.ink;
    return IconButton(
      tooltip: label,
      onPressed: onPressed,
      icon: LineIcon(glyph, size: size * .46),
      style: IconButton.styleFrom(
        backgroundColor: fill ?? look.panel, foregroundColor: color,
        disabledBackgroundColor: (fill ?? look.panel).withValues(alpha: .5),
        disabledForegroundColor: color.withValues(alpha: .45),
        fixedSize: Size.square(size), minimumSize: Size.square(size), padding: EdgeInsets.zero),
    );
  }
}

// A small button inside a tile.
class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, required this.onPressed, this.glyph, this.fill = tileInk, this.ink = tilePaper});
  final String label;
  final VoidCallback? onPressed;
  final Glyph? glyph;
  final Color fill, ink;

  @override
  Widget build(BuildContext context) {
    final icon = glyph;
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: fill, foregroundColor: ink,
        disabledBackgroundColor: fill.withValues(alpha: .45), disabledForegroundColor: ink.withValues(alpha: .6),
        iconColor: ink, disabledIconColor: ink.withValues(alpha: .6),
        minimumSize: const Size(0, 46), padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontFamily: textFont, fontSize: 15, fontWeight: FontWeight.w700),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[LineIcon(icon, size: 20), const SizedBox(width: 8)],
        Text(label, maxLines: 1, softWrap: false),
      ]),
    );
  }
}

// Pills in one row that shrinks on a narrow screen instead of wrapping.
class PillRow extends StatelessWidget {
  const PillRow({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      for (final (i, child) in children.indexed) ...[if (i > 0) const SizedBox(width: 8), child],
    ]));
}

// Fills the height it gets and scrolls when the content needs more. The
// child may use Spacer and Expanded, but nothing built from a LayoutBuilder.
// [fromEnd] starts at the bottom, where the important part is.
class ScrollFill extends StatelessWidget {
  const ScrollFill({super.key, required this.child, this.fromEnd = false});
  final Widget child;
  final bool fromEnd;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    primary: false, reverse: fromEnd,
    slivers: [SliverFillRemaining(hasScrollBody: false, child: child)],
  );
}

// How AnimatedSwitcher puts the page that comes over the one that goes. The
// keys keep both as they are: the old page is not built again, so it does not
// jump to its top or show the next state while it fades.
Widget stackedPages(Widget? current, List<Widget> previous) => Stack(fit: StackFit.expand, children: [
  for (final page in previous) IgnorePointer(key: page.key, child: page),
  if (current != null) IgnorePointer(key: current.key, ignoring: false, child: current),
]);

double tileGap(bool wide) => wide ? 14 : 10;

List<Widget> spaced(List<Widget> children, double gap) => [
  for (final (i, child) in children.indexed) ...[if (i > 0) SizedBox(height: gap), child],
];

// Room for two columns: a window on a computer, a tablet, a phone on its side.
bool isWide(BoxConstraints box) =>
    box.maxWidth >= 760 || box.maxWidth >= 560 && box.maxWidth > box.maxHeight * 1.3;

// One big tile and what belongs to it: side by side when there is room, one
// under another on a phone.
class TileScreen extends StatelessWidget {
  const TileScreen({super.key, required this.main, required this.answers, this.notes = const [], this.rest,
    this.mainHeight = 258, this.tall = 0, this.across = false});
  final Widget main;
  // Buttons, always in sight.
  final List<Widget> answers;
  // Short things between the tile and the buttons.
  final List<Widget> notes;
  // What fills the remaining height under the buttons. With it the big tile
  // has a fixed height on a phone; without it the tile takes all the room.
  final Widget? rest;
  final double mainHeight;
  // Beside the big tile one answer fills the height: the usual one, or the
  // careful one when something calls for caution.
  final int tall;
  // The big tile keeps the whole width, with the buttons in a row under it.
  final bool across;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    final wide = isWide(box);
    final gap = tileGap(wide);
    final filling = rest;
    if (wide && across) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: main),
        for (final note in notes) Padding(padding: EdgeInsets.only(top: gap), child: note),
        if (answers.isNotEmpty) Padding(padding: EdgeInsets.only(top: gap), child: IntrinsicHeight(child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, answer) in answers.indexed) ...[
              if (i > 0) SizedBox(width: gap),
              Expanded(child: answer),
            ],
          ]))),
      ]);
    }
    if (wide) {
      final roomy = filling == null && box.maxHeight >= 500 && tall < answers.length && answers[tall] is ActionTile;
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(flex: 13, child: main),
        SizedBox(width: gap),
        Expanded(flex: 12, child: ScrollFill(fromEnd: filling == null, child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([
            if (filling == null && !roomy) const Spacer(),
            ...notes,
            for (final (i, answer) in answers.indexed)
              if (roomy && i == tall && answer is ActionTile) Expanded(child: answer.stretched()) else answer,
            if (filling != null) Expanded(child: filling),
          ], gap)))),
      ]);
    }
    if (filling != null) {
      return ScrollFill(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([
        SizedBox(height: min(mainHeight, max(200.0, box.maxHeight * .42)), child: main),
        ...notes, ...answers,
        Expanded(child: filling),
      ], gap)));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(child: main),
      if (notes.isNotEmpty) ConstrainedBox(
        // In a small window the big tile keeps more, so its bottom stays in sight.
        constraints: BoxConstraints(maxHeight: box.maxHeight * (box.maxHeight < 520 ? .22 : .3)),
        child: SingleChildScrollView(primary: false, child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final note in notes) Padding(padding: EdgeInsets.only(top: gap), child: note)]))),
      for (final answer in answers) Padding(padding: EdgeInsets.only(top: gap), child: answer),
    ]);
  });
}

// A field that fills with the colour of the device from the bottom. What is
// written on it changes from light to dark where the colour reaches it.
class LevelTile extends StatelessWidget {
  const LevelTile({super.key, required this.level, required this.tone, required this.child, this.top,
    this.radius = 32, this.wing = 250, this.padding = const EdgeInsets.fromLTRB(24, 16, 24, 26), this.outline,
    this.rise = Duration.zero});
  // From 0 to 1.
  final double level;
  final DeviceTone tone;
  // Text and icons only: they are painted in one of two colours.
  final Widget child;
  // Buttons at the top, with colours of their own.
  final Widget? top;
  final double radius, wing;
  final EdgeInsets padding;
  // As on TileBox: it is about to take dropped files.
  final Color? outline;
  // How long the colour takes to reach a new level.
  final Duration rise;

  // Only the colour and its edge move; the words are built once.
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: level.clamp(0.0, 1.0).toDouble()), duration: rise,
    builder: (_, full, words) => _at(full, words!),
    child: IconTheme.merge(data: const IconThemeData(color: tilePaper), child: DefaultTextStyle.merge(
      style: const TextStyle(color: tilePaper), child: Padding(padding: padding, child: child))),
  );

  Widget _at(double full, Widget words) {
    final head = top, ring = outline;
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: ColoredBox(color: tone.deep,
      child: Stack(fit: StackFit.expand, children: [
        Align(alignment: Alignment.bottomCenter, child: FractionallySizedBox(heightFactor: full, widthFactor: 1,
          child: ColoredBox(color: tone.tile, child: Stack(children: [
            Positioned(right: -wing * .08, bottom: wing * .58, child: WingArt(size: wing, color: tone.shade)),
          ])))),
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.bottomCenter, end: Alignment.topCenter,
            colors: const [tileInk, tileInk, tilePaper, tilePaper], stops: [0, full, full, 1],
          ).createShader(bounds),
          child: words,
        ),
        if (head != null) Align(alignment: Alignment.topCenter,
          child: Padding(padding: const EdgeInsets.fromLTRB(14, 14, 14, 0), child: head)),
        if (ring != null) IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(
          border: Border.all(color: ring, width: 4), borderRadius: BorderRadius.circular(radius)))),
      ])));
  }
}

// One file of the history or of an offer.
class FileRow extends StatelessWidget {
  const FileRow({super.key, required this.name, required this.detail, this.leading, this.trailing, this.muted});
  final String name, detail;
  final Widget? leading, trailing;
  final Color? muted;

  @override
  Widget build(BuildContext context) {
    final before = leading, after = trailing;
    return Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(children: [
      before ?? FileBadge(name, size: 40),
      const SizedBox(width: 14),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5, height: 1.3)),
        const SizedBox(height: 2),
        Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: TextStyle(color: muted ?? Look.of(context).muted, fontSize: 14, height: 1.35)),
      ])),
      if (after != null) ...[const SizedBox(width: 8), after],
    ]));
  }
}

// The square in front of a file in the history: orange and up when it was
// sent, the colour of the device and down when it came.
class DirectionBadge extends StatelessWidget {
  const DirectionBadge({super.key, required this.received, required this.color});
  final bool received;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 40, height: 40, alignment: Alignment.center,
    decoration: BoxDecoration(color: received ? color : brandOrange, borderRadius: BorderRadius.circular(14)),
    child: LineIcon(received ? Glyph.received : Glyph.sent, size: 20, color: tileInk),
  );
}

// Every option is visible at once in a full-width control, so rows line up
// regardless of label length.
class Segmented<T extends Object> extends StatelessWidget {
  const Segmented({super.key, required this.selected, required this.values, required this.onChanged,
    required this.animate});
  final T selected;
  final Map<T, String> values;
  final ValueChanged<T> onChanged;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final keys = values.keys.toList();
    final index = keys.indexOf(selected);
    final count = keys.length;
    final duration = animate ? const Duration(milliseconds: 220) : Duration.zero;
    return Container(
      height: 50,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: look.inner, borderRadius: BorderRadius.circular(18)),
      child: Stack(children: [
        if (index >= 0) AnimatedAlign(
          duration: duration, curve: Curves.easeOutCubic,
          alignment: Alignment(count == 1 ? 0 : -1 + 2 * index / (count - 1), 0),
          child: FractionallySizedBox(widthFactor: 1 / count, heightFactor: 1,
            child: DecoratedBox(decoration: BoxDecoration(color: brandOrange, borderRadius: BorderRadius.circular(14)))),
        ),
        Material(type: MaterialType.transparency, child: Row(children: [
          for (final key in keys) Expanded(child: Semantics(
            button: true, selected: key == selected, inMutuallyExclusiveGroup: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => onChanged(key),
              child: Center(child: Text(values[key]!, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: key == selected ? tileInk : look.muted, fontSize: 14.5,
                  fontWeight: key == selected ? FontWeight.w700 : FontWeight.w500))),
            ),
          )),
        ])),
      ]),
    );
  }
}

// A question that must be answered before anything else: whether the code is
// the same, whether to take a file. It covers the whole app; the back button
// and taps beside it do nothing.
class SessionQuestion extends StatelessWidget {
  const SessionQuestion({super.key, required this.child, required this.animate,
    this.padding = const EdgeInsets.fromLTRB(12, 8, 12, 12)});
  final Widget child;
  final bool animate;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final page = Material(color: Look.of(context).bg, child: SafeArea(child: Padding(padding: padding,
      child: FocusScope(autofocus: true, child: Semantics(scopesRoute: true, explicitChildNodes: true, child: child)))));
    if (!animate) return page;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 240), curve: Curves.easeOutCubic,
      builder: (_, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 28 * (1 - t)), child: child)),
      child: page,
    );
  }
}
