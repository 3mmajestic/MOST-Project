part of 'main.dart';

// Receiving without a question from the user's own devices. Off by default
// and turned on for one trusted device at a time (security_center.dart). The
// permission is kept in the trust list, so it is tied to the key of that
// device, covered by the list's HMAC, and gone when the device is forgotten:
// by hand, after 90 days unused, or with a new identity key.
//
// Nothing about the transfer changes: the free space, SHA-256, the history,
// the notice and Stop work as they do after a tap on "Accept".

// Only plain files: one that can run code, or that acts on what lies next to
// it, still needs a decision.
bool plainFile(String name) => !needsOwnFolder(name);

extension AutoReceive on MostHomeState {
  // The device of this session, when it may send without a question.
  TrustedDevice? get _sendsAlone {
    final peer = peerIdentity;
    if (peer == null || !verified || !peerTrusted || identityWarning) return null;
    // Asked again for every offer: the device may have been forgotten since.
    final known = trust.find(peer.key);
    return known != null && known.auto ? known : null;
  }

  // The offer on hand. A list counts as a whole: one file that needs a
  // decision, or a list this device was not shown, and the question stays.
  bool get arrivesWithoutAsking => _sendsAlone != null && plainFile(incomingName ?? '') &&
      (incomingCount <= 1 || (manifest.isNotEmpty && manifest.every((row) => plainFile(row.$1))));

  Future<void> _takeWithoutAsking(int serial) async {
    final device = _sendsAlone!;
    update(() {
      arrivesAlone = true;
      acceptGroup = manifest.length > 1;
      securityLog.add(SecurityLevel.info,
          'Przyjęto bez pytania od zaufanego urządzenia „${device.name}”',
          'Accepted without asking from the trusted device “${device.name}”');
      // Its progress, unless something else is being read or set.
      if (const {'', 'device', 'transfer'}.contains(shownPage)) showTransfer();
    });
    await answerOffer(true, serial: serial, alone: true);
  }

  // The folder went away since it was chosen: the question comes after all.
  void _askAfterAll() {
    update(() {
      arrivesAlone = acceptGroup = false;
      transferPhase = 'incoming';
    });
    tell('offer');
  }
}
