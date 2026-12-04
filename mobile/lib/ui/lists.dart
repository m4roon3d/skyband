import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import 'common.dart';
import 'theme.dart';

class _Header extends StatelessWidget {
  const _Header(this.title, this.subtitle);

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Sky.text)),
            const SizedBox(height: 4),
            Text(subtitle, style: const TextStyle(color: Sky.muted, fontSize: 12.5, height: 1.35)),
          ],
        ),
      );
}

class FeaturedScreen extends StatelessWidget {
  const FeaturedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return SafeArea(
      bottom: false,
      child: StationListView(
        stations: app.filtered(app.featured),
        header: const _Header('Featured', 'Free, official high-quality streams from public-service and listener-supported broadcasters.'),
      ),
    );
  }
}

class AirScreen extends StatelessWidget {
  const AirScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: Sky.orange,
        onRefresh: () => AppScope.read(context).loadAir(force: true),
        child: StationListView(
          stations: app.air,
          status: app.airStatus == LoadStatus.idle ? LoadStatus.loading : app.airStatus,
          onRetry: () => AppScope.read(context).loadAir(force: true),
          loadingText: 'Tuning All India Radio…',
          errorText: 'Couldn’t reach All India Radio right now.',
          emptyText: 'No AIR stations are online right now.',
          header: const _Header('All India Radio',
              'Akashvani, Vividh Bharati, FM Gold, FM Rainbow and regional AIR channels. Live, health-checked public streams.'),
        ),
      ),
    );
  }
}

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return SafeArea(
      bottom: false,
      child: DefaultTabController(
        length: 2,
        child: Column(
          children: [
            const TabBar(
              indicatorColor: Sky.orange,
              labelColor: Sky.text,
              unselectedLabelColor: Sky.muted,
              tabs: [Tab(text: 'Saved'), Tab(text: 'Log')],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  StationListView(stations: app.favorites, emptyText: 'Tap the heart on any station to save it here.'),
                  StationListView(
                    stations: app.recent,
                    emptyText: 'Stations you play show up here.',
                    header: app.recent.isEmpty
                        ? null
                        : Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(onPressed: () => AppScope.read(context).clearRecent(), child: const Text('Clear log')),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
