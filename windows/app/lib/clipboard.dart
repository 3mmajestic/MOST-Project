part of 'main.dart';

// Ctrl+V: a screenshot or files copied in the file manager go where dropped
// files would go. The clipboard is read only when the user presses the keys,
// never in the background, and what was in it is not written to any log.
//
// The native window answers 'clipboard' with {'paths': [...]} or
// {'image': PNG}, or null when there is neither (flit_shell.cc on Linux,
// most_shell.h on Windows).

const maxPastedImage = 64 << 20;
const _pngStart = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

bool isPng(List<int> data) {
  if (data.length <= _pngStart.length) return false;
  for (var i = 0; i < _pngStart.length; i++) {
    if (data[i] != _pngStart[i]) return false;
  }
  return true;
}

String pastedImageName(DateTime at, {required bool english}) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${english ? 'Image' : 'Obraz'} ${at.year}-${two(at.month)}-${two(at.day)} '
      '${two(at.hour)}.${two(at.minute)}.${two(at.second)}.png';
}

// A pasted picture has no file yet. It gets one in Flit's temporary folder,
// next to packed folders, and is removed with them at the next start.
Future<PlatformFile> savePastedImage(Uint8List png, {required bool english, DateTime? now}) async {
  if (Platform.isLinux) await makePrivate(linuxCacheFolder);
  await folderPackRoot.create(recursive: true);
  final folder = await folderPackRoot.createTemp('paste-');
  final name = pastedImageName(now ?? DateTime.now(), english: english);
  final file = await File('${folder.path}${Platform.pathSeparator}$name').writeAsBytes(png, flush: true);
  return PlatformFile(name: name, path: file.path, size: png.length);
}

extension Pasting on MostHomeState {
  // Listens to the whole window: usually nothing on the page has the focus.
  bool pasteKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final keys = HardwareKeyboard.instance;
    // AltGr counts as Ctrl+Alt on Windows.
    if (keys.isAltPressed || keys.isMetaPressed) return false;
    final wanted = event.logicalKey == LogicalKeyboardKey.keyV && keys.isControlPressed && !keys.isShiftPressed ||
        event.logicalKey == LogicalKeyboardKey.insert && keys.isShiftPressed && !keys.isControlPressed;
    if (!wanted || !_pasteHere || _typing) return false;
    unawaited(pasteFiles());
    return true;
  }

  bool get _pasteHere => !covered && const {'', 'queue', 'device', 'transfer'}.contains(shownPage);

  // A text field takes the keys itself.
  bool get _typing {
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused != null &&
        (focused.widget is EditableText || focused.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  Future<void> pasteFiles() async {
    if (pasting || pickerBusy || decisionPending || connecting && !delivering) return;
    final link = connection, page = shownPage;
    final session = page == 'device' || page == 'transfer';
    // The page may change while another program hands over its clipboard.
    bool same() => mounted && _pasteHere && shownPage == page && (delivering || identical(connection, link));
    pasting = true;
    try {
      Object? found, missing;
      try {
        found = await DesktopActions._channel.invokeMethod<Object?>('clipboard').timeout(const Duration(seconds: 15));
      } on MissingPluginException catch (problem) {
        // Without the native part a copied text still works.
        missing = problem;
      }
      if (!same()) return;
      final paths = found is Map ? found['paths'] : null, image = found is Map ? found['image'] : null;
      if (paths is List && paths.isNotEmpty) {
        await _give(() => _checked([for (final path in paths) '$path']), session: session);
        return;
      }
      // Some programs offer a picture of a copied text or table as well: the
      // text is meant then. A browser adds the address of a copied picture.
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      if (!same()) return;
      if (image is Uint8List && (text.trim().isEmpty || looksLikeLink(text))) {
        if (!isPng(image) || image.length > maxPastedImage) throw const FormatException('Invalid image');
        await _give(() async => [await savePastedImage(image, english: english)], session: session);
      } else if (text.trim().isNotEmpty) {
        // Shown first: a text is sent only with the button.
        update(() {
          textDraft = textDraft.isEmpty ? text : '$textDraft\n$text';
          composingText = true;
        });
      } else if (missing != null) {
        throw missing;
      } else {
        error(tr('W schowku nie ma pliku, obrazu ani tekstu.', 'There is no file, image or text in the clipboard.'));
      }
    } catch (problem) {
      if (!mounted) return;
      error(problem is PlatformException && problem.code == 'too-large'
          ? tr('Obraz ze schowka jest za duży. Zapisz go jako plik i dodaj ten plik.',
              'The image in the clipboard is too large. Save it as a file and add that file.')
          : problem is PlatformException && problem.code == 'too-many'
          ? tr('Za dużo plików naraz. Skopiuj cały folder.', 'Too many files at once. Copy the whole folder.')
          : tr('Nie udało się odczytać schowka. Spróbuj ponownie.', 'Could not read the clipboard. Try again.'));
    } finally {
      pasting = false;
    }
  }
}
