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
    return AbsorbPointer(absorbing:busy, child: Column(crossAxisAlignment:CrossAxisAlignment.stretch, children:[
      Text(tr('Model telefonu','Phone model'),style:const TextStyle(fontSize:26,fontWeight:FontWeight.bold)),
      const SizedBox(height:12),
      const Center(child:PhoneIcon(size:72)),
      const SizedBox(height:12),
      Text(title.isEmpty ? 'Android' : title,textAlign:TextAlign.center,
        style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
      const SizedBox(height:8),
      SwitchListTile(contentPadding:EdgeInsets.zero,value:enabled,
        title:Text(tr('Pokazuj model w sieci lokalnej','Show model on the local network')),
        onChanged:(v)=>setState(()=>enabled=v)),
      const SizedBox(height:6),
      Text(tr('Przy włączonym wykrywaniu inne urządzenia zobaczą zapisaną nazwę modelu. Jeśli Android podaje kod produktu, możesz wpisać nazwę handlową.',
        'When discovery is on, nearby devices can see your saved model if you enable sharing. You can replace a product code with its retail name.')),
      if(enabled) ...[
        const SizedBox(height:16),
        TextField(controller:model,maxLength:64,onChanged:(_)=>setState((){}),
          decoration:InputDecoration(labelText:tr('Nazwa modelu','Model name'),
            errorText:title.isEmpty?tr('Wpisz model','Enter a model'):null,border:const OutlineInputBorder())),
        if(widget.hardware.isNotEmpty && title != widget.hardware) TextButton(
          onPressed:()=>setState(()=>model.text=widget.hardware),
          child:Text('${tr("Przywróć","Restore")} · ${widget.hardware}')),
      ],
      const SizedBox(height:18),
      FilledButton(onPressed:busy || (enabled && title.isEmpty) ? null : () async {
        setState(()=>busy=true);
        final ok=await widget.onSave(enabled,PhoneProfile(title));
        if(mounted && !ok) setState(()=>busy=false);
      },child:Text(tr('Zapisz model','Save model'))),
    ]));
  }
}
