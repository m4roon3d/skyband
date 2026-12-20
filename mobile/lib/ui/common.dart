import 'package:material_ui/material_ui.dart';

import '../models/station.dart';
import '../services/player.dart';
import '../state/app_state.dart';
import 'theme.dart';

/// Makes the single AppState available to every widget below it and rebuilds dependents on change.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Read without subscribing to rebuilds (for callbacks).
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

extension PaletteOf on BuildContext {
  SkyPalette get sky => AppScope.of(this).palette;
}

/// Four bars, coloured by estimated playability (or by this session's result).
class SignalBars extends StatelessWidget {
  const SignalBars({super.key, required this.pct, this.failed = false, this.verified = false});

  final int pct;
  final bool failed;
  final bool verified;

  @override
  Widget build(BuildContext context) {
    final p = context.sky;
    final v = failed ? 12 : verified ? 99 : pct;
    final bars = v >= 88 ? 4 : v >= 72 ? 3 : v >= 52 ? 2 : 1;
    final c = failed ? p.rose : p.signal(v);
    return Semantics(
      label: failed ? 'Failed this session' : verified ? 'Verified live' : 'Signal $pct percent',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < 4; i++)
            Container(
              width: 3,
              height: 5.0 + i * 3,
              margin: const EdgeInsets.only(right: 1.5),
              decoration: BoxDecoration(color: i < bars ? c : p.line, borderRadius: BorderRadius.circular(1)),
            ),
        ],
      ),
    );
  }
}

String bandLabel(Station s) => switch (s.band) { Band.fm => 'FM', Band.am => 'AM', Band.web => 'WEB' };

class StationTile extends StatelessWidget {
  const StationTile({super.key, required this.station, required this.list});

  final Station station;
  final List<Station> list;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final s = station;
    final isCurrent = app.current == s;
    final failed = app.failed.contains(s.id);
    final fav = app.isFavorite(s);
    return Material(
      color: isCurrent ? p.accent.withValues(alpha: 0.08) : Colors.transparent,
      child: InkWell(
        onTap: () => AppScope.read(context).playFrom(list, s),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: isCurrent ? p.accent : p.raised, borderRadius: BorderRadius.circular(12)),
                child: isCurrent && app.isPlaying
                    ? Icon(Icons.graphic_eq, color: p.onAccent, size: 20)
                    : Text(bandLabel(s), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: isCurrent ? p.onAccent : p.muted)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w600, color: failed ? p.muted : p.text, fontSize: 14.5)),
                    const SizedBox(height: 2),
                    Text([if (s.place.isNotEmpty) s.place, s.quality].join(' · '),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SignalBars(pct: s.reliability, failed: failed, verified: app.verified.contains(s.id)),
              IconButton(
                tooltip: fav ? 'Remove from Saved' : 'Save',
                icon: Icon(fav ? Icons.favorite : Icons.favorite_border, size: 20, color: fav ? p.accent : p.muted),
                onPressed: () => AppScope.read(context).toggleFavorite(s),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Loading, error/retry or empty message for a station list.
Widget stationStateMessage(
  BuildContext context, {
  required LoadStatus status,
  VoidCallback? onRetry,
  String emptyText = 'No stations here yet.',
  String loadingText = 'Scanning the dial…',
  String errorText = 'Couldn’t reach the station directory.',
}) {
  final p = context.sky;
  if (status == LoadStatus.loading) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(children: [
        SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: p.accent)),
        const SizedBox(height: 12),
        Text(loadingText, textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
      ]),
    );
  }
  if (status == LoadStatus.error) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(children: [
        Text(errorText, textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
        const SizedBox(height: 12),
        if (onRetry != null) FilledButton(onPressed: onRetry, child: const Text('Try again')),
      ]),
    );
  }
  return Padding(padding: const EdgeInsets.all(28), child: Text(emptyText, textAlign: TextAlign.center, style: TextStyle(color: p.muted)));
}

/// A plain station list page body (Featured, AIR, search results, Library lists).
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
    this.bottomPadding = 24,
    this.shrinkWrap = false,
  });

  final List<Station> stations;
  final LoadStatus status;
  final VoidCallback? onRetry;
  final String emptyText;
  final String loadingText;
  final String errorText;
  final Widget? header;
  final double bottomPadding;
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) {
    final p = context.sky;
    final showMessage = stations.isEmpty;
    final rows = showMessage ? 1 : stations.length * 2 - 1;
    return ListView.builder(
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      padding: EdgeInsets.only(bottom: bottomPadding),
      itemCount: (header == null ? 0 : 1) + rows,
      itemBuilder: (context, i) {
        if (header != null) {
          if (i == 0) return header!;
          i--;
        }
        if (showMessage) {
          return stationStateMessage(context,
              status: status, onRetry: onRetry, emptyText: emptyText, loadingText: loadingText, errorText: errorText);
        }
        if (i.isOdd) return Divider(height: 1, indent: 68, color: p.line);
        final s = stations[i ~/ 2];
        return StationTile(key: ValueKey(s.id), station: s, list: stations);
      },
    );
  }
}

/// Lowercase brand wordmark.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 17});

  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.sky;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.wifi_tethering, color: p.accent, size: size + 1),
        const SizedBox(width: 6),
        Text('skyband', style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: p.text)),
      ],
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.sky;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 12, 8),
      child: Row(children: [
        Expanded(child: Text(text, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: p.text))),
        ?trailing,
      ]),
    );
  }
}

class PlayPauseButton extends StatelessWidget {
  const PlayPauseButton({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    return Semantics(
      button: true,
      label: app.isPlaying || app.isBusy ? 'Pause' : 'Play',
      child: SizedBox(
        width: size,
        height: size,
        child: Material(
          color: p.accent,
          shape: const CircleBorder(),
          child: InkWell(
            key: const Key('play-pause'),
            customBorder: const CircleBorder(),
            onTap: () => AppScope.read(context).togglePlay(),
            child: Center(
              child: app.isBusy
                  ? SizedBox(width: size * 0.42, height: size * 0.42, child: CircularProgressIndicator(strokeWidth: 2.4, color: p.onAccent))
                  : Icon(app.isPlaying ? Icons.pause : Icons.play_arrow, color: p.onAccent, size: size * 0.56),
            ),
          ),
        ),
      ),
    );
  }
}

/// The player bar that floats above the navigation on every tab.
class PlayerBar extends StatelessWidget {
  const PlayerBar({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final s = app.current;
    if (s == null) return const SizedBox.shrink();
    final err = app.status == PlayerStatus.error;
    final subtitle = err
        ? 'Offline. Tap play to retry'
        : app.isBusy
            ? (app.reconnecting ? 'Reconnecting…' : 'Tuning…')
            : app.nowPlayingText ?? [if (s.place.isNotEmpty) s.place, s.quality].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
      child: Material(
        color: p.raised,
        elevation: 8,
        shadowColor: Colors.black54,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: p.accent.withValues(alpha: 0.25))),
        child: InkWell(
          key: const Key('mini-player'),
          borderRadius: BorderRadius.circular(22),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
            child: Row(children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [p.artTint, p.raised], begin: Alignment.topLeft, end: Alignment.bottomRight),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(app.isPlaying ? Icons.graphic_eq : Icons.radio, color: p.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                // min: on list pages the bar sits in a Scaffold's bottom slot, which would let a max Column
                // grow to the full screen height and hide the list above it.
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (app.tourActive)
                    Text('TOURING · ${app.place.city.toUpperCase()}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: p.accent)),
                  Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: err ? p.rose : p.muted)),
                ]),
              ),
              if (app.sleepAt != null || app.sleepAfterSong)
                Tooltip(
                  message: 'Sleep timer',
                  child: Padding(
                    key: const Key('mini-sleep'),
                    padding: const EdgeInsets.only(right: 4),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.bedtime, size: 15, color: p.gold),
                      const SizedBox(width: 2),
                      Text(app.sleepAt == null ? 'song' : '${app.sleepAt!.difference(app.now()).inMinutes + 1}m',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.gold)),
                    ]),
                  ),
                ),
              const PlayPauseButton(size: 42),
              IconButton(tooltip: 'Next', icon: Icon(Icons.skip_next, color: p.text), onPressed: () => AppScope.read(context).next()),
            ]),
          ),
        ),
      ),
    );
  }
}
