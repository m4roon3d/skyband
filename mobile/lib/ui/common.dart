import 'package:material_ui/material_ui.dart';

import '../models/station.dart';
import '../state/app_state.dart';
import 'theme.dart';

/// Makes the single AppState available to every widget below it and rebuilds dependents on change.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Read without subscribing to rebuilds (for callbacks).
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

/// Four bars, coloured by estimated playability (or by session result).
class SignalBars extends StatelessWidget {
  const SignalBars({super.key, required this.pct, this.failed = false});

  final int pct;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final p = failed ? 12 : pct;
    final bars = p >= 88 ? 4 : p >= 72 ? 3 : p >= 52 ? 2 : 1;
    final c = failed ? Sky.rose : Sky.signal(p);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 4; i++)
          Container(
            width: 3,
            height: 5.0 + i * 3,
            margin: const EdgeInsets.only(right: 1.5),
            decoration: BoxDecoration(color: i < bars ? c : Sky.line, borderRadius: BorderRadius.circular(1)),
          ),
      ],
    );
  }
}

class StationTile extends StatelessWidget {
  const StationTile({super.key, required this.station, required this.list});

  final Station station;
  final List<Station> list;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = station;
    final isCurrent = app.current == s;
    final failed = app.failed.contains(s.id);
    final fav = app.isFavorite(s);
    final bandLabel = switch (s.band) { Band.fm => 'FM', Band.am => 'AM', Band.web => 'WEB' };
    return Material(
      color: isCurrent ? Sky.orange.withValues(alpha: 0.08) : Colors.transparent,
      child: InkWell(
        onTap: () => AppScope.read(context).playFrom(list, s),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isCurrent ? Sky.orange : Sky.raised,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: isCurrent && app.isPlaying
                    ? const Icon(Icons.graphic_eq, color: Sky.bg, size: 20)
                    : Text(bandLabel, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: isCurrent ? Sky.bg : Sky.muted)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w600, color: failed ? Sky.muted : Sky.text, fontSize: 14.5)),
                    const SizedBox(height: 2),
                    Text(
                      [if (s.place.isNotEmpty) s.place, s.quality].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Sky.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SignalBars(pct: s.reliability, failed: failed),
              IconButton(
                tooltip: fav ? 'Remove from Saved' : 'Save',
                icon: Icon(fav ? Icons.favorite : Icons.favorite_border, size: 20, color: fav ? Sky.orange : Sky.muted),
                onPressed: () => AppScope.read(context).toggleFavorite(s),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A station list with loading, error/retry and empty states.
class StationListView extends StatelessWidget {
  const StationListView({
    super.key,
    required this.stations,
    this.status = LoadStatus.ready,
    this.onRetry,
    this.emptyText = 'No stations here yet.',
    this.loadingText = 'Scanning the dial…',
    this.errorText = 'Couldn’t reach the station directory.',
    this.header,
  });

  final List<Station> stations;
  final LoadStatus status;
  final VoidCallback? onRetry;
  final String emptyText;
  final String loadingText;
  final String errorText;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    Widget centered(List<Widget> children) => ListView(
          padding: const EdgeInsets.all(32),
          children: [if (header != null) header!, const SizedBox(height: 24), ...children],
        );
    if (status == LoadStatus.loading && stations.isEmpty) {
      return centered([
        const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Sky.orange))),
        const SizedBox(height: 12),
        Text(loadingText, textAlign: TextAlign.center, style: const TextStyle(color: Sky.muted)),
      ]);
    }
    if (status == LoadStatus.error && stations.isEmpty) {
      return centered([
        Text(errorText, textAlign: TextAlign.center, style: const TextStyle(color: Sky.muted)),
        const SizedBox(height: 12),
        if (onRetry != null) Center(child: FilledButton(onPressed: onRetry, child: const Text('Try again'))),
      ]);
    }
    if (stations.isEmpty) return centered([Text(emptyText, textAlign: TextAlign.center, style: const TextStyle(color: Sky.muted))]);
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: stations.length + (header == null ? 0 : 1),
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 68, color: Sky.line),
      itemBuilder: (context, i) {
        if (header != null && i == 0) return header!;
        final s = stations[i - (header == null ? 0 : 1)];
        return StationTile(key: ValueKey(s.id), station: s, list: stations);
      },
    );
  }
}

/// Lowercase brand wordmark.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.wifi_tethering, color: Sky.orange, size: size),
          const SizedBox(width: 6),
          Text('skyband', style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: Sky.text)),
        ],
      );
}
