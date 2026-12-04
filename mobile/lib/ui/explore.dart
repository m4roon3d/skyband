import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../models/place.dart';
import '../state/app_state.dart';
import 'common.dart';
import 'search.dart';
import 'theme.dart';

/// Map on top, the dial for the current place below.
class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key, this.showMap = true});

  /// Widget tests turn the tile map off (no network, no platform views).
  final bool showMap;

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  final _map = MapController();
  Place? _shownPlace;
  Scope? _shownScope;
  bool _mapReady = false;

  static double zoomFor(Scope s) => switch (s) {
        Scope.nearby => 8.5,
        Scope.region => 6,
        Scope.country => 4.2,
        Scope.world => 1.6,
      };

  void _syncMap(AppState app) {
    if (!widget.showMap || !_mapReady) return;
    if (identical(_shownPlace, app.place) && _shownScope == app.scope) return;
    _shownPlace = app.place;
    _shownScope = app.scope;
    _map.move(LatLng(app.place.lat, app.place.lng), zoomFor(app.scope));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncMap(app);
    });
    final list = app.filtered(app.stations);
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          _TopBar(onSearch: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SearchScreen()))),
          if (widget.showMap)
            SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.30,
              child: Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: FlutterMap(
                      mapController: _map,
                      options: MapOptions(
                        initialCenter: LatLng(app.place.lat, app.place.lng),
                        initialZoom: zoomFor(app.scope),
                        minZoom: 1,
                        maxZoom: 16,
                        backgroundColor: Sky.surface,
                        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                        onMapReady: () {
                          _mapReady = true;
                          _syncMap(app);
                        },
                        onTap: (_, point) => AppScope.read(context).tuneTo(point.latitude, point.longitude),
                      ),
                      children: [
                        TileLayer(
                          urlTemplate: 'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Dark_Gray_Base/MapServer/tile/{z}/{y}/{x}',
                          userAgentPackageName: 'io.github.m4roon3d.skyband',
                          maxNativeZoom: 16,
                        ),
                        MarkerLayer(
                          markers: [
                            for (final s in list.where((s) => s.hasGeo).take(150))
                              Marker(
                                point: LatLng(s.lat!, s.lng!),
                                width: 14,
                                height: 14,
                                child: GestureDetector(
                                  onTap: () => AppScope.read(context).playFrom(list, s),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: app.current == s ? Sky.orange : Sky.signal(s.reliability),
                                      shape: BoxShape.circle,
                                      border: Border.all(color: Sky.bg, width: 2),
                                    ),
                                  ),
                                ),
                              ),
                            Marker(
                              point: LatLng(app.place.lat, app.place.lng),
                              width: 26,
                              height: 26,
                              child: const Icon(Icons.location_on, color: Sky.orange, size: 26),
                            ),
                          ],
                        ),
                        const Align(
                          alignment: Alignment.bottomLeft,
                          child: Padding(
                            padding: EdgeInsets.all(6),
                            child: Text('Esri, HERE, Garmin', style: TextStyle(fontSize: 9, color: Sky.muted)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Column(
                      children: [
                        _MapButton(icon: Icons.casino_outlined, tooltip: 'Spin the globe', onTap: () => AppScope.read(context).spin()),
                        const SizedBox(height: 8),
                        _MapButton(icon: Icons.my_location, tooltip: 'Near me', onTap: () => AppScope.read(context).useMyLocation()),
                      ],
                    ),
                  ),
                ],
              ),
            ).padded(),
          _PlaceHeader(app: app),
          Expanded(
            child: RefreshIndicator(
              color: Sky.orange,
              onRefresh: () => AppScope.read(context).loadStations(),
              child: StationListView(
                stations: list,
                status: app.stationsStatus,
                onRetry: () => AppScope.read(context).loadStations(),
                loadingText: 'Scanning ${app.place.city}…',
                emptyText: 'No stations matched. Try a wider scope or another band.',
                header: app.stationsStatus == LoadStatus.error && app.stations.isNotEmpty
                    ? const Padding(
                        padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                        child: Text('Offline: showing Featured streams for now. Pull down to retry.',
                            style: TextStyle(color: Sky.amber, fontSize: 12)),
                      )
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

extension on Widget {
  Widget padded() => Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: this);
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onSearch});

  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        child: Row(
          children: [
            const Wordmark(),
            const SizedBox(width: 12),
            Expanded(
              child: InkWell(
                key: const Key('search-box'),
                borderRadius: BorderRadius.circular(14),
                onTap: onSearch,
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(color: Sky.raised, borderRadius: BorderRadius.circular(14), border: Border.all(color: Sky.line)),
                  child: const Row(
                    children: [
                      Icon(Icons.search, size: 18, color: Sky.muted),
                      SizedBox(width: 8),
                      Expanded(child: Text('City, station or genre', overflow: TextOverflow.ellipsis, style: TextStyle(color: Sky.muted, fontSize: 13.5))),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}

class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Sky.bg.withValues(alpha: 0.85),
        shape: const CircleBorder(),
        child: IconButton(tooltip: tooltip, icon: Icon(icon, size: 20, color: Sky.text), onPressed: onTap),
      );
}

class _PlaceHeader extends StatelessWidget {
  const _PlaceHeader({required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    final title = switch (app.scope) {
      Scope.world => 'World',
      Scope.country => app.place.country.isEmpty ? app.place.city : app.place.country,
      Scope.region => app.place.region.isEmpty ? app.place.city : app.place.region,
      Scope.nearby => app.place.city,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Sky.text)),
                    Text(
                      '${app.place.subtitle.isEmpty ? 'Tap the map to tune anywhere' : app.place.subtitle} · ${app.filtered(app.stations).length} stations',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Sky.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              FilledButton.tonalIcon(
                key: const Key('best-button'),
                onPressed: () {
                  final a = AppScope.read(context);
                  final list = a.filtered(a.stations).where((s) => !a.failed.contains(s.id)).toList();
                  if (list.isNotEmpty) a.playFrom(list, list.first);
                },
                icon: const Icon(Icons.play_arrow, size: 18),
                label: const Text('Best'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final s in Scope.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(s.label),
                      selected: app.scope == s,
                      onSelected: (_) => AppScope.read(context).setScope(s),
                    ),
                  ),
                const SizedBox(width: 8),
                for (final b in BandFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text(b == BandFilter.all ? 'All bands' : b.name.toUpperCase()),
                      selected: app.band == b,
                      showCheckmark: false,
                      onSelected: (_) => AppScope.read(context).setBand(b),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
