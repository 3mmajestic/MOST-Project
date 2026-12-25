import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:most/main.dart';

// Every Polish status written in the code must have an English text in the
// shared table, so neither app shows Polish to English users. The same test
// and table are used on Windows and Android.

final _contexts = [
  RegExp(r"reason: '([^'$]+)'"),
  RegExp(r"status: '([^'$]+)'"),
  RegExp(r"(?:transfer|connection|discovery)Status = '([^'$]+)'"),
  RegExp(r"[^\w.]error\('([^'$]+)'\)"),
  RegExp(r"stopOutgoing\('([^'$]+)'\)"),
  RegExp(r"stopEnded\('([^'$]+)'\)"),
  RegExp(r"fail\('([^'$]+)'\)"),
  // Values of the switches that turn errors into statuses.
  RegExp(r"=> '([^'$]*[ąćęłńóśźżĄĆĘŁŃÓŚŹŻ][^'$]*)'"),
];

void main() {
  test('Every status in the code has an English translation', () {
    final files = Directory('lib').listSync().whereType<File>().where((f) => f.path.endsWith('.dart'));
    expect(files, isNotEmpty);
    final missing = <String>{};
    for (final file in files) {
      final source = file.readAsStringSync();
      for (final pattern in _contexts) {
        for (final match in pattern.allMatches(source)) {
          final text = match.group(1)!;
          // English-only texts, and messages built with tr() elsewhere.
          if (!RegExp(r'[ąćęłńóśźżĄĆĘŁŃÓŚŹŻ]').hasMatch(text) && !_polishWords.hasMatch(text)) continue;
          if (translateStatus(text) == text) missing.add('${file.path}: $text');
        }
      }
    }
    expect(missing, isEmpty, reason: 'Add these to messages.dart');
  });

  test('New reliability messages are translated', () {
    for (final text in [
      'Odbiorca ma za mało wolnego miejsca na ten plik',
      'Nadawca anulował transfer',
      'Odbiorca anulował transfer',
      'Zmieniono sieć. Połączenie zostało zakończone.',
      'Połączenie zostało przerwane. Wyślij plik ponownie, aby dokończyć od miejsca przerwania.',
      'Nie widać tego urządzenia w sieci',
      'To urządzenie ma starszą wersję Flita: jeden plik na raz. Ponów, aby wysłać resztę.',
    ]) {
      expect(translateStatus(text), isNot(text));
    }
  });
}

final _polishWords = RegExp(r'\b(Brak|Nie|Gotowy|Odbieranie|Wysyłanie|Plik|Transfer|Rozłączono|Wyłączone)\b');
