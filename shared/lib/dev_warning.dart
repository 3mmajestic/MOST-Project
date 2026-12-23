part of 'main.dart';

// Shown when Flit starts, before anything else, until the user accepts the
// risk of a development build. It returns after every update. Declining
// closes the app. The same widget is used on Windows and Android.
const riskRed = Color(0xffc4313a);

class RiskNotice extends StatefulWidget {
  const RiskNotice({super.key, required this.english, required this.version,
    required this.onAccept, required this.onQuit});
  final bool english;
  final String version;
  final VoidCallback onAccept, onQuit;

  @override
  State<RiskNotice> createState() => _RiskNoticeState();
}

class _RiskNoticeState extends State<RiskNotice> {
  bool understood = false;

  String t(String pl, String en) => widget.english ? en : pl;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 460;
    final body = narrow ? 14.0 : 15.0;
    Widget point(IconData icon, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 1, right: 12), child: Icon(icon, size: 20, color: look.bad)),
        Expanded(child: Text(value, style: TextStyle(height: 1.4, fontSize: body))),
      ]),
    );
    return Stack(key: const ValueKey('risk'), fit: StackFit.expand, children: [
      const Positioned.fill(child: Veil(strong: true)),
      // Large system font sizes still fit on a phone screen.
      MediaQuery.withClampedTextScaling(maxScaleFactor: 1.1, child: SafeArea(child: Center(child: Padding(
        padding: EdgeInsets.all(narrow ? 12 : 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TileBox(color: riskRed, ink: Colors.white, padding: const EdgeInsets.fromLTRB(24, 22, 24, 22), child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Align(alignment: Alignment.centerLeft, child: Icon(Icons.warning_amber_rounded, size: 40, color: Colors.white)),
                const SizedBox(height: 14),
                Text(t('Wersja rozwojowa', 'Development build'), style: displayStyle(narrow ? 30 : 36, weight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text('Flit ${widget.version}, ${t('do testów', 'for testing')}', style: const TextStyle(fontWeight: FontWeight.w500)),
              ])),
            const SizedBox(height: 10),
            PanelTile(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              point(Icons.bug_report_outlined, t('Możliwe błędy: transfer może się przerwać, a plik może zostać uszkodzony lub niezapisany.',
                  'Bugs are possible: a transfer can stop, and a file can be damaged or not saved.')),
              point(Icons.shield_outlined, t('Bez niezależnego audytu bezpieczeństwa. Nie przesyłaj poufnych danych ani jedynych kopii plików.',
                  'No independent security audit yet. Do not send confidential data or the only copy of a file.')),
              point(Icons.backup_outlined, t('Przed testami zrób kopię zapasową ważnych danych.',
                  'Back up important data before testing.')),
              const SizedBox(height: 2),
              Text(t('Flit jest udostępniany „tak jak jest”, bez gwarancji. W zakresie dozwolonym przez prawo autor nie ponosi odpowiedzialności za szkody, utratę danych ani inne skutki korzystania z aplikacji.',
                  'Flit is provided “as is”, without warranty. To the extent permitted by law, the author is not liable for any damage, data loss or other consequences of using the app.'),
                style: TextStyle(color: look.muted, height: 1.4, fontSize: 12.5)),
              const SizedBox(height: 8),
              InkWell(
                key: const ValueKey('risk-understood'),
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() => understood = !understood),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(children: [
                  SizedBox(width: 32, height: 32, child: Checkbox(
                    value: understood,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: (value) => setState(() => understood = value ?? false))),
                  const SizedBox(width: 10),
                  Expanded(child: Text(t('Rozumiem ryzyko i korzystam z Flit na własną odpowiedzialność.',
                      'I understand the risk and use Flit at my own responsibility.'),
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: body, height: 1.35))),
                ])),
              ),
            ])),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(flex: 2, child: ActionTile(key: const ValueKey('risk-quit'), label: t('Zamknij', 'Close'), onPressed: widget.onQuit)),
              const SizedBox(width: 10),
              Expanded(flex: 3, child: ActionTile(key: const ValueKey('risk-accept'), color: brandOrange,
                label: t('Akceptuję ryzyko', 'I accept the risk'), onPressed: understood ? widget.onAccept : null)),
            ]),
          ])),
        ),
      )))),
    ]);
  }
}
