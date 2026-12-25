part of 'main.dart';

// Small pictures in place of the icon of a photo: on the list of files to
// send, and next to a file that was just received. Made in memory only, from
// a file that is already on this device. Never from an offer: before a file
// is accepted, checked (SHA-256) and saved, only its name is shown. The file
// itself is not touched or converted.
//
// Limits come before decoding: the kind of file, its size and the number of
// pixels in its header. Anything unusual keeps its icon.

const _pictureKinds = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'};
const maxPictureFile = 40 << 20;
// A JPEG is made smaller while it is read. Other kinds need the memory of
// the whole picture for a moment, 4 bytes for each pixel.
const maxJpegPixels = 120 * 1000 * 1000, maxPicturePixels = 34 * 1000 * 1000;

bool canPreview(String name, int size) =>
    size > 0 && size <= maxPictureFile && _pictureKinds.contains(fileExtension(name).toLowerCase());

// Whether a picture of this size may be decoded.
bool previewPixels(int width, int height, {required bool jpeg}) =>
    width > 0 && height > 0 && max(width, height) <= 20 * min(width, height) &&
    width * height <= (jpeg ? maxJpegPixels : maxPicturePixels);

// The shorter side of the result has [side] pixels, or fewer if the picture
// is smaller or very long. The longer side never has more than four times
// [side]: every row of a list keeps its picture, also outside the screen.
// Null when it cannot or should not be shown.
Future<ui.Image?> decodeSmall(ui.ImmutableBuffer buffer, {required int side, required bool jpeg}) async {
  ui.ImageDescriptor? picture;
  ui.Codec? codec;
  try {
    picture = await ui.ImageDescriptor.encoded(buffer);
    final width = picture.width, height = picture.height;
    if (!previewPixels(width, height, jpeg: jpeg)) return null;
    final shorter = min(width, height), target = min(side, 4 * side * shorter ~/ max(width, height));
    codec = await picture.instantiateCodec(
      targetWidth: shorter <= target || width > height ? null : target,
      targetHeight: shorter <= target || width <= height ? null : target);
    // The frames of an animation always come in full size, so it keeps its icon.
    if (codec.frameCount != 1) return null;
    return (await codec.getNextFrame()).image;
  } catch (_) {
    return null; // Damaged, or not a picture at all.
  } finally {
    codec?.dispose();
    picture?.dispose();
    buffer.dispose();
  }
}

bool _startsAsJpeg(List<int> start) => start.length > 1 && start[0] == 0xff && start[1] == 0xd8;

// The last small pictures, so a list that is opened again does not decode
// them again. One picture is decoded at a time.
class Thumbnails {
  // Both limits count: one picture can take many times more than another.
  static const room = 120, roomBytes = 24 << 20, side = 132, largeSide = 264;
  static final _kept = <String, ui.Image>{};
  static int _bytes = 0;
  static Future<void>? _turn; // null while the queue is empty

  @visibleForTesting
  static (int, int) get kept => (_kept.length, _bytes);

  static int _weight(ui.Image image) => image.width * image.height * 4;

  static void _drop(String key) {
    final image = _kept.remove(key);
    if (image == null) return;
    _bytes -= _weight(image);
    image.dispose();
  }

  static void _keep(String key, ui.Image image) {
    _drop(key);
    _kept[key] = image;
    _bytes += _weight(image);
    while (_kept.length > room || _bytes > roomBytes) {
      _drop(_kept.keys.first);
    }
  }

  static ui.Image? _find(String key) {
    final image = _kept.remove(key);
    if (image == null) return null;
    _kept[key] = image; // the most recently used is last
    return image.clone();
  }

  // The caller disposes the result. [wanted] is asked when the turn comes,
  // because the row may be gone by then.
  static Future<ui.Image?> of(String name, {String? path, Uint8List? bytes, required int side,
      bool Function()? wanted}) async {
    final turn = _turn, done = Completer<void>();
    _turn = done.future;
    await turn;
    try {
      if (wanted?.call() == false) return null;
      if (path == null) {
        if (bytes == null || !canPreview(name, bytes.length)) return null;
        return await decodeSmall(await ui.ImmutableBuffer.fromUint8List(bytes), side: side, jpeg: _startsAsJpeg(bytes));
      }
      // Android gives an address of a saved file that only the system can
      // open, so its picture was put here before (remember).
      final ready = _find('$side $path');
      if (ready != null) return ready;
      final file = File(path), stat = await file.stat();
      if (stat.type != FileSystemEntityType.file || !canPreview(name, stat.size)) return null;
      final key = '$side ${stat.size} ${stat.modified.microsecondsSinceEpoch} $path';
      final known = _find(key);
      if (known != null) return known;
      final start = await file.openRead(0, 2).expand((part) => part).toList();
      final image = await decodeSmall(await ui.ImmutableBuffer.fromFilePath(path), side: side, jpeg: _startsAsJpeg(start));
      if (image == null) return null;
      final copy = image.clone();
      _keep(key, image);
      return copy;
    } catch (_) {
      return null; // Moved, deleted or not readable: the icon stays.
    } finally {
      if (identical(_turn, done.future)) _turn = null;
      done.complete();
    }
  }

  static void remember(String address, ui.Image image) => _keep('$largeSide $address', image);

  // For a caller that cannot wait longer than [limit]. Without a turn by then
  // the picture is not made at all; one that comes too late is let go. Never
  // fails: the file itself is already saved.
  static Future<ui.Image?> within(Duration limit, Future<ui.Image?> Function(bool Function() wanted) make) {
    var late = false;
    final made = make(() => !late).then<ui.Image?>((image) => image, onError: (Object _) => null);
    return made.timeout(limit, onTimeout: () {
      late = true;
      unawaited(made.then((image) => image?.dispose()));
      return null;
    });
  }
}

// The picture of a photo, or the usual icon. A [large] one only adds to a
// screen that already names the file, so without a picture it is not there.
class FilePicture extends StatefulWidget {
  const FilePicture(this.name, {super.key, this.path, this.bytes, this.size = 40, this.large = false});
  final String name;
  final String? path;
  final Uint8List? bytes;
  final double size;
  final bool large;

  @override
  State<FilePicture> createState() => _FilePictureState();
}

class _FilePictureState extends State<FilePicture> {
  ui.Image? image;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(FilePicture old) {
    super.didUpdateWidget(old);
    if (old.path == widget.path && old.name == widget.name && identical(old.bytes, widget.bytes)) return;
    image?.dispose();
    image = null;
    unawaited(_load());
  }

  Future<void> _load() async {
    final request = ++_request;
    if (fileKind(widget.name) != FileKind.image) return;
    bool wanted() => mounted && request == _request;
    final loaded = await Thumbnails.of(widget.name, path: widget.path, bytes: widget.bytes,
      side: widget.large ? Thumbnails.largeSide : Thumbnails.side, wanted: wanted);
    if (loaded == null) return;
    if (wanted()) {
      setState(() => image = loaded);
    } else {
      loaded.dispose();
    }
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = this.image;
    if (image == null) return widget.large ? const SizedBox.shrink() : FileBadge(widget.name, size: widget.size);
    return Semantics(
      label: fileTypeLabel(widget.name, Localizations.maybeLocaleOf(context)?.languageCode != 'pl'),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.size * .34),
        child: RawImage(image: image, width: widget.size, height: widget.size, fit: BoxFit.cover,
          filterQuality: FilterQuality.medium),
      ),
    );
  }
}
