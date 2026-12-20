import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../models/station.dart';
import '../services/share_card.dart';
import 'common.dart';

/// Share › Listen together: a link that opens the same station (in the app, or the web app), or a card image with it.
Future<void> showListenTogether(BuildContext context, Station s) async {
  final app = AppScope.read(context);
  final link = app.shareUrl(s);
  final song = app.song?.display;
  final text = song == null ? 'Listen to ${s.name} with me on skyband\n$link' : 'Listening to $song on ${s.name}. Tune in with me on skyband\n$link';
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          title: const Text('Listen together', style: TextStyle(fontWeight: FontWeight.w800)),
          subtitle: const Text('Friends open the link and hear the same station: in skyband if they have it, otherwise in their browser.'),
        ),
        ListTile(key: const Key('together-card'), leading: const Icon(Icons.image_outlined), title: const Text('Share a card'), subtitle: const Text('A picture of what’s playing, with the link'), onTap: () => Navigator.pop(c, 'card')),
        ListTile(key: const Key('together-link'), leading: const Icon(Icons.link_rounded), title: const Text('Send the link'), onTap: () => Navigator.pop(c, 'link')),
      ]),
    ),
  );
  if (choice == null) return;
  if (choice == 'card') {
    final file = await makeShareCard(station: s.name, place: s.place, song: song, cover: app.albumArt, palette: app.palette);
    if (file != null) {
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'image/png')], text: text));
      return;
    }
  }
  await SharePlus.instance.share(ShareParams(text: text));
}
