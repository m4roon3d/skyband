import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/player.dart';
import '../state/app_state.dart';
import 'common.dart';
import 'theme.dart';

class PlayButton extends StatelessWidget {
  const PlayButton({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: Material(
        color: Sky.orange,
        shape: const CircleBorder(),
        child: InkWell(
          key: const Key('play-pause'),
          customBorder: const CircleBorder(),
          onTap: () => AppScope.read(context).togglePlay(),
          child: Center(
            child: app.isBusy
                ? SizedBox(width: size * 0.42, height: size * 0.42, child: const CircularProgressIndicator(strokeWidth: 2.4, color: Sky.bg))
                : Icon(app.isPlaying ? Icons.pause : Icons.play_arrow, color: Sky.bg, size: size * 0.56),
          ),
        ),
      ),
    );
  }
}

/// The pill above the bottom navigation.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.current;
    if (s == null) return const SizedBox.shrink();
    final subtitle = app.status == PlayerStatus.error
        ? 'Offline. Tap play to retry'
        : app.isBusy
            ? 'Tuning…'
            : [if (s.place.isNotEmpty) s.place, s.quality].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Material(
        color: Sky.raised,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          key: const Key('mini-player'),
          borderRadius: BorderRadius.circular(22),
          onTap: () => showPlayerSheet(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, color: Sky.text)),
                      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: app.status == PlayerStatus.error ? Sky.rose : Sky.muted)),
                    ],
                  ),
                ),
                const PlayButton(size: 40),
                IconButton(tooltip: 'Next', icon: const Icon(Icons.skip_next, color: Sky.text), onPressed: () => AppScope.read(context).next()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showPlayerSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AppScope(state: AppScope.read(context), child: const PlayerSheet()),
    );

class PlayerSheet extends StatelessWidget {
  const PlayerSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.current;
    if (s == null) return const SizedBox(height: 120);
    final fav = app.isFavorite(s);
    final sleepLeft = app.sleepAt?.difference(DateTime.now());
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF2A1405), Sky.raised], begin: Alignment.topLeft, end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: Sky.orange.withValues(alpha: 0.35)),
              ),
              child: Icon(app.isPlaying ? Icons.graphic_eq : Icons.radio, size: 52, color: Sky.orange),
            ),
            const SizedBox(height: 18),
            Text(s.name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Sky.text)),
            const SizedBox(height: 4),
            Text([if (s.place.isNotEmpty) s.place, s.quality].join(' · '), textAlign: TextAlign.center, style: const TextStyle(color: Sky.muted)),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SignalBars(pct: s.reliability, failed: app.failed.contains(s.id)),
                const SizedBox(width: 6),
                Text(app.failed.contains(s.id) ? 'Failed this session' : '${s.reliability}% likely to play',
                    style: const TextStyle(color: Sky.muted, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(iconSize: 34, tooltip: 'Previous', icon: const Icon(Icons.skip_previous, color: Sky.text), onPressed: () => AppScope.read(context).previous()),
                const SizedBox(width: 18),
                const PlayButton(size: 68),
                const SizedBox(width: 18),
                IconButton(iconSize: 34, tooltip: 'Next', icon: const Icon(Icons.skip_next, color: Sky.text), onPressed: () => AppScope.read(context).next()),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _Action(icon: fav ? Icons.favorite : Icons.favorite_border, label: fav ? 'Saved' : 'Save', active: fav, onTap: () => AppScope.read(context).toggleFavorite(s)),
                _Action(
                  icon: Icons.ios_share,
                  label: 'Share',
                  onTap: () => SharePlus.instance.share(ShareParams(text: '${s.name} on skyband\n${AppScope.read(context).shareUrl(s)}')),
                ),
                _Action(
                  icon: Icons.bedtime_outlined,
                  label: sleepLeft == null ? 'Sleep' : '${sleepLeft.inMinutes + 1}m',
                  active: sleepLeft != null,
                  onTap: () => _pickSleep(context),
                ),
                if (s.homepage.startsWith('http'))
                  _Action(icon: Icons.public, label: 'Website', onTap: () => launchUrl(Uri.parse(s.homepage), mode: LaunchMode.externalApplication)),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: Sky.orange,
              title: const Text('Auto-skip dead streams', style: TextStyle(fontSize: 14)),
              subtitle: const Text('Moves to the next station after 12 seconds of silence', style: TextStyle(fontSize: 12, color: Sky.muted)),
              value: app.autoSkip,
              onChanged: (v) => AppScope.read(context).setAutoSkip(v),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickSleep(BuildContext context) async {
    final app = AppScope.read(context);
    final choice = await showModalBottomSheet<int>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final m in const [15, 30, 60, 90]) ListTile(title: Text('$m minutes'), onTap: () => Navigator.pop(c, m)),
            if (app.sleepAt != null) ListTile(title: const Text('Turn off', style: TextStyle(color: Sky.rose)), onTap: () => Navigator.pop(c, 0)),
          ],
        ),
      ),
    );
    if (choice == null) return;
    app.setSleepTimer(choice == 0 ? null : Duration(minutes: choice));
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap, this.active = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Column(
            children: [
              Icon(icon, color: active ? Sky.orange : Sky.text),
              const SizedBox(height: 4),
              Text(label, style: TextStyle(fontSize: 11.5, color: active ? Sky.orange : Sky.muted)),
            ],
          ),
        ),
      );
}
