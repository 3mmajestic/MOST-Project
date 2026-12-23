part of 'main.dart';

class _ProfileEditor extends StatefulWidget {
  const _ProfileEditor({required this.hardware, required this.initial,
    required this.enabled, required this.english, required this.onSave});
  final String hardware;
  final PhoneProfile initial;
  final bool enabled, english;
  final Future<bool> Function(bool, PhoneProfile) onSave;

  @override
  State<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<_ProfileEditor> {
  late final model = TextEditingController(text: widget.initial.model);
  late bool enabled = widget.enabled;
  bool busy = false;
  String tr(String pl, String en) => widget.english ? en : pl;

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = PhoneProfile.clean(model.text);
    final tone = deviceTones[1];
    return AbsorbPointer(absorbing: busy, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // How this phone looks on the other device.
      SizedBox(height: 180, child: TileBox(color: tone.tile, radius: 32, padding: const EdgeInsets.all(24),
        art: [Positioned(right: -20, top: 20, child: LineIcon(Glyph.phone, size: 190, color: tone.shade, weight: 1.6))],
        child: Align(alignment: Alignment.bottomLeft, child: BigTitle(
          enabled && title.isNotEmpty ? inTwoLines(title) : 'Android', size: 40)))),
      const SizedBox(height: 10),
      PanelTile(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SwitchListTile(contentPadding: EdgeInsets.zero, value: enabled,
          title: Text(tr('Pokazuj model w sieci lokalnej', 'Show model on the local network')),
          onChanged: (v) => setState(() => enabled = v)),
        Text(tr('Przy włączonej widoczności inne urządzenia zobaczą zapisaną nazwę modelu. Jeśli Android podaje kod produktu, możesz wpisać nazwę handlową.',
          'While visibility is on, nearby devices can see your saved model if you enable sharing. You can replace a product code with its retail name.'),
          style: TextStyle(color: Look.of(context).muted, height: 1.4, fontSize: 14.5)),
        if (enabled) ...[
          const SizedBox(height: 16),
          Text(tr('Nazwa modelu', 'Model name'), style: const TextStyle(fontWeight: FontWeight.w500)),
          const SizedBox(height: 8),
          Semantics(label: tr('Nazwa modelu', 'Model name'), child: TextField(controller: model, maxLength: 64,
            onChanged: (_) => setState(() {}), decoration: InputDecoration(counterText: '',
              errorText: title.isEmpty ? tr('Wpisz model', 'Enter a model') : null))),
          if (widget.hardware.isNotEmpty && title != widget.hardware) TextButton(
            onPressed: () => setState(() => model.text = widget.hardware),
            child: Text('${tr("Przywróć", "Restore")}: ${widget.hardware}')),
        ],
      ])),
      const SizedBox(height: 10),
      ActionTile(color: brandOrange, glyph: Glyph.check, label: tr('Zapisz model', 'Save model'),
        onPressed: busy || (enabled && title.isEmpty) ? null : () async {
          setState(() => busy = true);
          final ok = await widget.onSave(enabled, PhoneProfile(title));
          if (mounted && !ok) setState(() => busy = false);
        }),
    ]));
  }
}
