import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import 'add_station.dart';
import 'agent.dart';
import 'taste_card.dart';
import 'appearance.dart';
import 'backup.dart';
import 'common.dart';

/// Library: World Passport, listening stats, Saved and Log. The gear opens Appearance.
class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    return SafeArea(
      bottom: false,
      child: DefaultTabController(
        length: 2,
        child: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 0),
                child: Row(children: [
                  Expanded(child: Text('Library', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: p.text))),
                  IconButton.outlined(
                    key: const Key('open-backup-library'),
                    tooltip: 'Encrypted backup',
                    style: IconButton.styleFrom(side: BorderSide(color: p.line), backgroundColor: p.surface),
                    onPressed: () => openBackup(context),
                    icon: Icon(Icons.enhanced_encryption_outlined, color: p.text),
                  ),
                  const SizedBox(width: 6),
                  IconButton.outlined(
                    key: const Key('open-appearance'),
                    tooltip: 'Settings: theme, widget, backup',
                    style: IconButton.styleFrom(side: BorderSide(color: p.line), backgroundColor: p.surface),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AppearanceScreen())),
                    icon: Icon(Icons.settings_outlined, color: p.text),
                  ),
                ]),
              ),
            ),
            const SliverToBoxAdapter(child: _PassportCard()),
            const SliverToBoxAdapter(child: _StatsRow()),
            const SliverToBoxAdapter(child: TasteCard()),
            const SliverToBoxAdapter(child: DigestCard()),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(16)),
                  child: TabBar(
                    dividerHeight: 0,
                    indicatorSize: TabBarIndicatorSize.tab,
                    indicator: BoxDecoration(color: p.text, borderRadius: BorderRadius.circular(12)),
                    labelColor: p.bg,
                    unselectedLabelColor: p.muted,
                    labelStyle: const TextStyle(fontWeight: FontWeight.w700),
                    tabs: [Tab(height: 36, text: 'Saved · ${app.favorites.length}'), const Tab(height: 36, text: 'Log')],
                  ),
                ),
              ),
            ),
          ],
          body: TabBarView(children: [
            StationListView(
              stations: app.favorites,
              emptyText: 'Tap the heart on any station to save it here.',
              header: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    key: const Key('add-station'),
                    onPressed: () => showAddStation(context),
                    icon: const Icon(Icons.add_link_rounded, size: 18),
                    label: const Text('Add a station'),
                  ),
                ),
              ),
            ),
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
          ]),
        ),
      ),
    );
  }
}

class _PassportCard extends StatelessWidget {
  const _PassportCard();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final stamps = app.passport;
    final colors = [p.accent, p.accent2, p.sky, p.gold, p.rose];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Container(
        key: const Key('passport'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [p.accent2.withValues(alpha: 0.14), p.surface], begin: Alignment.topLeft, end: const Alignment(0.4, 0.4)),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: p.accent2.withValues(alpha: 0.28)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('World Passport', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: p.text))),
            Text('${stamps.length} ${stamps.length == 1 ? 'country' : 'countries'}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.accent2)),
          ]),
          const SizedBox(height: 10),
          if (stamps.isEmpty)
            Text('Play any station to collect its country’s stamp. World Tour visits countries you haven’t stamped yet.',
                style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.35))
          else ...[
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (var i = 0; i < stamps.length && i < 18; i++)
                Tooltip(
                  message: stamps[i].country,
                  child: Transform.rotate(
                    angle: ((i * 37) % 15 - 7) * 3.14159 / 180,
                    child: Container(
                      width: 46,
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: colors[i % colors.length], width: 2)),
                      child: Text(
                        stamps[i].countryCode.isNotEmpty ? stamps[i].countryCode : (stamps[i].country.length >= 2 ? stamps[i].country.substring(0, 2) : stamps[i].country).toUpperCase(),
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: colors[i % colors.length]),
                      ),
                    ),
                  ),
                ),
            ]),
            if (stamps.length > 18) Padding(padding: const EdgeInsets.only(top: 8), child: Text('+${stamps.length - 18} more', style: TextStyle(color: p.muted, fontSize: 12))),
          ],
        ]),
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    Widget stat(String v, String l) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.text)),
              Text(l, style: TextStyle(fontSize: 11.5, color: p.muted)),
            ]),
          ),
        );
    final top = app.topStations;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Column(children: [
        Row(children: [
          stat(AppState.formatListen(app.listenedToday), 'Today'),
          const SizedBox(width: 8),
          stat(AppState.formatListen(app.listenedWeek), 'Last 7 days'),
          const SizedBox(width: 8),
          stat('${app.statsCountries.length}', 'Countries heard'),
        ]),
        if (top.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Text('Most played  ', style: TextStyle(fontSize: 12, color: p.muted)),
              Expanded(
                child: Text(top.map((t) => '${t.name} (${AppState.formatListen(t.seconds)})').join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.soft)),
              ),
            ]),
          ),
      ]),
    );
  }
}
