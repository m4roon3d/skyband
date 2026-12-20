import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/catalogue.dart';
import '../models/place.dart';
import '../state/app_state.dart';
import 'common.dart';
import 'themed_tour.dart';
import 'globe.dart';
import 'lists.dart';
import 'search.dart';
import 'tile_map.dart';

/// Map home: the map is the app. Journeys sit above the station sheet; the tour card pins to the top.
class MapScreen extends StatelessWidget {
  const MapScreen({super.key, this.showMap = true});

  /// Widget tests turn the drawn map off.
  final bool showMap;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    return LayoutBuilder(builder: (context, c) {
      final h = c.maxHeight;
      const sheetInitial = 0.40;
      final top = MediaQuery.paddingOf(context).top;
      return Stack(children: [
        Positioned.fill(
          child: !showMap
              ? ColoredBox(color: p.bg)
              : switch (app.mapView) {
                  MapView.globe => GlobeMap(flat: false, topInset: top + 60, bottomInset: h * sheetInitial),
                  MapView.flat => GlobeMap(flat: true, topInset: top + 60, bottomInset: h * sheetInitial),
                  MapView.street => const TileMap(satellite: false),
                  MapView.satellite => const TileMap(satellite: true),
                },
        ),
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const _TopBar(),
              const SizedBox(height: 10),
              if (app.tourActive) const _TourCard(),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (!app.tourActive) const _TimeChip() else const SizedBox.shrink(),
                const Spacer(),
                _ViewSwitcher(compact: app.tourActive),
              ]),
            ]),
          ),
        ),
        DraggableScrollableSheet(
          initialChildSize: sheetInitial,
          minChildSize: 0.24,
          maxChildSize: 0.92,
          snap: true,
          snapSizes: const [0.24, sheetInitial, 0.92],
          builder: (context, controller) => _StationSheet(controller: controller),
        ),
      ]);
    });
  }
}

class _Glass extends StatelessWidget {
  const _Glass({required this.child, this.radius = 23, this.padding = EdgeInsets.zero});

  final Widget child;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final p = context.sky;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: p.surface.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: p.line),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 6))],
      ),
      child: child,
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    return Row(children: [
      Expanded(
        child: Semantics(
          button: true,
          label: 'Search a city, station or mood',
          child: GestureDetector(
            key: const Key('search-box'),
            onTap: () => openSearch(context),
            child: _Glass(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: SizedBox(
                height: 46,
                child: Row(children: [
                  const Wordmark(size: 16),
                  Container(width: 1, height: 18, margin: const EdgeInsets.symmetric(horizontal: 10), color: p.lineStrong),
                  Expanded(child: Text('City, station or mood', overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 13.5))),
                ]),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 8),
      Semantics(
        button: true,
        label: 'World Passport, ${app.passport.length} countries',
        child: GestureDetector(
          onTap: () => AppScope.read(context).setTab(2),
          child: _Glass(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: SizedBox(
              height: 46,
              child: Row(children: [
                Icon(Icons.badge_outlined, size: 17, color: p.accent2),
                const SizedBox(width: 6),
                Text('${app.passport.length}', style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _TimeChip extends StatelessWidget {
  const _TimeChip();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final t = app.localTime;
    final dot = switch (t.period) { 'Morning' => p.sky, 'Daytime' => p.gold, 'Evening' => p.accent, _ => p.accent2 };
    return _Glass(
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 220),
          child: Text('${app.place.city} · ${t.estimated ? '~' : ''}${t.label} · ${t.period}',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.soft)),
        ),
      ]),
    );
  }
}

class _ViewSwitcher extends StatelessWidget {
  const _ViewSwitcher({this.compact = false});

  /// Icons only, side by side: used while the tour card takes the top of the screen.
  final bool compact;

  static IconData icon(MapView v) => switch (v) {
        MapView.globe => Icons.public,
        MapView.flat => Icons.grid_on,
        MapView.street => Icons.map_outlined,
        MapView.satellite => Icons.satellite_alt_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    if (compact) {
      return _Glass(
        radius: 18,
        padding: const EdgeInsets.all(3),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final v in MapView.values)
            IconButton(
              tooltip: '${v.label} map',
              isSelected: app.mapView == v,
              style: IconButton.styleFrom(backgroundColor: app.mapView == v ? p.accent.withValues(alpha: 0.2) : Colors.transparent),
              onPressed: () => AppScope.read(context).setMapView(v),
              icon: Icon(icon(v), size: 19, color: app.mapView == v ? p.accent : p.muted),
            ),
        ]),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
      _Glass(
        radius: 18,
        padding: const EdgeInsets.all(4),
        child: Column(children: [
          for (final v in MapView.values)
            Semantics(
              button: true,
              selected: app.mapView == v,
              label: '${v.label} map',
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => AppScope.read(context).setMapView(v),
                child: Container(
                  width: 54,
                  height: 46,
                  decoration: BoxDecoration(
                    color: app.mapView == v ? p.accent.withValues(alpha: 0.2) : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(icon(v), size: 17, color: app.mapView == v ? p.accent : p.muted),
                    Text(v.label, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: app.mapView == v ? p.accent : p.muted)),
                  ]),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 10),
      _Glass(
        child: IconButton(
          key: const Key('near-me'),
          tooltip: 'Near me',
          icon: AppScope.of(context).locating
              ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: p.accent))
              : Icon(Icons.my_location, color: p.text, size: 20),
          onPressed: () => AppScope.read(context).useMyLocation(),
        ),
      ),
    ]);
  }
}

/// The World Tour card: countdown ring, city, local time, Stay here / Next stop / End tour, route.
class _TourCard extends StatelessWidget {
  const _TourCard();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final t = app.localTime;
    final left = app.tourSecondsLeft;
    final from = app.tourRoute.length >= 2 ? app.tourRoute[app.tourRoute.length - 2].city : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        key: const Key('tour-card'),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        decoration: BoxDecoration(
          color: p.surface.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: p.accent.withValues(alpha: 0.35)),
          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 24, offset: Offset(0, 8))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Semantics(
              label: 'Next stop in $left seconds',
              child: SizedBox(
                width: 52,
                height: 52,
                child: Stack(alignment: Alignment.center, children: [
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: CircularProgressIndicator(
                      value: left / AppState.tourStopSeconds,
                      strokeWidth: 4,
                      color: p.accent,
                      backgroundColor: p.line,
                    ),
                  ),
                  Text('0:${left.toString().padLeft(2, '0')}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.text)),
                ]),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${(app.themedTour?.title ?? 'World Tour').toUpperCase()} · STOP ${app.tourStopNumber}${app.themedTour == null ? '' : ' OF ${app.themedTour!.stops.length}'}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.accent)),
                Text('${app.place.city}, ${app.place.country}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.text)),
                Text('${t.label} · ${t.period}${from == null ? '' : ' · from $from'}', style: TextStyle(fontSize: 12, color: p.muted)),
                if (app.tourNote != null && app.tourNote!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(app.tourNote!, key: const Key('tour-note'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.soft)),
                  ),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('tour-stay'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44), foregroundColor: p.text, side: BorderSide(color: p.lineStrong)),
                onPressed: () => AppScope.read(context).stopTour(),
                icon: const Icon(Icons.push_pin_outlined, size: 17),
                label: const Text('Stay here'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                key: const Key('tour-next'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44), backgroundColor: p.accent, foregroundColor: p.onAccent),
                onPressed: () => AppScope.read(context).nextTourStop(),
                icon: const Icon(Icons.skip_next, size: 18),
                label: const Text('Next stop'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              key: const Key('tour-end'),
              tooltip: 'End tour',
              style: IconButton.styleFrom(backgroundColor: p.rose.withValues(alpha: 0.15), foregroundColor: p.rose, minimumSize: const Size(44, 44)),
              onPressed: () => AppScope.read(context).stopTour(stopAudio: true),
              icon: const Icon(Icons.stop_rounded),
            ),
          ]),
          if (app.tourRoute.length > 1) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(children: [
                Text('Route  ', style: TextStyle(fontSize: 11.5, color: p.muted)),
                for (var i = 0; i < app.tourRoute.length; i++) ...[
                  if (i > 0) Text(' › ', style: TextStyle(fontSize: 11.5, color: p.muted)),
                  Text(app.tourRoute[i].city,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: i == app.tourRoute.length - 1 ? p.accent : p.muted,
                        fontWeight: i == app.tourRoute.length - 1 ? FontWeight.w700 : FontWeight.w400,
                        decoration: i == app.tourRoute.length - 1 ? null : TextDecoration.lineThrough,
                      )),
                ],
              ]),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Journey buttons: World Tour leads, then Spin, Follow the Night, Golden Hour, Moods.
class _JourneyBar extends StatelessWidget {
  const _JourneyBar();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    Widget chip(String label, IconData icon, Color iconColor, VoidCallback onTap, {Key? key}) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Material(
            color: p.surface.withValues(alpha: 0.92),
            shape: StadiumBorder(side: BorderSide(color: p.lineStrong)),
            child: InkWell(
              key: key,
              customBorder: const StadiumBorder(),
              onTap: onTap,
              child: Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(children: [
                  Icon(icon, size: 18, color: iconColor),
                  const SizedBox(width: 7),
                  Text(label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: p.text)),
                ]),
              ),
            ),
          ),
        );
    return SizedBox(
      height: 58,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 2, 4, 10),
        children: [
          if (!app.tourActive)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Material(
                color: p.accent,
                elevation: 6,
                shadowColor: p.accent.withValues(alpha: 0.5),
                shape: const StadiumBorder(),
                child: InkWell(
                  key: const Key('start-tour'),
                  customBorder: const StadiumBorder(),
                  onTap: () => AppScope.read(context).startTour(),
                  child: Container(
                    height: 46,
                    padding: const EdgeInsets.fromLTRB(6, 0, 18, 0),
                    child: Row(children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(color: p.onAccent, shape: BoxShape.circle),
                        child: Icon(Icons.play_arrow_rounded, color: p.accent, size: 22),
                      ),
                      const SizedBox(width: 8),
                      Text('World Tour', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: p.onAccent)),
                    ]),
                  ),
                ),
              ),
            ),
          chip('Spin', Icons.casino_outlined, p.accent2, () => AppScope.read(context).spin(), key: const Key('spin')),
          chip('Follow the Night', Icons.nightlight_outlined, p.sky, () => AppScope.read(context).followTheNight()),
          chip('Golden Hour', Icons.wb_twilight, p.gold, () => AppScope.read(context).goldenHour()),
          chip('Moods', Icons.tune, p.accent, () => showMoodPicker(context)),
          if (!app.tourActive) chip('Themed tour', Icons.route_outlined, p.accent, () => showThemedTour(context), key: const Key('themed-tour')),
        ],
      ),
    );
  }
}

Future<void> showMoodPicker(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      builder: (c) {
        final p = c.sky;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Mood radio · worldwide', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.text)),
              const SizedBox(height: 12),
              MoodGrid(onPicked: () => Navigator.pop(c)),
            ]),
          ),
        );
      },
    );

class _StationSheet extends StatelessWidget {
  const _StationSheet({required this.controller});

  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final list = app.visibleStations;
    final title = app.activeMood != null
        ? '${app.activeMood!.label} mood'
        : switch (app.scope) {
            Scope.world => 'World',
            Scope.country => app.place.country.isEmpty ? app.place.city : app.place.country,
            Scope.region => app.place.region.isEmpty ? app.place.city : app.place.region,
            _ => app.place.city,
          };
    final sub = app.activeMood != null ? 'Worldwide · ${list.length} stations' : '${app.place.subtitle.isEmpty ? 'Tap the map to tune anywhere' : app.place.subtitle} · ${list.length} stations';
    return CustomScrollView(
      controller: controller,
      slivers: [
        const SliverToBoxAdapter(child: _JourneyBar()),
        SliverToBoxAdapter(
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
              border: Border(top: BorderSide(color: p.line)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: Container(width: 38, height: 4, margin: const EdgeInsets.only(top: 8), decoration: BoxDecoration(color: p.lineStrong, borderRadius: BorderRadius.circular(2)))),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 12, 0),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: p.text)),
                      Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.muted)),
                    ]),
                  ),
                  if (app.activeMood != null)
                    IconButton(tooltip: 'Back to ${app.place.city}', onPressed: () => AppScope.read(context).clearMood(), icon: Icon(Icons.close, color: p.muted)),
                  IconButton(
                    tooltip: 'Featured streams',
                    onPressed: () => openFeatured(context),
                    style: IconButton.styleFrom(backgroundColor: p.gold.withValues(alpha: 0.14)),
                    icon: Icon(Icons.star_rounded, color: p.gold),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.tonalIcon(
                    key: const Key('best-button'),
                    style: FilledButton.styleFrom(backgroundColor: p.accent2.withValues(alpha: 0.16), foregroundColor: p.accent2, minimumSize: const Size(0, 40)),
                    onPressed: () => AppScope.read(context).playBest(),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('Best'),
                  ),
                ]),
              ),
              SizedBox(
                height: 50,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
                  children: [
                    for (final s in Scope.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(s.label),
                          selected: app.activeMood == null && app.scope == s,
                          showCheckmark: false,
                          onSelected: (_) => AppScope.read(context).setScope(s),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Badge(
                        isLabelVisible: app.filtersActive,
                        backgroundColor: p.accent,
                        smallSize: 8,
                        child: ActionChip(
                          key: const Key('filters'),
                          avatar: Icon(Icons.tune, size: 16, color: p.text),
                          label: const Text('Filters'),
                          onPressed: () => showFilters(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (app.stationsStatus == LoadStatus.error && app.stations.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: Text('Offline: showing Featured streams for now.', style: TextStyle(color: p.gold, fontSize: 12)),
                ),
            ]),
          ),
        ),
        if (list.isEmpty || (app.stationsStatus == LoadStatus.loading && app.stations.isEmpty))
          SliverFillRemaining(
            hasScrollBody: false,
            child: ColoredBox(
              color: p.surface,
              child: Align(
                alignment: Alignment.topCenter,
                child: stationStateMessage(
                  context,
                  status: app.stationsStatus == LoadStatus.loading ? LoadStatus.loading : (app.stationsStatus == LoadStatus.error ? LoadStatus.error : LoadStatus.ready),
                  onRetry: () => AppScope.read(context).loadStations(),
                  loadingText: 'Scanning ${app.place.city}…',
                  emptyText: app.filtersActive ? 'No stations match these filters.' : 'No stations here. Try a wider scope.',
                ),
              ),
            ),
          )
        else
          SliverList.builder(
            itemCount: list.length,
            itemBuilder: (context, i) => ColoredBox(color: p.surface, child: StationTile(key: ValueKey(list[i].id), station: list[i], list: list)),
          ),
        SliverToBoxAdapter(child: ColoredBox(color: p.surface, child: const SizedBox(height: 24))),
      ],
    );
  }
}

Future<void> showFilters(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AppScope(state: AppScope.read(context), child: const _FiltersSheet()),
    );

class _FiltersSheet extends StatelessWidget {
  const _FiltersSheet();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    Widget label(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(0, 14, 0, 8),
          child: Text(t.toUpperCase(), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.muted)),
        );
    final t = app.localTime;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('Filters', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.text))),
              if (app.filtersActive) TextButton(onPressed: () => AppScope.read(context).resetFilters(), child: const Text('Reset')),
            ]),
            label('Band'),
            Wrap(spacing: 6, children: [
              for (final b in BandFilter.values)
                ChoiceChip(
                  label: Text(b == BandFilter.all ? 'All' : b.name.toUpperCase()),
                  selected: app.band == b,
                  showCheckmark: false,
                  onSelected: (_) => AppScope.read(context).setBand(b),
                ),
            ]),
            label('Sort'),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final s in SortMode.values)
                ChoiceChip(label: Text(s.label), selected: app.sort == s, showCheckmark: false, onSelected: (_) => AppScope.read(context).setSort(s)),
            ]),
            label('Genre'),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final g in ['all', ...knownGenres])
                ChoiceChip(
                  label: Text(g == 'all' ? 'Any' : g),
                  selected: app.genre == g,
                  showCheckmark: false,
                  onSelected: (_) => AppScope.read(context).setGenre(g),
                ),
            ]),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: app.vibe,
              onChanged: (v) => AppScope.read(context).setVibe(v),
              title: Text('Match the hour', style: TextStyle(color: p.text, fontWeight: FontWeight.w600)),
              subtitle: Text('${t.period} in ${app.place.city}: favours ${t.vibeTags.take(math.min(4, t.vibeTags.length)).join(', ')}', style: TextStyle(color: p.muted, fontSize: 12)),
            ),
          ]),
        ),
      ),
    );
  }
}
