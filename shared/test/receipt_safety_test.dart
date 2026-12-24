import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

void main() {
  test('Discovery labels reject hidden direction changes and extra lines', () {
    expect(validDeviceLabel('Pokój 2 📱'), isTrue);
    for (final name in ['   ', 'X' * 65, 'A\nB', 'A\u202eB', 'A\u2066B']) {
      expect(validDeviceLabel(name), isFalse);
    }
  });

  test('Reject empty, short and all-zero shared secrets', () {
    expect(usableSharedSecret([]), isFalse);
    expect(usableSharedSecret(List.filled(31, 1)), isFalse);
    expect(usableSharedSecret(List.filled(32, 0)), isFalse);
    expect(usableSharedSecret([...List.filled(31, 0), 1]), isTrue);
  });

  test('Reject misleading display controls in names and manifests', () {
    for (final mark in ['\u202e', '\u2066', '\ufeff', '\u200b', '\u0085', '\u2028', '\u061c']) {
      final name = 'obraz${mark}ek.jpg';
      expect(validTransferName(name), isFalse);
      expect(parseManifest([['ok', 1], [name, 2]], 2, 'ok', 1), isEmpty);
    }
    expect(validTransferName('Łódź 👩‍💻.jpg'), isTrue);
  });

  test('Review the final extension before granting or consuming consent', () {
    for (final name in ['foto.jpg.EXE', 'test.ApK', 'dokument.Ps1', 'link.lnk', 'a.xlsm']) {
      final rows = [('ok.jpg', 10), (name, 20)];
      expect(validTransferName(name), isTrue);
      expect(canApproveTogether(rows), isFalse);
      expect(QueueConsent(rows, 'folder').advance(
        {'repeat': true, 'count': 2, 'index': 2}, name, 20,
      ), isNull);
    }
    expect(canApproveTogether([('zdjęcie.png', 5), ('opis.txt', 0)]), isTrue);
    expect(canApproveTogether([]), isFalse);
  });

  test('Files that act on their neighbours get a folder of their own', () {
    for (final name in ['version.dll', 'winspool.DRV', 'setup.exe', 'Desktop.ini', 'setup.exe.config',
        'setup.exe.local', 'app.manifest', 'link.lnk', 'x.Theme', '.hidden', '.nomedia', '.Bash_Profile']) {
      expect(needsOwnFolder(name), isTrue, reason: name);
    }
    for (final name in ['zdjęcie.jpg', 'film.mkv', 'raport.pdf', 'paczka.zip', 'notatki', 'config', 'my-desktop.ini.txt']) {
      expect(needsOwnFolder(name), isFalse, reason: name);
    }
  });

  test('What can start something needs a decision on every system, plain files do not', () {
    for (final name in ['Flit.desktop', 'Program.AppImage', 'gra.flatpakref', 'paczka.snap', 'skrypt.zsh',
        'skrypt.PYW', 'skrypt.rb', 'dodatek.oxt', 'dodatek.vsix', 'poprawka.msu', 'arkusz.xlsb', 'dane.iqy',
        'appcontent.appcontent-ms', 'gra.ipa', 'skrypt.ahk', 'start.efi']) {
      expect(reviewExtension(name), isNotNull, reason: name);
      expect(needsOwnFolder(name), isTrue, reason: name);
    }
    for (final name in ['zdjęcie.HEIC', 'zdjęcie.dng', 'film.mov', 'muzyka.flac', 'napisy.srt', 'książka.epub',
        'umowa.docx', 'arkusz.xlsx', 'pokaz.pptx', 'umowa.odt', 'dane.csv', 'dane.json', 'dane.xml', 'ustawienia.ini',
        'projekt.psd', 'czcionka.ttf', 'kopia.7z', 'kopia.tar.gz', 'kopia.rar', 'wizyta.ics', 'kontakt.vcf',
        'wiadomość.eml', 'notatki.md', 'Dockerfile']) {
      expect(reviewExtension(name), isNull, reason: name);
      expect(needsOwnFolder(name), isFalse, reason: name);
    }
  });
}
