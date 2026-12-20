import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// Library › Your taste: a sentence about what you like, and five stations you haven't tried (new each week).
class TasteCard extends StatefulWidget {
  const TasteCard({super.key});

  @override
  State<TasteCard> createState() => _TasteCardState();
}

class _TasteCardState extends State<TasteCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final app = AppScope.read(context);
      if (app.tasteStale && !app.tasteInput.isEmpty && app.agentOn) app.refreshTaste();
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    if (app.toTry.isEmpty && app.tasteSummary == null && !app.tasteBusy) {
      if (app.tasteInput.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: OutlinedButton.icon(
          key: const Key('taste-build'),
          onPressed: () => AppScope.read(context).refreshTaste(force: true),
          icon: const Icon(Icons.auto_awesome, size: 18),
          label: const Text('Learn my taste: 5 stations to try'),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Container(
        key: const Key('taste-card'),
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: p.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.auto_awesome, size: 18, color: p.accent),
            const SizedBox(width: 8),
            Expanded(child: Text('Your taste · 5 to try', style: TextStyle(fontWeight: FontWeight.w700, color: p.text))),
            app.tasteBusy
                ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                : IconButton(tooltip: 'New picks', onPressed: () => AppScope.read(context).refreshTaste(force: true), icon: Icon(Icons.refresh, color: p.muted)),
          ]),
          if (app.tasteSummary != null)
            Padding(padding: const EdgeInsets.only(right: 8, bottom: 6), child: Text(app.tasteSummary!, style: TextStyle(fontSize: 13.5, height: 1.3, color: p.soft))),
          for (final s in app.toTry) StationTile(station: s, list: app.toTry),
        ]),
      ),
    );
  }
}
