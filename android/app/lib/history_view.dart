part of 'main.dart';

enum _HistoryAction { clear, disable }

class _HistoryView extends StatefulWidget {
  const _HistoryView({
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
  State<_HistoryView> createState() => _HistoryViewState();
}

class _HistoryViewState extends State<_HistoryView> {
  final search = TextEditingController();
  bool? received;
  TransferEntry? selected;
  _HistoryAction? pending;

  String tr(String pl, String en) => widget.english ? en : pl;

  @override
  void didUpdateWidget(_HistoryView oldWidget) {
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
    final colors = Theme.of(context).colorScheme;
    return Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 786),
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
            sliver: SliverToBoxAdapter(child: header(colors, results.length)),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 28),
            sliver: SliverList.builder(
              itemCount: results.length,
              itemBuilder: (_, index) => row(results[index], colors),
            ),
          ),
        ],
      ),
    ));
  }

  Widget header(ColorScheme colors, int count) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(tr('Historia transferów', 'Transfer history'),
        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -.8)),
      const SizedBox(height: 6),
      Text(tr('Tylko nazwa, rozmiar, data i status udanego transferu. Wyłączenie usuwa wpisy.',
          'Only the name, size, date and status of successful transfers. Turning off clears all entries.'),
        style: TextStyle(color: colors.onSurfaceVariant)),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(tr('Zapisuj historię', 'Keep history')),
        value: widget.enabled,
        onChanged: (value) {
          if (!value && widget.entries.isNotEmpty) {
            request(action: _HistoryAction.disable);
          } else {
            widget.onEnabled(value);
          }
        },
      ),
      if (widget.entries.isEmpty)
        Padding(padding: const EdgeInsets.symmetric(vertical: 28), child: Text(
          widget.enabled ? tr('Brak wpisów', 'No entries') : tr('Historia jest wyłączona', 'History is off'),
          textAlign: TextAlign.center, style: TextStyle(color: colors.onSurfaceVariant)))
      else ...[
        const SizedBox(height: 6),
        TextField(
          controller: search,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: tr('Szukaj po nazwie', 'Search by filename'),
            prefixIcon: const Icon(Icons.search),
            filled: true, fillColor: colors.surface,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            suffixIcon: search.text.isEmpty ? null : IconButton(
              tooltip: tr('Wyczyść wyszukiwanie', 'Clear search'),
              icon: const Icon(Icons.close),
              onPressed: () => setState(search.clear),
            ),
          ),
          onChanged: (_) => setState(() { selected = null; pending = null; }),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 2, children: [
          for (final (direction, label) in <(bool?, String)>[
            (null, tr('Wszystkie', 'All')),
            (false, tr('Wysłane', 'Sent')),
            (true, tr('Odebrane', 'Received')),
          ])
            ChoiceChip(
              selected: received == direction, showCheckmark: false,
              label: Text(label), labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              selectedColor: colors.primary,
              labelStyle: TextStyle(color: received == direction ? colors.onPrimary : colors.onSurface),
              onSelected: (_) {
                request();
                setState(() => received = direction);
              },
            ),
        ]),
        if (pending != null)
          confirmation(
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
          )
        else
          Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('$count / ${widget.entries.length}', style: TextStyle(color: colors.onSurfaceVariant)),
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

  Widget row(TransferEntry entry, ColorScheme colors) {
    final status = entry.received ? tr('Odebrano', 'Received') : tr('Wysłano', 'Sent');
    final time = entry.at.toLocal().toString().substring(0, 16);
    return Container(
      key: ObjectKey(entry),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
      decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outline)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Stack(clipBehavior: Clip.none, children: [
            FileBadge(entry.filename, size: 34),
            Positioned(right: -4, bottom: -4, child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(color: colors.surface, shape: BoxShape.circle),
              child: Icon(entry.received ? Icons.south_rounded : Icons.north_rounded,
                size: 12, color: colors.primary))),
          ]),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(entry.filename, textDirection: TextDirection.ltr,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 5),
            Text('$status · ${fileTypeLabel(entry.filename, widget.english)} · ${sizeLabel(entry.bytes)}\n$time',
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13)),
          ])),
          if (widget.canSend(entry)) IconButton(
            tooltip: tr('Wyślij ponownie', 'Send again'),
            icon: Icon(Icons.replay_rounded, size: 21, color: colors.primary),
            onPressed: () => widget.onSend(entry),
          ),
          IconButton(
            tooltip: tr('Usuń wpis', 'Remove entry'),
            icon: const Icon(Icons.delete_outline, size: 21),
            onPressed: () => request(entry: entry),
          ),
        ]),
        if (identical(selected, entry))
          confirmation(tr('Usunąć ten wpis?', 'Remove this entry?'), () {
            request();
            widget.onRemove(entry);
          }),
      ]),
    );
  }

  // Keep the transfer overlay above any pending deletion decision.
  Widget confirmation(String question, VoidCallback confirm) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(question, style: const TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Text(tr('Pliki pozostaną na urządzeniu.', 'Files will stay on the device.')),
      Wrap(spacing: 12, children: [
        TextButton(onPressed: () => request(), child: Text(tr('Anuluj', 'Cancel'))),
        TextButton(onPressed: confirm, style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.error),
          child: Text(tr('Usuń', 'Delete'))),
      ]),
    ]),
  );
}
