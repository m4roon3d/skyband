import 'package:material_ui/material_ui.dart';

import '../data/catalogue.dart';
import 'agent.dart';
import 'common.dart';
import 'for_you.dart';
import 'lists.dart';
import 'search.dart';

/// Discover: search, For you, Featured, All India Radio, moods and quick hops.
class DiscoverScreen extends StatelessWidget {
  const DiscoverScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final feats = app.featured;
    final tints = [p.accent2, p.accent, p.sky, p.gold];
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Text('Discover', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: p.text)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Material(
              color: p.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(23), side: BorderSide(color: p.line)),
              child: InkWell(
                key: const Key('discover-search'),
                borderRadius: BorderRadius.circular(23),
                onTap: () => openSearch(context),
                child: SizedBox(
                  height: 46,
                  child: Row(children: [
                    const SizedBox(width: 14),
                    Icon(Icons.search, color: p.muted, size: 20),
                    const SizedBox(width: 10),
                    Expanded(child: Text('City, station, genre, or “AIR”', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 14))),
                  ]),
                ),
              ),
            ),
          ),
          const ForYouRow(),
          SectionTitle('Featured',
              trailing: TextButton(onPressed: () => openFeatured(context), child: Text('See all ${feats.length}'))),
          SizedBox(
            height: 100,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: 8,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                final s = feats[i];
                final tint = tints[i % tints.length];
                return Material(
                  color: p.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: p.line)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => AppScope.read(context).playFrom(feats, s),
                    child: Container(
                      width: 140,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [tint.withValues(alpha: 0.22), p.surface], begin: Alignment.topLeft, end: Alignment(0.6, 0.6)),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        Icon(Icons.star_rounded, color: p.gold, size: 18),
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.name.replaceFirst('SomaFM — ', '').replaceFirst('Radio Paradise — ', 'RP '),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: p.text)),
                          Text(s.place, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: p.muted)),
                        ]),
                      ]),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Material(
              color: p.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: p.accent.withValues(alpha: 0.3))),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const Key('air-banner'),
                onTap: () => openAir(context),
                child: Container(
                  height: 82,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(gradient: LinearGradient(colors: [p.artTint, p.surface], begin: Alignment.centerLeft, end: const Alignment(0.3, 0))),
                  child: Row(children: [
                    Container(
                      width: 50,
                      height: 50,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(14)),
                      child: Text('AIR', style: TextStyle(fontWeight: FontWeight.w900, color: p.onAccent, fontSize: 15)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('All India Radio', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: p.text)),
                        Text('Akashvani, Vividh Bharati, FM Gold, FM Rainbow and regional AIR',
                            maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.muted)),
                      ]),
                    ),
                    Icon(Icons.chevron_right, color: p.muted),
                  ]),
                ),
              ),
            ),
          ),
          const SectionTitle('Mood radio'),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: MoodGrid()),
          const MoodAskCard(),
          const SectionTitle('Quick hop'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final pl in quickHopPlaces)
                ActionChip(label: Text(pl.city), onPressed: () => AppScope.read(context).quickHop(pl)),
            ]),
          ),
        ],
      ),
    );
  }
}
