part of 'main.dart';

// Text and clipboard sharing, shared by Windows and Android.
//
// A short text goes as one encrypted message of the verified session
// ({"type": "text", "text": ...}), like every other message: AES-256-GCM,
// numbered and only after both sides confirmed the code. It is shown to the
// recipient and copied only when they choose to. MOST never opens links and
// never keeps the text: not in the history, not in the logs.

// Fits one encrypted text frame (48 000 bytes of Base64) with room to spare.
const maxSharedTextBytes = 30000;

bool fitsSharedText(String text) =>
    text.trim().isNotEmpty && utf8.encode(jsonEncode({'type': 'text', 'text': text})).length <= maxSharedTextBytes;

// A text too long for one message goes as a .txt file, made in memory only.
PlatformFile textAsFile(String text, {required bool english, DateTime? now}) {
  final at = now ?? DateTime.now();
  String two(int value) => value.toString().padLeft(2, '0');
  final bytes = utf8.encode(text);
  return PlatformFile(size: bytes.length, bytes: bytes,
    name: '${english ? 'Text' : 'Tekst'} ${at.year}-${two(at.month)}-${two(at.day)} ${two(at.hour)}.${two(at.minute)}.txt');
}

// The text of a received message, or null when it is not acceptable.
String? receivedSharedText(Object? value) =>
    value is String && value.isNotEmpty && value.length <= maxSharedTextBytes && !value.contains('\u0000') ? value : null;

// Hidden direction marks can make a link or a number look like another one.
bool hasHiddenControls(String text) => _unsafeDisplay.hasMatch(text);

bool looksLikeLink(String text) => RegExp(r'^\s*(https?://|www\.)\S+\s*$', caseSensitive: false).hasMatch(text);

class _TextPanel extends StatelessWidget {
  const _TextPanel({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PanelTile(padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children));
}

Widget _textHeader(BuildContext context, String title, String detail) => Column(
  crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(title, style: displayStyle(28)),
    const SizedBox(height: 4),
    Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis,
      style: TextStyle(color: Look.of(context).muted, fontSize: 14.5, height: 1.35)),
  ]);

class TextComposer extends StatefulWidget {
  const TextComposer({super.key, required this.english, required this.peerName, required this.onSend,
    required this.onClose, this.onFile, this.draft = '', this.onDraft});
  final bool english;
  // Null before a device is chosen: the text then waits on the start screen.
  final String? peerName;
  // Returns true when the text left this device, or was put aside.
  final Future<bool> Function(String text) onSend;
  // The same for a text too long for one message: it goes as a .txt file.
  final Future<bool> Function(String text)? onFile;
  final VoidCallback onClose;
  // What was typed before this window was covered or closed, and every
  // change of it, so nothing typed is lost.
  final String draft;
  final ValueChanged<String>? onDraft;

  @override
  State<TextComposer> createState() => _TextComposerState();
}

class _TextComposerState extends State<TextComposer> {
  late final controller = TextEditingController(text: widget.draft);
  bool sending = false;

  @override
  void initState() {
    super.initState();
    controller.addListener(_keepDraft);
  }

  void _keepDraft() => widget.onDraft?.call(controller.text);

  String t(String pl, String en) => widget.english ? en : pl;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty || !mounted) return;
    setState(() => controller.text = controller.text.isEmpty ? text : '${controller.text}\n$text');
  }

  Future<void> send() async {
    final text = controller.text, action = _action(text);
    if (sending || action == null) return;
    setState(() => sending = true);
    final ok = await action(text);
    if (!mounted) return;
    setState(() => sending = false);
    if (ok) widget.onClose();
  }

  // What the main button does with this text, if anything.
  Future<bool> Function(String)? _action(String text) =>
      text.trim().isEmpty ? null : fitsSharedText(text) ? widget.onSend : widget.onFile;

  @override
  Widget build(BuildContext context) {
    final text = controller.text;
    final tooLong = text.trim().isNotEmpty && !fitsSharedText(text);
    final peer = widget.peerName;
    // Above the keyboard of a phone the field is lower, so that the buttons
    // stay in sight. The rest of the window takes about 340, a line about 24.
    final room = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom - 340;
    final lines = (room / 24).floor().clamp(2, 10);
    return _TextPanel(children: [
      _textHeader(context, t('Wyślij tekst', 'Send text'), peer == null
        ? t('Za chwilę wybierzesz urządzenie.', 'You choose the device next.')
        : t('Do: $peer, szyfrowane jak pliki', 'To: $peer, encrypted like files')),
      const SizedBox(height: 16),
      TextField(
        key: const ValueKey('text-compose'),
        controller: controller,
        autofocus: true,
        minLines: lines < 4 ? lines : 4,
        maxLines: lines,
        keyboardType: TextInputType.multiline,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: t('Wpisz lub wklej tekst, link, notatkę…', 'Type or paste text, a link, a note…'),
          helperText: tooLong ? t('Za długi na wiadomość, więc pójdzie jako plik .txt.',
            'Too long for a message, so it goes as a .txt file.') : null,
          helperMaxLines: 2,
        ),
      ),
      const SizedBox(height: 8),
      Text(t('Tekst nie trafia do historii ani dziennika.', 'The text is not kept in the history or any log.'),
        style: TextStyle(color: Look.of(context).muted, fontSize: 13.5)),
      const SizedBox(height: 14),
      Wrap(alignment: WrapAlignment.end, spacing: 10, runSpacing: 8, children: [
        TextButton.icon(onPressed: sending ? null : paste, icon: const Icon(Icons.content_paste_rounded, size: 19),
          label: Text(t('Wklej', 'Paste'))),
        OutlinedButton(onPressed: sending ? null : widget.onClose, child: Text(t('Anuluj', 'Cancel'))),
        FilledButton(
          key: const ValueKey('text-send'),
          onPressed: sending || _action(text) == null ? null : send,
          child: Text(tooLong ? t('Jako plik .txt', 'As a .txt file') : peer == null ? t('Dalej', 'Next') : t('Wyślij', 'Send'))),
      ]),
    ]);
  }
}

class ReceivedTextCard extends StatelessWidget {
  const ReceivedTextCard({super.key, required this.english, required this.peerName, required this.text,
    required this.onCopy, required this.onClose, this.waiting = 0});
  final bool english;
  final String peerName, text;
  final VoidCallback onCopy, onClose;
  // How many more texts wait behind this one.
  final int waiting;

  String t(String pl, String en) => english ? en : pl;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final hidden = hasHiddenControls(text);
    final link = looksLikeLink(text);
    return _TextPanel(children: [
      _textHeader(context, t('Otrzymany tekst', 'Received text'),
        '${t('Od', 'From')}: $peerName, ${lettersWord(text.characters.length, english)}'),
      const SizedBox(height: 16),
      Container(
        constraints: const BoxConstraints(maxHeight: 320),
        decoration: BoxDecoration(color: look.inner, borderRadius: BorderRadius.circular(18)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: SelectableText(text, key: const ValueKey('text-received'),
            style: const TextStyle(fontSize: 16, height: 1.45)),
        ),
      ),
      if (hidden || link) ...[
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_outline_rounded, size: 18, color: look.warn),
          const SizedBox(width: 8),
          Expanded(child: Text(
            hidden
              ? t('Tekst zawiera niewidoczne znaki zmieniające kierunek pisma. Wygląda inaczej, niż działa: nie ufaj mu bez sprawdzenia.',
                  'The text contains invisible direction marks. It may look different from what it does: check it before you trust it.')
              : t('To link. Otwórz go tylko, jeśli spodziewasz się go od tej osoby.',
                  'This is a link. Open it only if you expect it from this person.'),
            style: TextStyle(color: look.warn, fontSize: 14, height: 1.35))),
        ]),
      ],
      const SizedBox(height: 14),
      Wrap(alignment: WrapAlignment.end, spacing: 10, runSpacing: 8, children: [
        OutlinedButton(onPressed: onClose,
          child: Text(waiting > 0 ? t('Następny (czeka: $waiting)', 'Next ($waiting waiting)') : t('Zamknij', 'Close'))),
        FilledButton(key: const ValueKey('text-copy'), onPressed: onCopy, child: Text(t('Kopiuj', 'Copy'))),
      ]),
    ]);
  }
}
