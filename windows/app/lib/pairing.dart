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

// "Add with a QR code": the code of this computer for a phone to scan, and
// its addresses for typing in by hand.
extension PairingPage on MostHomeState {
  Widget linkPage() {
    final local = [for (final address in addresses) if (pairingQr(address) != null) address];
    final shown = local.contains(shownQr) ? shownQr : local.firstOrNull;
    final code = shown == null || socket == null ? null : pairingCodeFor(shown);
    return listPage(tr('Dodaj urządzenie', 'Add a device'), [
      LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 620;
        final picture = TileBox(color: deviceTones[1].tile, radius: 32, child: Center(child: code == null
          ? SizedBox(height: 230, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: Align(alignment: Alignment.bottomLeft, child: BigTitle(
                socket == null ? tr('Najpierw włącz\nwidoczność', 'Turn visibility\non first') : tr('Brak sieci', 'No network'), size: 40))),
              const SizedBox(height: 12),
              Text(socket == null ? tr('Kod prowadzi do tego komputera w sieci lokalnej.', 'The code leads to this computer on the local network.')
                : tr('Połącz komputer z siecią lokalną, a pokażę kod.', 'Connect this computer to a local network to show a code.'),
                style: const TextStyle(height: 1.4)),
              const SizedBox(height: 14),
              if (socket == null) PillRow(children: [Pill(tr('Włącz', 'Turn on'), onPressed: starting ? null : () => setVisible(true))]),
            ]))
          : Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
              // The fixed box: the row above asks for its height.
              child: SizedBox.square(dimension: 230, child: QrImageView(data: code, size: 230, padding: EdgeInsets.zero,
                backgroundColor: Colors.white, semanticsLabel: tr('Kod QR tego komputera', 'QR code of this computer'))))));
        final words = PanelTile(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Zeskanuj telefonem', 'Scan with a phone'), style: displayStyle(24)),
          const SizedBox(height: 8),
          Text(tr('Otwórz Flit na telefonie, wybierz „Dodaj kodem QR” i zeskanuj. Urządzenia połączą się bez porównywania kodu i się zapamiętają.',
            'Open Flit on the phone, choose “Add with a QR code” and scan. The devices connect without comparing a code and remember each other.'),
            style: const TextStyle(height: 1.45)),
          const SizedBox(height: 10),
          Text(tr('Kod jest jednorazowy. Pokazuj go tylko swojemu telefonowi: kto go zeskanuje, połączy się bez pytania.',
            'The code works once. Show it only to your own phone: whoever scans it connects without asking.'),
            style: TextStyle(color: look.muted, fontSize: 14, height: 1.45)),
        ]));
        return wide
            ? IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: picture), const SizedBox(width: 14), Expanded(child: words)]))
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [picture, const SizedBox(height: 10), words]);
      }),
      PanelTile(padding: const EdgeInsets.fromLTRB(20, 16, 12, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(tr('Adresy tego komputera', 'Addresses of this computer'), style: displayStyle(20))),
          TextButton(onPressed: refreshNetwork, child: Text(tr('Odśwież', 'Refresh'))),
        ]),
        if (addresses.isEmpty) Text(tr('Brak wykrytego adresu IPv4', 'No IPv4 address found'), style: TextStyle(color: look.muted)),
        for (final address in addresses) Row(children: [
          Expanded(child: SelectableText(address, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
          if (local.length > 1 && local.contains(address)) TextButton(
            onPressed: address == shown ? null : () => update(() => shownQr = address),
            child: Text(address == shown ? tr('Pokazany', 'Shown') : tr('Pokaż kod', 'Show the code'))),
          IconButton(tooltip: tr('Kopiuj adres IP', 'Copy IP address'), onPressed: () => copyAddress(address),
            icon: const Icon(Icons.copy_rounded, size: 20)),
        ]),
      ])),
    ]);
  }
}
