part of 'main.dart';

// One table of status messages for Windows and Android, so both apps say
// the same thing in both languages. Statuses are kept in Polish and
// translated when shown. messages_test.dart checks that every status in the
// code has an English text.

String translateStatus(String value) {
  final direct = _messages[value];
  if (direct != null) return direct;
  for (final entry in _prefixes.entries) {
    if (value.startsWith(entry.key)) {
      return entry.value + value.substring(entry.key.length);
    }
  }
  return value;
}

const _prefixes = {
  'Błąd nasłuchiwania TCP: ': 'TCP listener error: ',
  'Błąd portu TCP: ': 'TCP port error: ',
  'Przychodzący plik: ': 'Incoming file: ',
  'Nie udało się uruchomić UDP ': 'UDP startup failed ',
  'UDP uruchomione na porcie ': 'UDP listening on port ',
  'Błąd TX → ': 'TX error → ',
};
const _messages = {
  'Brak połączenia': 'Not connected',
  'TCP gotowe · port 45874': 'TCP ready · port 45874',
  'Gotowy do transferu': 'Ready to transfer',
  'Anulowano transfer i rozłączono': 'Transfer cancelled and disconnected',
  'Zapisano plik. Upłynął czas wysyłania potwierdzenia.': 'File saved. Confirmation timed out.',
  'Limit czasu transferu': 'Transfer timed out',
  'Nieprawidłowy rozmiar pliku': 'Invalid file size',
  'Nazwa pliku jest niedozwolona lub za długa': 'Invalid or overly long file name',
  'Przygotowanie pliku…': 'Preparing file…',
  'Nie udało się odczytać pliku. Wybierz go ponownie.': 'Cannot read this file. Select it again.',
  'Rozmiar pliku uległ zmianie. Wybierz go ponownie.': 'File size changed. Select it again.',
  'Błąd przygotowania pliku': 'File preparation failed',
  'Oczekiwanie na odbiorcę': 'Waiting for the recipient',
  'Nie udało się wysłać oferty pliku': 'Failed to send file offer',
  'Transfer odrzucony': 'Transfer declined',
  'Odbieranie…': 'Receiving…',
  'Błąd wyboru folderu': 'Could not select the folder',
  'Nie udało się wysłać decyzji o odbiorze': 'Failed to send transfer decision',
  'Oba urządzenia wysyłają. Ponów próbę z jednego urządzenia.': 'Both devices are sending. Retry from one device.',
  // Sending to several devices (several.dart).
  'Nie widać tego urządzenia w sieci': 'This device is not visible on the network',
  'Nie udało się wysłać tekstu': 'Could not send the text',
  'To urządzenie ma starszą wersję Flita: jeden plik na raz. Ponów, aby wysłać resztę.':
      'This device has an older version of Flit: one file at a time. Try again to send the rest.',
  'Odbiorca odrzucił plik': 'The recipient declined the file',
  'Wysyłanie…': 'Sending…',
  'Oczekiwanie na potwierdzenie zapisu': 'Waiting for save confirmation',
  'Weryfikacja SHA-256 i zapis…': 'Checking SHA-256 and saving…',
  'Plik zapisany. Wysyłanie potwierdzenia…': 'Saved. Sending confirmation…',
  'SHA-256 OK · zapisano plik i wysłano potwierdzenie': 'SHA-256 OK · saved and acknowledged',
  'Odbiorca potwierdził zapis i SHA-256': 'Save and SHA-256 confirmed by recipient',
  'Obie strony potwierdziły kod': 'Both devices approved',
  'Czas weryfikacji minął · połącz ponownie': 'Verification timed out · reconnect',
  'Uzgadnianie kluczy…': 'Exchanging keys…',
  'Zapisano plik, ale nie udało się potwierdzić odbioru': 'Saved, but confirmation failed',
  'Nie otrzymano potwierdzenia zapisu': 'Save confirmation not received',
  'Druga strona zakończyła sesję': 'The other device ended the session',
  'Połączenie zostało przerwane': 'Connection interrupted',
  'Drugie urządzenie nie przyjęło połączenia. Może być połączone z innym. Rozłącz je tam albo spróbuj za chwilę.': 'The other device did not take the connection. It may be connected to another one. Disconnect it there or try again in a moment.',
  'Porównaj kod na obu urządzeniach': 'Compare the code on both screens',
  'Druga strona zaakceptowała kod': 'The other device approved',
  'Błąd zapisu. Sprawdź uprawnienia i wolne miejsce w folderze.': 'Save failed. Check permissions and free space.',
  'Niezgodna suma SHA-256. Plik nie został zapisany.': 'SHA-256 mismatch. File not saved.',
  'Niepoprawna nazwa, rozmiar lub suma kontrolna pliku': 'Invalid file name, size or checksum',
  'Niekompletne lub niepoprawne dane pliku': 'Incomplete or invalid data',
  'Transfer przed obustronną weryfikacją': 'Transfer before mutual verification',
  'Nieprawidłowy klucz urządzenia. Połączenie odrzucone.': 'Invalid device key. Connection rejected.',
  'Druga strona ma starszą wersję (dawniej MOST). Zaktualizuj aplikację na obu urządzeniach.': 'The other device has an older version (formerly MOST). Update the app on both devices.',
  'Druga strona nie odpowiedziała. Połącz ponownie.': 'The other device did not respond. Connect again.',
  'Nie udało się potwierdzić tożsamości urządzenia. Połączenie odrzucone.': 'Could not confirm the device identity. Connection rejected.',
  'Tekst wysłany': 'Text sent',
  'Dodano plik do kolejki': 'File added to the queue',
  'Tego pliku nie ma już w tym miejscu. Wybierz go ponownie.': 'This file is no longer there. Choose it again.',
  'Otrzymano tekst. Pokaże się po zamknięciu tego okna.': 'A text arrived. It appears when you close this window.',
  'Rozłączono: nowy klucz tożsamości': 'Disconnected: new identity key',
  'Klucz urządzenia nie zgadza się z kodem QR. Połączenie przerwane.': 'The device key does not match the QR code. Connection stopped.',
  'Kod QR wygasł albo został już użyty. Pokaż go ponownie i zeskanuj jeszcze raz.': 'The QR code expired or was already used. Show it again and scan it once more.',
  'Skopiowano do schowka': 'Copied to the clipboard',
  'Nie udało się skopiować tekstu': 'Could not copy the text',
  'Połączenie spoza sieci lokalnej zostało odrzucone': 'A connection from outside the local network was rejected',
  'Niepoprawny komunikat protokołu': 'Invalid protocol message',
  'Łączenie…': 'Connecting…',
  'Nie udało się połączyć. Otwórz Flit na drugim urządzeniu i sprawdź, czy oba są w tej samej sieci.': 'Could not connect. Open Flit on the other device and check that both are on the same network.',
  'Wyłączone': 'Disabled',
  'Wyszukiwanie aktywne': 'Discovering',
  'Błąd UDP': 'UDP error',
  'Nie udało się wybrać plików.': 'Could not select files.',
  'Nie udało się odczytać masek podsieci; używam ogólnego broadcastu.': 'Subnet masks unavailable. Using global broadcast.',
  // Android only.
  'Anulowano zapis pliku.': 'File save cancelled.',
  'Poprzednie okno zapisu jest nadal otwarte.': 'A previous save dialog is still open.',
  'Nie udało się otworzyć okna zapisu.': 'Cannot open the save dialog.',
  'Błąd zapisu. Sprawdź uprawnienia i wolne miejsce.': 'Save failed. Check permissions and free space.',
  'Połączenie odrzucone': 'Connection declined',
  'Rozłączono': 'Disconnected',
  'Anulowano odbiór pliku': 'File reception cancelled',
  'Nie udało się uruchomić usługi transferu w tle. Pozostaw Flit na ekranie podczas przesyłania.': 'Keep Flit open. The background service could not start.',
  // Reliability: free space, resuming, cancelling, network changes.
  'Odbiorca ma za mało wolnego miejsca na ten plik': 'The recipient does not have enough free space for this file',
  'Nadawca anulował transfer': 'The sender cancelled the transfer',
  'Odbiorca anulował transfer': 'The recipient cancelled the transfer',
  'Połączenie zostało przerwane. Wyślij plik ponownie, aby dokończyć od miejsca przerwania.': 'Connection interrupted. Send the file again to continue where it stopped.',
  'Zmieniono sieć. Połączenie zostało zakończone.': 'The network changed. The session has ended.',
  'Port wykrywania jest zajęty przez poprzednie uruchomienie Flit. Zamknij Flit przyciskiem Wstecz i otwórz ponownie.': 'The discovery port is still held by an earlier Flit session. Close Flit with Back and open it again.',
  'Port połączeń jest zajęty przez poprzednie uruchomienie Flit. Zamknij Flit przyciskiem Wstecz i otwórz ponownie.': 'The connection port is still held by an earlier Flit session. Close Flit with Back and open it again.',
  'Port wykrywania jest zajęty. Zamknij Flit na liście aplikacji i otwórz ponownie.': 'The discovery port is busy. Close Flit in the app switcher and open it again.',
  'Port połączeń jest zajęty. Zamknij Flit na liście aplikacji i otwórz ponownie.': 'The connection port is busy. Close Flit in the app switcher and open it again.',
  'Nie udało się przeszukać sieci: iPhone blokuje ją dla Flit. Włącz: Ustawienia → Prywatność i ochrona → Sieć lokalna → Flit.': 'Could not search the network: iPhone blocks it for Flit. Turn it on: Settings → Privacy & Security → Local Network → Flit.',
  'Port wykrywania 45873 jest zajęty przez inny program.': 'Discovery port 45873 is used by another program.',
  'Port połączeń 45874 jest zajęty przez inny program.': 'Connection port 45874 is used by another program.',
  'Anulowano zapis pliku. Wyślij go ponownie, aby zapisać bez ponownego przesyłania.': 'Saving was cancelled. Send the file again to save it without transferring it again.',
};
