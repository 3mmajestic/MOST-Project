part of 'main.dart';

// Shown when MOST starts, before anything else, until the user accepts the
// risk of a development build. It returns after every update. Declining
// closes the app. The same widget is used on Windows and Android.
const riskRed = Color(0xffe5484d);
const riskRedLight = Color(0xffc4313a);

class RiskNotice extends StatefulWidget {
  const RiskNotice({super.key, required this.english, required this.light, required this.version,
    required this.onAccept, required this.onQuit, this.titleBar = Offset.zero});
  final bool english, light;
  final String version;
  final VoidCallback onAccept, onQuit;
  // See Veil.
  final Offset titleBar;

  @override
  State<RiskNotice> createState() => _RiskNoticeState();
}

class _RiskNoticeState extends State<RiskNotice> {
  bool understood = false;

  String t(String pl, String en) => widget.english ? en : pl;

  @override
  Widget build(BuildContext context) {
    final light = widget.light;
    final red = light ? riskRedLight : riskRed;
    final panel = light ? Colors.white : const Color(0xff1b1d22);
    final text = light ? const Color(0xff17181c) : const Color(0xfff4f2ee);
    final muted = light ? const Color(0xff626573) : const Color(0xffb3b5bd);
    final narrow = MediaQuery.sizeOf(context).width < 460;
    final body = narrow ? 13.0 : 13.5;
    Widget point(IconData icon, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 1, right: 10), child: Icon(icon, size: 17, color: red)),
        Expanded(child: Text(value, style: TextStyle(color: text, height: 1.4, fontSize: body))),
      ]),
    );
    return Stack(key: const ValueKey('risk'), fit: StackFit.expand, children: [
      Positioned.fill(child: Veil(light: light, strong: true, titleBar: widget.titleBar)),
      // Large system font sizes still fit on a phone screen.
      MediaQuery.withClampedTextScaling(maxScaleFactor: 1.1, child: SafeArea(child: Center(child: Padding(
        padding: EdgeInsets.all(narrow ? 14 : 20) + EdgeInsets.only(top: widget.titleBar.dy),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Material(
            color: panel,
            elevation: 16,
            shadowColor: Colors.black54,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: red.withValues(alpha: .7))),
            child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(height: 4, color: red),
              Padding(padding: EdgeInsets.fromLTRB(narrow ? 16 : 20, 16, narrow ? 16 : 20, 14), child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Container(
                    width: 38, height: 38,
                    decoration: BoxDecoration(color: red.withValues(alpha: .14), shape: BoxShape.circle),
                    child: Icon(Icons.warning_amber_rounded, color: red, size: 22)),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t('Wersja rozwojowa', 'Development build'),
                      style: TextStyle(color: text, fontSize: narrow ? 18 : 19, fontWeight: FontWeight.w800, letterSpacing: -.3)),
                    Text('MOST ${widget.version} · ${t('do testów', 'for testing')}',
                      style: TextStyle(color: red, fontWeight: FontWeight.w700, fontSize: 12)),
                  ])),
                ]),
                const SizedBox(height: 14),
                point(Icons.bug_report_outlined, t('Możliwe błędy: transfer może się przerwać, a plik może zostać uszkodzony lub niezapisany.',
                    'Bugs are possible: a transfer can stop, and a file can be damaged or not saved.')),
                point(Icons.shield_outlined, t('Bez niezależnego audytu bezpieczeństwa. Nie przesyłaj poufnych danych ani jedynych kopii plików.',
                    'No independent security audit yet. Do not send confidential data or the only copy of a file.')),
                point(Icons.backup_outlined, t('Przed testami zrób kopię zapasową ważnych danych.',
                    'Back up important data before testing.')),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(color: red.withValues(alpha: .08), borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: red.withValues(alpha: .3))),
                  child: Text(t('MOST jest udostępniany „tak jak jest”, bez gwarancji. W zakresie dozwolonym przez prawo autor nie ponosi odpowiedzialności za szkody, utratę danych ani inne skutki korzystania z aplikacji.',
                      'MOST is provided “as is”, without warranty. To the extent permitted by law, the author is not liable for any damage, data loss or other consequences of using the app.'),
                    style: TextStyle(color: muted, height: 1.4, fontSize: 12)),
                ),
                const SizedBox(height: 6),
                InkWell(
                  key: const ValueKey('risk-understood'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() => understood = !understood),
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [
                    SizedBox(width: 32, height: 32, child: Checkbox(
                      value: understood, activeColor: red,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onChanged: (value) => setState(() => understood = value ?? false))),
                    const SizedBox(width: 8),
                    Expanded(child: Text(t('Rozumiem ryzyko i korzystam z MOST na własną odpowiedzialność.',
                        'I understand the risk and use MOST at my own responsibility.'),
                      style: TextStyle(color: text, fontWeight: FontWeight.w600, fontSize: body))),
                  ])),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  // Both labels shrink rather than clip on narrow screens.
                  Expanded(flex: 2, child: OutlinedButton(
                    key: const ValueKey('risk-quit'),
                    onPressed: widget.onQuit,
                    style: OutlinedButton.styleFrom(foregroundColor: text, minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 10)),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(t('Zamknij', 'Close'), maxLines: 1, softWrap: false)))),
                  const SizedBox(width: 10),
                  Expanded(flex: 3, child: FilledButton(
                    key: const ValueKey('risk-accept'),
                    onPressed: understood ? widget.onAccept : null,
                    style: FilledButton.styleFrom(backgroundColor: red, foregroundColor: Colors.white, minimumSize: const Size(0, 44),
                      disabledBackgroundColor: red.withValues(alpha: .22), disabledForegroundColor: Colors.white60,
                      padding: const EdgeInsets.symmetric(horizontal: 10)),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(t('Akceptuję ryzyko', 'I accept the risk'), maxLines: 1, softWrap: false)))),
                ]),
                const SizedBox(height: 8),
                Text(t('Pokażemy to ponownie po aktualizacji.', 'Shown again after the next update.'),
                  textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 11.5)),
              ])),
            ])),
          ),
        ),
      )))),
    ]);
  }
}
