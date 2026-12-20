import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// Cast: the Chromecasts, Nest speakers and Cast TVs on the Wi-Fi, picked from skyband's own list.
Future<void> showCastSheet(BuildContext context) async {
  final app = AppScope.read(context);
  app.setCastDiscovery(true);
  await showModalBottomSheet<void>(context: context, builder: (_) => const _CastSheet());
  app.setCastDiscovery(false);
}

class _CastSheet extends StatelessWidget {
  const _CastSheet();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text(app.casting ? 'Casting to ${app.castStatus.device}' : 'Cast to a speaker or TV',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.text)),
          ),
          if (app.casting)
            ListTile(
              key: const Key('cast-stop'),
              leading: Icon(Icons.cast_connected, color: p.accent),
              title: const Text('Stop casting'),
              subtitle: const Text('The phone carries on playing'),
              onTap: () {
                AppScope.read(context).stopCasting();
                Navigator.pop(context);
              },
            )
          else if (app.castDevices.isEmpty)
            ListTile(
              leading: const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
              title: const Text('Looking on your Wi-Fi…'),
              subtitle: Text('Chromecast, Nest speakers and TVs with Google Cast show up here. Your phone needs to be on the same Wi-Fi.',
                  style: TextStyle(fontSize: 12, color: p.muted)),
            )
          else
            for (final d in app.castDevices)
              ListTile(
                key: ValueKey('cast-${d.id}'),
                leading: Icon(d.description.toLowerCase().contains('tv') ? Icons.tv : Icons.speaker_group_outlined),
                title: Text(d.name),
                subtitle: d.description.isEmpty ? null : Text(d.description),
                onTap: () {
                  AppScope.read(context).castTo(d);
                  Navigator.pop(context);
                },
              ),
        ]),
      ),
    );
  }
}
