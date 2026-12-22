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

// The text of a received message, or null when it is not acceptable.
String? receivedSharedText(Object? value) =>
    value is String && value.isNotEmpty && value.length <= maxSharedTextBytes && !value.contains('\u0000') ? value : null;

// Hidden direction marks can make a link or a number look like another one.
bool hasHiddenControls(String text) => _unsafeDisplay.hasMatch(text);

bool looksLikeLink(String text) => RegExp(r'^\s*(https?://|www\.)\S+\s*$', caseSensitive: false).hasMatch(text);

class _TextPanel extends StatelessWidget {
  const _TextPanel({required this.light, required this.children});
  final bool light;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: light ? Colors.white : const Color(0xff1b1d22),
    elevation: 12,
    shadowColor: Colors.black45,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22),
      side: BorderSide(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .10))),
    child: Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children)),
  );
}

Widget _textHeader(BuildContext context, Color accent, IconData icon, String title, String detail) {
  final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: .62);
  return Row(children: [
    Container(width: 42, height: 42,
      decoration: BoxDecoration(color: accent.withValues(alpha: .14), shape: BoxShape.circle),
      child: Icon(icon, color: accent, size: 22)),
    const SizedBox(width: 12),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -.3)),
      Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: muted, fontSize: 13)),
    ])),
  ]);
}

class TextComposer extends StatefulWidget {
  const TextComposer({super.key, required this.english, required this.light, required this.accent,
    required this.peerName, required this.onSend, required this.onClose, this.draft = '', this.onDraft});
  final bool english, light;
  final Color accent;
  final String peerName;
  // Returns true when the text left this device.
  final Future<bool> Function(String text) onSend;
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
    final text = controller.text;
    if (sending || !fitsSharedText(text)) return;
    setState(() => sending = true);
    final ok = await widget.onSend(text);
    if (!mounted) return;
    setState(() => sending = false);
    if (ok) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final text = controller.text;
    final tooLong = text.isNotEmpty && !fitsSharedText(text) && text.trim().isNotEmpty;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: .62);
    return _TextPanel(light: widget.light, children: [
      _textHeader(context, widget.accent, Icons.short_text_rounded, t('Wyślij tekst', 'Send text'),
        t('Do: ${widget.peerName} · szyfrowane jak pliki', 'To: ${widget.peerName} · encrypted like files')),
      const SizedBox(height: 14),
      TextField(
        key: const ValueKey('text-compose'),
        controller: controller,
        autofocus: true,
        minLines: 4,
        maxLines: 10,
        keyboardType: TextInputType.multiline,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: t('Wpisz lub wklej tekst, link, notatkę…', 'Type or paste text, a link, a note…'),
          border: const OutlineInputBorder(),
          errorText: tooLong ? t('Za długi tekst. Wyślij go jako plik .txt.', 'Text too long. Send it as a .txt file.') : null,
        ),
      ),
      const SizedBox(height: 6),
      Text(t('Tekst nie trafia do historii ani dziennika.', 'The text is not kept in the history or any log.'),
        style: TextStyle(color: muted, fontSize: 12.5)),
      const SizedBox(height: 12),
      Wrap(alignment: WrapAlignment.end, spacing: 10, runSpacing: 8, children: [
        TextButton.icon(onPressed: sending ? null : paste, icon: const Icon(Icons.content_paste_rounded, size: 19),
          label: Text(t('Wklej ze schowka', 'Paste from clipboard'))),
        OutlinedButton(onPressed: sending ? null : widget.onClose, child: Text(t('Anuluj', 'Cancel'))),
        FilledButton.icon(
          key: const ValueKey('text-send'),
          onPressed: sending || !fitsSharedText(text) ? null : send,
          icon: const Icon(Icons.send_rounded, size: 19),
          label: Text(t('Wyślij', 'Send'))),
      ]),
    ]);
  }
}

class ReceivedTextCard extends StatelessWidget {
  const ReceivedTextCard({super.key, required this.english, required this.light, required this.accent,
    required this.peerName, required this.text, required this.onCopy, required this.onClose, this.waiting = 0});
  final bool english, light;
  final Color accent;
  final String peerName, text;
  final VoidCallback onCopy, onClose;
  // How many more texts wait behind this one.
  final int waiting;

  String t(String pl, String en) => english ? en : pl;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    final warn = light ? const Color(0xffa15c00) : const Color(0xffffc46b);
    final hidden = hasHiddenControls(text);
    final link = looksLikeLink(text);
    return _TextPanel(light: light, children: [
      _textHeader(context, accent, Icons.mark_chat_read_outlined, t('Otrzymany tekst', 'Received text'),
        t('Od: $peerName · ${text.characters.length} znaków', 'From: $peerName · ${text.characters.length} characters')),
      const SizedBox(height: 14),
      Container(
        constraints: const BoxConstraints(maxHeight: 320),
        decoration: BoxDecoration(
          color: ink.withValues(alpha: .05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: ink.withValues(alpha: .10)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: SelectableText(text, key: const ValueKey('text-received'),
            style: const TextStyle(fontSize: 15, height: 1.45)),
        ),
      ),
      if (hidden || link) ...[
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_outline_rounded, size: 18, color: warn),
          const SizedBox(width: 8),
          Expanded(child: Text(
            hidden
              ? t('Tekst zawiera niewidoczne znaki zmieniające kierunek pisma. Wygląda inaczej, niż działa: nie ufaj mu bez sprawdzenia.',
                  'The text contains invisible direction marks. It may look different from what it does: check it before you trust it.')
              : t('To link. Otwórz go tylko, jeśli spodziewasz się go od tej osoby.',
                  'This is a link. Open it only if you expect it from this person.'),
            style: TextStyle(color: warn, fontSize: 13, height: 1.35))),
        ]),
      ],
      const SizedBox(height: 14),
      Wrap(alignment: WrapAlignment.end, spacing: 10, runSpacing: 8, children: [
        OutlinedButton(onPressed: onClose,
          child: Text(waiting > 0 ? t('Następny (czeka: $waiting)', 'Next ($waiting waiting)') : t('Zamknij', 'Close'))),
        FilledButton.icon(
          key: const ValueKey('text-copy'),
          onPressed: onCopy,
          icon: const Icon(Icons.copy_rounded, size: 19),
          label: Text(t('Kopiuj', 'Copy'))),
      ]),
    ]);
  }
}
