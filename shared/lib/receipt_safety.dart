part of 'main.dart';

// Check the full X25519 result before deriving any session keys.
bool usableSharedSecret(List<int> bytes) {
  if (bytes.length != 32) return false;
  var combined = 0;
  for (final byte in bytes) {
    combined |= byte;
  }
  return combined != 0;
}

final _unsafeDisplay = RegExp(
  r'[\x7f-\x9f\u00ad\u061c\u200b\u200e\u200f\u2028-\u202e\u2060-\u206f\ufeff]',
);

bool validDeviceLabel(String value) =>
    value.length <= 64 && value.trim().isNotEmpty &&
    !RegExp(r'[\x00-\x1f]').hasMatch(value) && !_unsafeDisplay.hasMatch(value);

// An extension is a reason for extra review, never proof that a file is safe.
const _reviewTypes = {
  'apk', 'apks', 'xapk', 'apkm', 'aab', 'exe', 'com', 'scr', 'msi',
  'msp', 'mst', 'msix', 'msixbundle', 'appx', 'appxbundle', 'appinstaller',
  'bat', 'cmd', 'ps1', 'psm1', 'psd1', 'vbs', 'vbe', 'js', 'jse', 'wsf',
  'wsh', 'hta', 'reg', 'lnk', 'url', 'scf', 'pif', 'cpl', 'dll', 'sys',
  'jar', 'sh', 'py', 'chm', 'inf', 'msc', 'docm', 'xlsm', 'pptm', 'xlam',
  'iso', 'img', 'vhd', 'vhdx', 'rdp', 'application', 'gadget',
  // Further types that run code, change settings or open active content.
  'vb', 'ws', 'wsc', 'sct', 'shb', 'shs', 'msh', 'msh1', 'msh2', 'mshxml',
  'ps1xml', 'ps2', 'ps2xml', 'psc1', 'psc2', 'appref-ms', 'settingcontent-ms',
  'library-ms', 'search-ms', 'searchconnector-ms', 'diagcab', 'ppkg', 'cab',
  'xll', 'xla', 'xlm', 'xltm', 'dotm', 'potm', 'ppsm', 'ppam', 'sldm',
  'mde', 'mdb', 'accde', 'ade', 'adp', 'one', 'mht', 'mhtml',
  'htm', 'html', 'xht', 'xhtml', 'svg', 'website', 'xbap', 'jnlp', 'hlp',
  'ins', 'isp', 'job', 'cer', 'crt', 'der', 'p7b', 'mobileconfig',
  'deb', 'rpm', 'dmg', 'pkg', 'app', 'command', 'run', 'so', 'dylib',
  // Launchers, packages and scripts of Linux.
  'desktop', 'appimage', 'flatpak', 'flatpakref', 'flatpakrepo', 'snap', 'pet', 'pup', 'slp', 'shar',
  'bash', 'csh', 'fish', 'ksh', 'tcsh', 'zsh', 'efi',
  // Scripts of programs that are often installed, add-ons, phone programs.
  'pl', 'rb', 'lua', 'tcl', 'php', 'pyc', 'pyd', 'pyo', 'pyw', 'pyz', 'pyzw', 'ahk', 'au3', 'a3x',
  'class', 'crx', 'oxt', 'vsix', 'vsto', 'dex', 'ipa',
  // What is left of the lists of Outlook (blocked attachments) and Chrome
  // (dangerous downloads), without types that are mostly plain data.
  'accda', 'accdb', 'accdr', 'appcontent-ms', 'asp', 'aspx', 'bas', 'bgi', 'cdxml', 'chi', 'cnt', 'diagcfg',
  'diagpkg', 'fxp', 'grp', 'hpj', 'htc', 'htt', 'inx', 'iqy', 'isu', 'its', 'mad', 'maf', 'mag', 'mam', 'maq',
  'mar', 'mas', 'mau', 'mav', 'maw', 'mcf', 'mda', 'mdt', 'mdw', 'mdz', 'mmc', 'mof', 'msh1xml', 'msh2xml',
  'msu', 'ops', 'osd', 'paf', 'pcd', 'plg', 'prf', 'prg', 'printerexport', 'psdm1', 'pssc', 'rgs', 'slk', 'u3p',
  'udl', 'vbp', 'vbscript', 'vsdm', 'vsmacros', 'vssm', 'vstm', 'vsw', 'webpnp', 'wsb', 'xlsb', 'xnk', 'xrm-ms',
  'xsl',
};

String? reviewExtension(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0) return null;
  final suffix = name.substring(dot + 1).toLowerCase();
  return _reviewTypes.contains(suffix) ? suffix : null;
}

// Files that act on what lies next to them: a program loads libraries and
// settings from its own folder, Explorer reads desktop.ini, shortcuts and
// themes of every folder it shows. On Linux and Android a name that starts
// with a dot does the same (.hidden, .nomedia), or runs at the next login
// (.bash_profile). These keep a folder of their own.
const _sideTypes = {
  'config', 'manifest', 'local', 'drv', 'ocx', 'ax', 'theme', 'themepack', 'deskthemepack',
};

bool needsOwnFolder(String name) {
  final lower = name.toLowerCase();
  final dot = lower.lastIndexOf('.');
  return reviewExtension(name) != null || lower == 'desktop.ini' || lower.startsWith('.') ||
      (dot >= 0 && _sideTypes.contains(lower.substring(dot + 1)));
}

bool canApproveTogether(List<(String, int)> rows) =>
    rows.isNotEmpty && rows.every((row) => reviewExtension(row.$1) == null);

extension ReceiptSafety on MostHomeState {
  String get receiptButton {
    final accept = tr('Odbierz', 'Accept');
    if (acceptGroup && canApproveTogether(manifest)) return '$accept ${filesWord(manifest.length, english)}';
    final suffix = reviewExtension(incomingName ?? '');
    return suffix == null ? accept : '$accept .$suffix';
  }

  Widget receiptWarning(String name) {
    final suffix = reviewExtension(name);
    if (suffix == null && (manifest.isEmpty || canApproveTogether(manifest))) {
      return const SizedBox.shrink();
    }
    final message = suffix == null
        ? tr('Lista zawiera plik wymagający uwagi. Potwierdź każdy plik osobno.',
            'This list includes a file requiring review. Confirm each file separately.')
        : tr('Plik .$suffix może uruchomić kod lub zmienić ustawienia. Przyjmij go tylko, jeśli się go spodziewasz i ufasz nadawcy.',
            'A .$suffix file may run code or change settings. Accept only if expected and from a trusted sender.');
    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(color: const Color(0xffffd9b0), borderRadius: BorderRadius.circular(16)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.warning_amber_rounded, color: tileInk, size: 24),
        const SizedBox(width: 10),
        Expanded(child: Text(message, style: const TextStyle(color: tileInk, fontSize: 14.5, height: 1.4,
          fontWeight: FontWeight.w500))),
      ]),
    );
  }
}
