import 'package:material_ui/material_ui.dart';

import '../models/station.dart';
import '../services/art.dart';
import '../services/recommend.dart';
import '../state/app_state.dart';
import 'common.dart';

/// Discover › For you: a row of stations like the ones you save and play.
class ForYouRow extends StatefulWidget {
  const ForYouRow({super.key});

  @override
  State<ForYouRow> createState() => _ForYouRowState();
}

class _ForYouRowState extends State<ForYouRow> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.read(context).loadSuggestions();
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final list = app.suggestions;
    final loading = app.suggestionsStatus == LoadStatus.loading;

    Widget body;
    if (!app.canSuggest) {
      body = _Hint(text: 'Play or save a few stations and skyband will find more like them.', icon: Icons.auto_awesome_outlined);
    } else if (loading && list.isEmpty) {
      body = SizedBox(height: 118, child: Center(child: CircularProgressIndicator(strokeWidth: 2.4, color: p.accent)));
    } else if (app.suggestionsStatus == LoadStatus.error && list.isEmpty) {
      body = _Hint(
        text: 'Couldn’t reach the station directory.',
        icon: Icons.cloud_off_outlined,
        action: TextButton(onPressed: () => AppScope.read(context).loadSuggestions(force: true), child: const Text('Retry')),
      );
    } else if (list.isEmpty) {
      body = _Hint(text: 'Nothing new yet. Try again after a few more stations.', icon: Icons.auto_awesome_outlined);
    } else {
      final stations = [for (final s in list) s.station];
      body = SizedBox(
        height: 132,
        child: ListView.separated(
          key: const Key('for-you-row'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: list.length.clamp(0, 10),
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (context, i) => _Card(s: list[i], queue: stations),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle(
        'For you',
        trailing: app.canSuggest && list.isNotEmpty
            ? TextButton(key: const Key('for-you-all'), onPressed: () => openForYou(context), child: Text('See all ${list.length}'))
            : null,
      ),
      body,
    ]);
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.text, required this.icon, this.action});
  final String text;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = AppScope.of(context).palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: p.line)),
        child: Row(children: [
          Icon(icon, color: p.accent, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: p.muted))),
          ?action,
        ]),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.s, required this.queue});
  final Suggestion s;
  final List<Station> queue;

  @override
  Widget build(BuildContext context) {
    final p = AppScope.of(context).palette;
    final st = s.station;
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: p.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => AppScope.read(context).playFrom(queue, st),
        child: Container(
          width: 168,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [p.accent2.withValues(alpha: 0.16), p.surface], begin: Alignment.topLeft, end: const Alignment(0.7, 0.7)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              _Initials(name: st.name, size: 30),
              const Spacer(),
              Icon(Icons.play_circle_fill_rounded, color: p.accent, size: 24),
            ]),
            const Spacer(),
            Text(st.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: p.text)),
            Text(s.reason, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, height: 1.25, color: p.muted)),
          ]),
        ),
      ),
    );
  }
}

class _Initials extends StatelessWidget {
  const _Initials({required this.name, this.size = 40});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = AppScope.of(context).palette;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.3),
        gradient: LinearGradient(colors: [p.accent, p.accent2], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Text(stationInitials(name), style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: size * 0.38)),
    );
  }
}

/// A suggestion in a list: name, why it's suggested, where it's from.
class SuggestionTile extends StatelessWidget {
  const SuggestionTile({super.key, required this.s, required this.queue});
  final Suggestion s;
  final List<Station> queue;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final st = s.station;
    final fav = app.isFavorite(st);
    return ListTile(
      onTap: () => AppScope.read(context).playFrom(queue, st),
      leading: _Initials(name: st.name),
      title: Text(st.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: app.current == st ? p.accent : p.text)),
      subtitle: Text(
        [s.reason, if (st.place.isNotEmpty) st.place].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: p.muted),
      ),
      trailing: IconButton(
        tooltip: fav ? 'Saved' : 'Save',
        onPressed: () => AppScope.read(context).toggleFavorite(st),
        icon: Icon(fav ? Icons.favorite : Icons.favorite_border, color: fav ? p.accent : p.muted),
      ),
    );
  }
}

Future<void> openForYou(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ForYouScreen()));

/// All suggestions, with a refresh.
class ForYouScreen extends StatelessWidget {
  const ForYouScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final list = app.suggestions;
    final queue = [for (final s in list) s.station];
    final top = TasteProfile.top(app.taste.tags, 5);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Text('For you', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
        backgroundColor: p.bg,
        foregroundColor: p.text,
        actions: [
          IconButton(
            key: const Key('for-you-refresh'),
            tooltip: 'Refresh',
            onPressed: app.suggestionsStatus == LoadStatus.loading ? null : () => AppScope.read(context).loadSuggestions(force: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: app.suggestionsStatus == LoadStatus.loading && list.isEmpty
          ? Center(child: CircularProgressIndicator(color: p.accent))
          : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              if (top.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text('Your sound:', style: TextStyle(fontSize: 12, color: p.muted)),
                    for (final t in top) Chip(label: Text(t), visualDensity: VisualDensity.compact),
                  ]),
                ),
              for (final s in list) SuggestionTile(s: s, queue: queue),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text('Nothing to suggest yet. Save or play a few more stations.', textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
                ),
            ]),
    );
  }
}

/// Now Playing › More like this.
Future<void> showMoreLikeThis(BuildContext context, Station s) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) {
        final p = AppScope.of(c).palette;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.75),
            child: FutureBuilder<List<Suggestion>>(
              future: AppScope.read(c).similarTo(s),
              builder: (c, snap) {
                final list = snap.data ?? const <Suggestion>[];
                final queue = [for (final x in list) x.station];
                return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Text('More like ${s.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.text)),
                  ),
                  if (snap.connectionState != ConnectionState.done)
                    Padding(padding: const EdgeInsets.all(32), child: Center(child: CircularProgressIndicator(color: p.accent)))
                  else if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text('No close matches found for this station.', textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
                    )
                  else
                    Flexible(child: ListView(shrinkWrap: true, children: [for (final x in list) SuggestionTile(s: x, queue: queue)])),
                ]);
              },
            ),
          ),
        );
      },
    );
