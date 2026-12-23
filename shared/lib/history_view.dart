part of 'main.dart';

// The history of both apps: search, filters, "Send again", and removing one
// entry or all of them. Only metadata is kept, only on this device, and only
// when the user turned it on.

enum _HistoryAction { clear, disable }

class HistoryView extends StatefulWidget {
  const HistoryView({
    super.key,
    required this.enabled,
    required this.english,
    required this.entries,
    required this.onEnabled,
    required this.onRemove,
    required this.canSend,
    required this.onSend,
  });

  final bool enabled, english;
  final List<TransferEntry> entries;
  final ValueChanged<bool> onEnabled;
  final ValueChanged<TransferEntry?> onRemove;
  final bool Function(TransferEntry) canSend;
  final ValueChanged<TransferEntry> onSend;

  @override
  State<HistoryView> createState() => _HistoryViewState();
}

class _HistoryViewState extends State<HistoryView> {
  final search = TextEditingController();
  bool? received;
  TransferEntry? selected;
  _HistoryAction? pending;

  String tr(String pl, String en) => widget.english ? en : pl;

  @override
  void didUpdateWidget(HistoryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A transfer can complete while the history screen is open. Never
    // extend an earlier clear request to newly arrived entries.
    if (widget.entries.length != oldWidget.entries.length ||
        widget.entries.firstOrNull != oldWidget.entries.firstOrNull) {
      pending = null;
    }
    if (selected != null && !widget.entries.contains(selected)) selected = null;
    if (widget.entries.isEmpty) resetFilters();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void resetFilters() {
    received = null;
    if (search.text.isNotEmpty) search.clear();
  }

  void request({_HistoryAction? action, TransferEntry? entry}) {
    FocusScope.of(context).unfocus();
    setState(() {
      pending = action;
      selected = entry;
    });
  }

  @override
  Widget build(BuildContext context) {
    final query = search.text.trim().toLowerCase();
    final results = widget.entries.where((entry) =>
        (received == null || entry.received == received) &&
        (query.isEmpty || entry.filename.toLowerCase().contains(query))).toList();
    final look = Look.of(context);
    return Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 820),
      child: CustomScrollView(
        primary: false,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 10),
            sliver: SliverToBoxAdapter(child: header(look, results.length)),
          ),
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 24),
            sliver: SliverList.builder(
              itemCount: results.length,
              itemBuilder: (_, index) => row(results[index], look),
            ),
          ),
        ],
      ),
    ));
  }

  Widget header(Look look, int count) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PanelTile(padding: const EdgeInsets.fromLTRB(20, 8, 14, 14), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Zapisuj historię', 'Keep history'), style: const TextStyle(fontWeight: FontWeight.w700)),
            value: widget.enabled,
            onChanged: (value) {
              if (!value && widget.entries.isNotEmpty) {
                request(action: _HistoryAction.disable);
              } else {
                widget.onEnabled(value);
              }
            },
          ),
          Text(tr('Nazwa pliku, rozmiar, urządzenie i czas udanego transferu. Tylko na tym urządzeniu, bez kopii plików. Wyłączenie usuwa wpisy.',
              'File name, size, device and time of successful transfers. Only on this device, without copies of files. Turning it off clears all entries.'),
            style: TextStyle(color: look.muted, fontSize: 14, height: 1.4)),
        ])),
      if (widget.entries.isEmpty)
        Padding(padding: const EdgeInsets.symmetric(vertical: 40), child: Text(
          widget.enabled ? tr('Brak wpisów', 'No entries') : tr('Historia jest wyłączona', 'History is off'),
          textAlign: TextAlign.center, style: displayStyle(24, color: look.muted)))
      else ...[
        const SizedBox(height: 14),
        TextField(
          controller: search,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: tr('Szukaj po nazwie', 'Search by filename'),
            prefixIcon: const Icon(Icons.search),
            fillColor: look.panel,
            suffixIcon: search.text.isEmpty ? null : IconButton(
              tooltip: tr('Wyczyść wyszukiwanie', 'Clear search'),
              icon: const Icon(Icons.close),
              onPressed: () => setState(search.clear),
            ),
          ),
          onChanged: (_) => setState(() { selected = null; pending = null; }),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (direction, label) in <(bool?, String)>[
            (null, tr('Wszystkie', 'All')),
            (false, tr('Wysłane', 'Sent')),
            (true, tr('Odebrane', 'Received')),
          ])
            Pill(label,
              fill: received == direction ? brandOrange : look.panel,
              ink: received == direction ? tileInk : look.ink,
              onPressed: () {
                request();
                setState(() => received = direction);
              }),
        ]),
        const SizedBox(height: 6),
        if (pending != null)
          PanelTile(child: confirmation(
            pending == _HistoryAction.disable
                ? tr('Wyłączyć historię i usunąć wszystkie wpisy?', 'Turn off history and delete all entries?')
                : tr('Usunąć całą historię, także ukryte wpisy?', 'Delete all history, including hidden entries?'),
            () {
              final disable = pending == _HistoryAction.disable;
              request();
              if (disable) {
                widget.onEnabled(false);
              } else {
                widget.onRemove(null);
              }
            },
          ))
        else
          Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Padding(padding: const EdgeInsets.only(left: 8),
              child: Text(entriesWord(count, widget.entries.length, widget.english), style: TextStyle(color: look.muted))),
            TextButton(onPressed: () => request(action: _HistoryAction.clear),
              child: Text(tr('Wyczyść historię', 'Clear history'))),
          ]),
        if (count == 0) ...[
          const SizedBox(height: 18),
          Text(tr('Brak pasujących wpisów', 'No matching entries'), textAlign: TextAlign.center),
          TextButton(onPressed: () {
            request();
            setState(resetFilters);
          }, child: Text(tr('Wyczyść filtry', 'Reset filters'))),
        ],
      ],
    ],
  );

  Widget row(TransferEntry entry, Look look) {
    final device = entry.device;
    final done = entry.received
        ? device.isEmpty ? tr('Odebrano', 'Received') : tr('Od: $device', 'From: $device')
        : device.isEmpty ? tr('Wysłano', 'Sent') : tr('Do: $device', 'To: $device');
    return Padding(key: ObjectKey(entry), padding: const EdgeInsets.only(bottom: 8), child: PanelTile(
      padding: const EdgeInsets.fromLTRB(16, 6, 10, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FileRow(
          name: entry.filename,
          detail: '$done\n${dayWord(entry.at, DateTime.now(), widget.english)} ${clockWord(entry.at)}, '
              '${shortSize(entry.bytes, widget.english)}',
          leading: DirectionBadge(received: entry.received,
            color: device.isEmpty ? deviceTones.first.tile : toneBook.of(device).tile),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (widget.canSend(entry)) IconButton(
              tooltip: tr('Wyślij ponownie', 'Send again'),
              icon: LineIcon(Glyph.again, size: 22, color: look.accent),
              onPressed: () => widget.onSend(entry),
            ),
            IconButton(
              tooltip: tr('Usuń wpis', 'Remove entry'),
              icon: Icon(Icons.delete_outline, size: 22, color: look.muted),
              onPressed: () => request(entry: entry),
            ),
          ]),
        ),
        if (identical(selected, entry))
          confirmation(tr('Usunąć ten wpis?', 'Remove this entry?'), () {
            request();
            widget.onRemove(entry);
          }),
      ]),
    ));
  }

  // Keep the transfer overlay above any pending deletion decision.
  Widget confirmation(String question, VoidCallback confirm) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(question, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
      const SizedBox(height: 4),
      Text(tr('Pliki pozostaną na urządzeniu.', 'Files will stay on the device.')),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton(onPressed: () => request(), child: Text(tr('Anuluj', 'Cancel'))),
        FilledButton(onPressed: confirm,
          style: FilledButton.styleFrom(backgroundColor: riskRed, foregroundColor: Colors.white),
          child: Text(tr('Usuń', 'Delete'))),
      ]),
    ]),
  );
}
