import 'package:material_ui/material_ui.dart';

import '../data/catalogue.dart';
import '../state/app_state.dart';
import 'common.dart';

/// A full-screen station list with the player bar at the bottom (Featured, AIR, search results).
class StationPage extends StatelessWidget {
  const StationPage({super.key, required this.title, required this.body});

  final String title;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final p = context.sky;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)), backgroundColor: p.bg, foregroundColor: p.text),
      body: body,
      bottomNavigationBar: SafeArea(child: PlayerBar(onOpen: () => openNowPlaying(context))),
    );
  }
}

/// Set by app.dart so list pages can open Now Playing without importing it (avoids an import cycle).
void Function(BuildContext context) openNowPlaying = (_) {};

Future<void> openFeatured(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => const StationPage(title: 'Featured', body: _FeaturedBody()),
    ));

Future<void> openAir(BuildContext context) {
  AppScope.read(context).loadAir();
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => const StationPage(title: 'All India Radio', body: AirBody()),
  ));
}

class _Blurb extends StatelessWidget {
  const _Blurb(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: Text(text, style: TextStyle(color: context.sky.muted, fontSize: 12.5, height: 1.35)),
      );
}

class _FeaturedBody extends StatelessWidget {
  const _FeaturedBody();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return StationListView(
      stations: app.featured,
      header: const _Blurb('Free, official high-quality streams from public-service and listener-supported broadcasters.'),
    );
  }
}

class AirBody extends StatelessWidget {
  const AirBody({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return RefreshIndicator(
      onRefresh: () => AppScope.read(context).loadAir(force: true),
      child: StationListView(
        stations: app.air,
        status: app.airStatus == LoadStatus.idle ? LoadStatus.loading : app.airStatus,
        onRetry: () => AppScope.read(context).loadAir(force: true),
        loadingText: 'Tuning All India Radio…',
        errorText: 'Couldn’t reach All India Radio right now.',
        emptyText: 'No AIR stations are online right now.',
        header: const _Blurb('Akashvani, Vividh Bharati, FM Gold, FM Rainbow and regional AIR channels. Live, health-checked public streams.'),
      ),
    );
  }
}

IconData moodIcon(String id) => switch (id) {
      'focus' => Icons.center_focus_strong_outlined,
      'chill' => Icons.waves,
      'cozy' => Icons.coffee_outlined,
      'party' => Icons.celebration_outlined,
      'workout' => Icons.fitness_center,
      'classical' => Icons.piano,
      'sleep' => Icons.nightlight_outlined,
      _ => Icons.public,
    };

/// The eight moods, four across.
class MoodGrid extends StatelessWidget {
  const MoodGrid({super.key, this.onPicked});

  final VoidCallback? onPicked;

  @override
  Widget build(BuildContext context) {
    final p = context.sky;
    final colors = [p.sky, p.accent2, p.gold, p.rose, p.accent, p.sky, p.accent2, p.accent];
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 1.25,
      children: [
        for (var i = 0; i < moods.length; i++)
          Material(
            color: p.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.line)),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                onPicked?.call();
                AppScope.read(context).tuneMood(moods[i]);
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(moodIcon(moods[i].id), size: 19, color: colors[i]),
                  const SizedBox(height: 4),
                  Text(moods[i].label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.text)),
                ]),
              ),
            ),
          ),
      ],
    );
  }
}
