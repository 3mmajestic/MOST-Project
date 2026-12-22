part of 'main.dart';

// An icon and colour for a file, from its extension only. Purely visual:
// nothing is opened, and nothing is trusted because of a name.
enum FileKind { image, video, audio, archive, pdf, document, sheet, slides, code, app, text, other }

const _kinds = <FileKind, List<String>>{
  FileKind.image: ['jpg', 'jpeg', 'png', 'gif', 'webp', 'heic', 'heif', 'bmp', 'tif', 'tiff', 'svg', 'raw', 'dng', 'avif', 'ico'],
  FileKind.video: ['mp4', 'mov', 'mkv', 'avi', 'webm', 'm4v', '3gp', 'wmv', 'flv', 'mpg', 'mpeg', 'ts'],
  FileKind.audio: ['mp3', 'wav', 'flac', 'aac', 'm4a', 'ogg', 'opus', 'wma', 'aiff', 'mid', 'midi'],
  FileKind.archive: ['zip', 'rar', '7z', 'tar', 'gz', 'tgz', 'bz2', 'xz', 'zst', 'iso', 'cab'],
  FileKind.pdf: ['pdf'],
  FileKind.document: ['doc', 'docx', 'odt', 'rtf', 'pages', 'epub'],
  FileKind.sheet: ['xls', 'xlsx', 'ods', 'csv', 'tsv', 'numbers'],
  FileKind.slides: ['ppt', 'pptx', 'odp', 'key'],
  FileKind.code: ['dart', 'kt', 'java', 'py', 'js', 'ts', 'tsx', 'jsx', 'html', 'css', 'json', 'xml', 'yaml', 'yml',
    'c', 'cpp', 'h', 'cs', 'go', 'rs', 'swift', 'php', 'rb', 'sh', 'ps1', 'bat', 'sql', 'toml', 'ini'],
  FileKind.app: ['apk', 'aab', 'exe', 'msi', 'msix', 'appx', 'dmg', 'pkg', 'deb', 'rpm', 'appimage'],
  FileKind.text: ['txt', 'md', 'log', 'srt', 'nfo'],
};

FileKind fileKind(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return FileKind.other;
  final ext = name.substring(dot + 1).toLowerCase();
  for (final entry in _kinds.entries) {
    if (entry.value.contains(ext)) return entry.key;
  }
  return FileKind.other;
}

IconData fileKindIcon(FileKind kind) => switch (kind) {
  FileKind.image => Icons.image_outlined,
  FileKind.video => Icons.movie_outlined,
  FileKind.audio => Icons.music_note_outlined,
  FileKind.archive => Icons.folder_zip_outlined,
  FileKind.pdf => Icons.picture_as_pdf_outlined,
  FileKind.document => Icons.description_outlined,
  FileKind.sheet => Icons.table_chart_outlined,
  FileKind.slides => Icons.slideshow_outlined,
  FileKind.code => Icons.code,
  FileKind.app => Icons.apps_outlined,
  FileKind.text => Icons.notes_outlined,
  FileKind.other => Icons.insert_drive_file_outlined,
};

// Readable on both the light and the dark theme.
Color fileKindColor(FileKind kind) => switch (kind) {
  FileKind.image => const Color(0xff3b9ae1),
  FileKind.video => const Color(0xffe0566b),
  FileKind.audio => const Color(0xffa66be0),
  FileKind.archive => const Color(0xffd29a2e),
  FileKind.pdf => const Color(0xffe0533d),
  FileKind.document => const Color(0xff3f7fe0),
  FileKind.sheet => const Color(0xff2f9e63),
  FileKind.slides => const Color(0xffe07a2f),
  FileKind.code => const Color(0xff6b78d6),
  FileKind.app => const Color(0xff26a69a),
  FileKind.text || FileKind.other => const Color(0xff8a8f99),
};

String fileExtension(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  final ext = name.substring(dot + 1);
  return ext.length > 5 ? '' : ext.toUpperCase();
}

String fileKindName(FileKind kind, bool english) => switch (kind) {
  FileKind.image => english ? 'Image' : 'Obraz',
  FileKind.video => english ? 'Video' : 'Wideo',
  FileKind.audio => english ? 'Audio' : 'Dźwięk',
  FileKind.archive => english ? 'Archive' : 'Archiwum',
  FileKind.pdf => english ? 'PDF document' : 'Dokument PDF',
  FileKind.document => english ? 'Document' : 'Dokument',
  FileKind.sheet => english ? 'Spreadsheet' : 'Arkusz',
  FileKind.slides => english ? 'Presentation' : 'Prezentacja',
  FileKind.code => english ? 'Code' : 'Kod',
  FileKind.app => english ? 'App' : 'Aplikacja',
  FileKind.text => english ? 'Text' : 'Tekst',
  FileKind.other => english ? 'File' : 'Plik',
};

// "Image · JPG", or just the kind when the name has no usable extension.
String fileTypeLabel(String name, bool english) {
  final kind = fileKind(name);
  final ext = fileExtension(name);
  if (kind == FileKind.pdf) return fileKindName(kind, english);
  return ext.isEmpty ? fileKindName(kind, english) : '${fileKindName(kind, english)} · $ext';
}

// A tinted tile with the file's icon; from 40 px up it also names the extension.
class FileBadge extends StatelessWidget {
  const FileBadge(this.name, {super.key, this.size = 36});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final kind = fileKind(name);
    final color = fileKindColor(kind);
    final ext = size >= 40 ? fileExtension(name) : '';
    return Semantics(
      label: fileTypeLabel(name, Localizations.maybeLocaleOf(context)?.languageCode != 'pl'),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color.withValues(alpha: .15),
          borderRadius: BorderRadius.circular(size * .28),
          border: Border.all(color: color.withValues(alpha: .32)),
        ),
        child: ext.isEmpty
            ? Icon(fileKindIcon(kind), color: color, size: size * .54)
            : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(fileKindIcon(kind), color: color, size: size * .44),
                SizedBox(height: size * .02),
                Text(ext, maxLines: 1, style: TextStyle(color: color, fontSize: size * .19,
                  fontWeight: FontWeight.w800, letterSpacing: .3, height: 1)),
              ]),
      ),
    );
  }
}

// One file as a small card: badge, name and "type · size".
class FileTile extends StatelessWidget {
  const FileTile(this.name, {super.key, required this.english, this.detail, this.badge = 44, this.trailing});
  final String name;
  final bool english;
  final String? detail;
  final double badge;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final color = fileKindColor(fileKind(name));
    final line = [fileTypeLabel(name, english), if (detail != null && detail!.isNotEmpty) detail!].join(' · ');
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ink.withValues(alpha: .10)),
      ),
      child: Row(children: [
        FileBadge(name, size: badge),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(name, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 14.5, height: 1.3)),
          const SizedBox(height: 2),
          Text(line, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: ink.withValues(alpha: .62), fontSize: 12.5)),
        ])),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ]),
    );
  }
}
