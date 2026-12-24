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
  bool arrivesWithoutAsking(Map<String, dynamic> offer) {
    if (_sendsAlone == null || !plainFile(incomingName ?? '')) return false;
    if (manifest.isNotEmpty) return manifest.every((row) => plainFile(row.$1));
    // A single file only when nothing in the offer says otherwise. A version
    // without lists says nothing.
    final index = offer['index'], count = offer['count'];
    return !offer.containsKey('manifest') &&
        ((index == null && count == null) || (index == 1 && count == 1));
  }

  // Whether the rest of an accepted list goes on. A tap covers all of it;
  // without one the permission is checked again for each file, because it may
  // have been turned off, or the device forgotten, since the last one.
  bool get listGoesOn => canContinue && (!arrivesAlone || _sendsAlone != null);

  Future<void> _takeWithoutAsking(int serial) async {
    final device = _sendsAlone!;
    update(() {
      arrivesAlone = true;
      acceptGroup = manifest.length > 1;
      // Its progress, unless something else is being read or set.
      if (const {'', 'device', 'transfer'}.contains(shownPage)) showTransfer();
    });
    await answerOffer(true, serial: serial, alone: true);
    // Unless the question came after all, or the session ended meanwhile.
    if (!arrivesAlone) return;
    securityLog.add(SecurityLevel.info,
        'Przyjęto bez pytania od zaufanego urządzenia „${device.name}”',
        'Accepted without asking from the trusted device “${device.name}”');
  }

  // The folder is gone, or the permission was just taken back: the question
  // comes after all. Later files of a list are then asked for one by one.
  void _askAfterAll() {
    update(() {
      arrivesAlone = acceptGroup = false;
      consent = null;
      transferPhase = 'incoming';
    });
    tell('offer');
  }
}
