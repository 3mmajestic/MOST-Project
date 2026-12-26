part of 'main.dart';

// GUI 3.0, the look of both apps: colours, letters, line icons, and the
// theme for everything Material draws. One copy for Windows and Android.

// Both families are in shared/fonts (SIL Open Font License). Scripts they do
// not cover, for example in file names, use the system font.
const displayFont = 'Bricolage Grotesque';
const textFont = 'DM Sans';
String fontCredit(bool english) => english
    ? 'Fonts: Bricolage Grotesque and DM Sans, SIL Open Font License 1.1.'
    : 'Czcionki: Bricolage Grotesque i DM Sans, licencja SIL Open Font License 1.1.';

// Letters on the coloured tiles, the same in both themes.
const tileInk = Color(0xff141210);
const tilePaper = Color(0xfffaf6f1);
// On the orange tile: the big wing and its quiet buttons.
const orangeShade = Color(0xffe85f22);

class Look {
  const Look._({required this.light, required this.bg, required this.ink, required this.panel,
    required this.inner, required this.muted, required this.accent, required this.good,
    required this.warn, required this.bad});
  final bool light;
  // bg: behind the tiles. panel: a quiet tile. inner: a field inside it.
  final Color bg, ink, panel, inner, muted, accent, good, warn, bad;

  static const night = Look._(light: false, bg: Color(0xff0c0b0a), ink: tilePaper,
    panel: Color(0xff26221f), inner: Color(0xff3a342f), muted: Color(0xffcfc6bd),
    accent: Color(0xffff9e6b), good: Color(0xff7fd6a4), warn: Color(0xffffc46b), bad: Color(0xffff8a85));
  static const day = Look._(light: true, bg: Color(0xfff3ede6), ink: tileInk,
    panel: Colors.white, inner: Color(0xffefe7df), muted: Color(0xff5f564e),
    accent: Color(0xffa33f12), good: Color(0xff1d6b45), warn: Color(0xff8a5200), bad: Color(0xffb3262e));

  static Look mode(bool light) => light ? day : night;
  static Look of(BuildContext context) => mode(Theme.of(context).brightness == Brightness.light);
}

// The colour of a device: its tile, the drawing on it, and the dark field
// that fills with the tile colour while a file moves.
class DeviceTone {
  const DeviceTone(this.tile, this.shade, this.deep);
  final Color tile, shade, deep;
}

const deviceTones = [
  DeviceTone(Color(0xffa9e5c8), Color(0xff86cfac), Color(0xff22392e)),
  DeviceTone(Color(0xffcdbfff), Color(0xffa996f0), Color(0xff2e2747)),
  DeviceTone(Color(0xffffd65c), Color(0xffefbd35), Color(0xff3d3113)),
  DeviceTone(Color(0xffa6d4ff), Color(0xff7db8ee), Color(0xff1c3042)),
  DeviceTone(Color(0xffffb8cd), Color(0xfff093b0), Color(0xff41232c)),
  DeviceTone(Color(0xffd3ea83), Color(0xffb5d055), Color(0xff2f3a17)),
];

// A device keeps its colour. It comes from the name, and two devices of one
// session share a colour only when all of them are taken. It is decoration:
// the code and the key say who the other device is, never the colour.
class ToneBook {
  final _given = <String, int>{};

  DeviceTone of(String name) {
    final key = name.trim().toLowerCase();
    final known = _given[key];
    if (known != null) return deviceTones[known];
    if (_given.length >= 200) _given.clear();
    var pick = key.codeUnits.fold<int>(7, (sum, unit) => (sum * 31 + unit) & 0x3fffffff) % deviceTones.length;
    final used = _given.values.toSet();
    if (used.length < deviceTones.length) {
      while (used.contains(pick)) {
        pick = (pick + 1) % deviceTones.length;
      }
    }
    _given[key] = pick;
    return deviceTones[pick];
  }
}

final toneBook = ToneBook();

TextStyle displayStyle(double size, {FontWeight weight = FontWeight.w700, Color? color}) => TextStyle(
  fontFamily: displayFont, fontSize: size, fontWeight: weight, color: color,
  height: size >= 40 ? .98 : 1.15, letterSpacing: size * (size >= 40 ? -.022 : -.01));

// Icons drawn with one line on a 24 × 24 grid, so they can also be the big
// drawings on the tiles. The text is SVG path data (parseLine).
enum Glyph {
  laptop('M5 5h14v10H5zM2 19h20'),
  computer('M3 4h18v12H3zM8 20h8M12 16v4'),
  phone('M7 2.5h10v19H7zM11 18h2'),
  plus('M12 5v14M5 12h14'),
  close('M6 6l12 12M18 6L6 18'),
  shield('M12 3l7 3v5c0 5-3 8-7 10-4-2-7-5-7-10V6zM9 12l2 2 4-4'),
  tune('M4 7h10M18 7h2M4 17h2M10 17h10M14 4.5v5M6 14.5v5'),
  qr('M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h2v2M20 14v6h-6v-2'),
  file('M6 3h8l4 4v14H6zM14 3v4h4'),
  folder('M3 6h6l2 3h10v10H3z'),
  photo('M4 5h16v14H4zM4 16l5-5 4 4 2.5-2.5L20 17M15.5 8.5h.01'),
  text('M5 6h14M5 12h14M5 18h8'),
  next('M9 5l7 7-7 7'),
  back('M15 5l-7 7 7 7'),
  again('M4 12a8 8 0 1 0 3-6.2M4 4v4h4'),
  sent('M12 20V9M7 13l5-5 5 5M5 4h14'),
  received('M12 4v11M7 11l5 5 5-5M5 20h14'),
  clock('M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18M12 7v5l3 2'),
  info('M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18M12 11v5M12 7.5h.01'),
  check('M5 12.5l5 5L19 7'),
  unlink('M9 17H7a5 5 0 0 1 0-10h2M15 7h2a5 5 0 0 1 3.5 8.5M8 12h3M4 4l16 16'),
  pause('M9 6v12M15 6v12'),
  play('M8 5l11 7-11 7z'),
  lock('M6 11h12v9H6zM8 11V8a4 4 0 0 1 8 0v3'),
  share('M12 14V3M8 7l4-4 4 4M7 10H5v11h14V10h-2'),
  minimize('M5 12h14'),
  square('M6 6h12v12H6z');

  const Glyph(this.data);
  final String data;
}

final _lineTokens = RegExp(r'[A-Za-z]|-?(?:\d+\.?\d*|\.\d+)');
final _lineLetter = RegExp('[A-Za-z]');

// The part of SVG path data the icons use: M L H V C A Z, absolute and
// relative.
Path parseLine(String data) {
  final tokens = [for (final match in _lineTokens.allMatches(data)) match[0]!];
  final path = Path();
  var i = 0;
  var x = 0.0, y = 0.0, startX = 0.0, startY = 0.0;
  var command = 'M';
  double number() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    if (_lineLetter.hasMatch(tokens[i])) command = tokens[i++];
    final relative = command == command.toLowerCase();
    final fromX = relative ? x : 0.0, fromY = relative ? y : 0.0;
    switch (command.toUpperCase()) {
      case 'M':
        startX = x = fromX + number();
        startY = y = fromY + number();
        path.moveTo(x, y);
        // More pairs after a move are lines.
        command = relative ? 'l' : 'L';
      case 'L':
        x = fromX + number();
        y = fromY + number();
        path.lineTo(x, y);
      case 'H':
        x = fromX + number();
        path.lineTo(x, y);
      case 'V':
        y = fromY + number();
        path.lineTo(x, y);
      case 'C':
        final x1 = fromX + number(), y1 = fromY + number();
        final x2 = fromX + number(), y2 = fromY + number();
        x = fromX + number();
        y = fromY + number();
        path.cubicTo(x1, y1, x2, y2, x, y);
      case 'A':
        final radius = Radius.elliptical(number(), number());
        final rotation = number();
        final large = number() != 0, clockwise = number() != 0;
        x = fromX + number();
        y = fromY + number();
        path.arcToPoint(Offset(x, y), radius: radius, rotation: rotation, largeArc: large, clockwise: clockwise);
      case 'Z':
        path.close();
        x = startX;
        y = startY;
      default:
        throw FormatException('Unknown path command $command', data);
    }
  }
  return path;
}

class LineIcon extends StatelessWidget {
  const LineIcon(this.glyph, {super.key, this.size = 24, this.color, this.weight = 2});
  final Glyph glyph;
  final double size, weight;
  final Color? color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _LinePainter(glyph, color ?? IconTheme.of(context).color ?? Look.of(context).ink, weight),
  );
}

class _LinePainter extends CustomPainter {
  const _LinePainter(this.glyph, this.color, this.weight);
  final Glyph glyph;
  final Color color;
  final double weight;
  static final _paths = <Glyph, Path>{};

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    canvas.drawPath(_paths[glyph] ??= parseLine(glyph.data), Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = weight
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.glyph != glyph || old.color != color || old.weight != weight;
}

// A large drawing in the free part of a tile: as big as fits there, running
// [over] pixels past the right edge. It asks for no room of its own.
class GlyphArt extends StatelessWidget {
  const GlyphArt(this.glyph, {super.key, required this.color, this.limit = 460, this.over = 0});
  final Glyph glyph;
  final Color color;
  // Size of the whole 24 × 24 grid.
  final double limit, over;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _ArtPainter(glyph, color, limit, over));
}

class _ArtPainter extends CustomPainter {
  const _ArtPainter(this.glyph, this.color, this.limit, this.over);
  final Glyph glyph;
  final Color color;
  final double limit, over;
  static const weight = 1.6;

  @override
  void paint(Canvas canvas, Size size) {
    final path = parseLine(glyph.data);
    final box = path.getBounds().inflate(weight / 2);
    final scale = min(limit / 24, size.height / box.height);
    // Too little room: a tile without a drawing looks better.
    if (scale < 4) return;
    canvas.translate(size.width + over - box.right * scale, -box.top * scale);
    canvas.scale(scale);
    canvas.drawPath(path, Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = weight
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_ArtPainter old) =>
      old.glyph != glyph || old.color != color || old.limit != limit || old.over != over;
}

ThemeData flitTheme(Look look) {
  final scheme = ColorScheme.fromSeed(seedColor: brandOrange,
    brightness: look.light ? Brightness.light : Brightness.dark).copyWith(
      primary: look.accent, onPrimary: look.light ? Colors.white : tileInk,
      surface: look.panel, onSurface: look.ink, onSurfaceVariant: look.muted,
      outline: look.inner, error: look.bad);
  const label = TextStyle(fontFamily: textFont, fontSize: 15, fontWeight: FontWeight.w700);
  final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(18));
  WidgetStateProperty<Color?> picked(Color yes, Color no) =>
      WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? yes : no);
  return ThemeData(
    useMaterial3: true, colorScheme: scheme, scaffoldBackgroundColor: look.bg,
    fontFamily: textFont, dividerColor: look.inner,
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      backgroundColor: brandOrange, foregroundColor: tileInk, textStyle: label, shape: rounded,
      minimumSize: const Size(0, 48), padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      backgroundColor: look.inner, foregroundColor: look.ink, textStyle: label, shape: rounded,
      side: BorderSide.none,
      minimumSize: const Size(0, 48), padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(
      foregroundColor: look.accent, textStyle: label, shape: rounded,
      minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 12))),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: look.inner, contentPadding: const EdgeInsets.all(16),
      labelStyle: TextStyle(color: look.muted), hintStyle: TextStyle(color: look.muted),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: look.accent, width: 2))),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: picked(brandOrange, look.light ? const Color(0xffcbbfb4) : const Color(0xff5a514a)),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      // An empty icon keeps the thumb the same size in both positions.
      thumbIcon: const WidgetStatePropertyAll(Icon(null))),
    checkboxTheme: CheckboxThemeData(
      fillColor: picked(brandOrange, Colors.transparent),
      checkColor: const WidgetStatePropertyAll(tileInk),
      side: BorderSide(color: look.muted, width: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: brandOrange, linearTrackColor: look.inner,
      linearMinHeight: 8, borderRadius: BorderRadius.circular(4)),
    // No textColor: it would colour the hints under the titles too.
    listTileTheme: ListTileThemeData(iconColor: look.accent,
      subtitleTextStyle: TextStyle(fontFamily: textFont, color: look.muted, fontSize: 13.5, height: 1.4)),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: look.ink, borderRadius: BorderRadius.circular(10)),
      textStyle: TextStyle(fontFamily: textFont, color: look.bg, fontSize: 13)),
  );
}

// Sizes as people say them: "84 MB", "1,2 GB". Counted like Windows Explorer
// does (1 KB = 1024 B); the diagnostics show exact units (sizeLabel).
String shortSize(int bytes, bool english) {
  if (bytes < 1024) return '$bytes B';
  var value = bytes / 1024;
  var unit = 0;
  const units = ['KB', 'MB', 'GB', 'TB', 'PB'];
  while (value >= 999.5 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final text = value < 9.95 || unit >= 2 && value < 99.5 ? value.toStringAsFixed(1) : value.toStringAsFixed(0);
  final trimmed = text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  return '${english ? trimmed : trimmed.replaceFirst('.', ',')} ${units[unit]}';
}

// A number with the right Polish form: 1 plik, 3 pliki, 5 plików, 22 pliki.
String polishCount(int count, String one, String few, String many) {
  final ten = count % 10, hundred = count % 100;
  return '$count ${count == 1 ? one : ten >= 2 && ten <= 4 && (hundred < 12 || hundred > 14) ? few : many}';
}

String filesWord(int count, bool english) => english
    ? '$count ${count == 1 ? 'file' : 'files'}' : polishCount(count, 'plik', 'pliki', 'plików');

String lettersWord(int count, bool english) => english
    ? '$count ${count == 1 ? 'character' : 'characters'}' : polishCount(count, 'znak', 'znaki', 'znaków');

// How many entries of the history are shown.
String entriesWord(int shown, int all, bool english) => shown < all
    ? english ? '$shown of $all' : '$shown z $all'
    : english ? '$all ${all == 1 ? 'entry' : 'entries'}' : polishCount(all, 'wpis', 'wpisy', 'wpisów');

// A name for a big title: broken where its two lines come out even.
String inTwoLines(String name) {
  if (name.length < 9) return name;
  int? cut;
  for (var i = 1; i < name.length - 1; i++) {
    if (!' -_'.contains(name[i])) continue;
    if (cut == null || (i * 2 - name.length).abs() < (cut * 2 - name.length).abs()) cut = i;
  }
  if (cut == null) return name;
  final head = name.substring(0, name[cut] == ' ' ? cut : cut + 1);
  return '$head\n${name.substring(cut + 1)}';
}

// "dziś", "wczoraj", "20 grudnia"; with the year when it is another one.
String dayWord(DateTime at, DateTime now, bool english) {
  final days = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
  if (days == 0) return english ? 'today' : 'dziś';
  if (days == 1) return english ? 'yesterday' : 'wczoraj';
  const polish = ['stycznia', 'lutego', 'marca', 'kwietnia', 'maja', 'czerwca', 'lipca', 'sierpnia',
    'września', 'października', 'listopada', 'grudnia'];
  const names = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
    'September', 'October', 'November', 'December'];
  final day = '${at.day} ${(english ? names : polish)[at.month - 1]}';
  return at.year == now.year ? day : '$day ${at.year}';
}

String clockWord(DateTime at) => '${at.hour}:${'${at.minute}'.padLeft(2, '0')}';
