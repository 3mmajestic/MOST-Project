import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show Uint8List;
import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// What happens on the list when files are added, on Windows and Android.

PlatformFile _file(String name, int size, {String folder = '/dane'}) =>
    PlatformFile(name: name, path: '$folder/$name', size: size);

void main() {
  test('The same file is listed once, files from two folders stay apart', () {
    final files = <PlatformFile>[];
    addToList(files, [_file('a.txt', 1), _file('b.txt', 2), _file('a.txt', 1)]);
    addToList(files, [_file('a.txt', 1), _file('a.txt', 1, folder: '/inne')]);
    expect([for (final file in files) file.path], ['/dane/a.txt', '/dane/b.txt', '/inne/a.txt']);
  });

  test('A file that changed on disk replaces its old entry in place', () {
    final files = <PlatformFile>[];
    addToList(files, [_file('raport.pdf', 100), _file('b.txt', 2)]);
    final changed = _file('raport.pdf', 250);
    addToList(files, [changed]);
    expect(files, hasLength(2));
    expect(identical(files.first, changed), isTrue);
    expect(files.first.size, 250);
  });

  test('An entry on its way is never replaced', () {
    final sending = _file('film.mp4', 100);
    final files = <PlatformFile>[sending];
    addToList(files, [_file('film.mp4', 300)], moving: [sending]);
    expect([for (final file in files) file.size], [100, 300]);
    expect(identical(files.first, sending), isTrue);
    // The next version replaces only the one that waits.
    addToList(files, [_file('film.mp4', 400)], moving: [sending]);
    expect([for (final file in files) file.size], [100, 400]);
  });

  test('Files without a path are told apart by themselves, not by name', () {
    PlatformFile made(int size) => PlatformFile(name: 'Tekst.txt', size: size, bytes: Uint8List(size));
    final first = made(3), files = <PlatformFile>[];
    addToList(files, [first, made(3), first]);
    expect(files, hasLength(2));
  });
}
