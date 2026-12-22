part of 'main.dart';

String? pairingQr(String raw) {
  final address = InternetAddress.tryParse(raw);
  if (address == null || address.type != InternetAddressType.IPv4 ||
      address.address != raw) {
    return null;
  }
  final b = address.rawAddress;
  if (b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
      (b[0] == 192 && b[1] == 168) || (b[0] == 169 && b[1] == 254)) {
    return 'most://connect/$raw';
  }
  return null;
}

extension PhoneCards on MostHomeState {
  Widget qrButton(String address) => IconButton(
    icon:Icon(shownQr == address ? Icons.close : Icons.qr_code_2),
    tooltip:shownQr == address ? tr('Ukryj QR','Hide QR') : tr('Pokaż QR dla telefonu','Show QR for phone'),
    onPressed:()=>update(()=>shownQr = shownQr == address ? null : address));

  Widget qrPreview(String data) => Column(children:[
    QrImageView(data:data,size:184,backgroundColor:Colors.white,
      semanticsLabel:tr('Adres lokalny MOST','Local MOST address')),
    const SizedBox(height:8),
    Text(tr('Na telefonie wybierz „Połącz przez QR lub IP” i zeskanuj kod: połączysz się bez porównywania kodu, a urządzenia się zapamiętają. Kod QR jest jednorazowy. Pokazuj go tylko swojemu telefonowi: kto go zeskanuje, połączy się bez pytania.',
        'On the phone, choose “Connect via QR or IP” and scan: you connect without comparing the code, and the devices remember each other. The QR code works once. Show it only to your own phone: whoever scans it connects without asking.'),
        textAlign:TextAlign.center,style:TextStyle(color:muted)),
  ]);

  PhoneProfile? hintForAddress(String address) {
    final matches = peers.entries.where((e)=>e.value.$2 == address);
    if (matches.length != 1) return null;
    return phones[matches.single.key];
  }
}
