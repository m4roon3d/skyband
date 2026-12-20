import 'package:material_ui/material_ui.dart';

import '../services/ai_listen.dart';
import '../services/dj.dart';
import 'agent.dart';
import 'common.dart';
import 'themed_tour.dart';

/// Now Playing › AI: what did I miss, song meaning, skip ads (and the DJ and song catcher switches).
class AiPanel extends StatelessWidget {
  const AiPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    if (app.current == null) return const SizedBox.shrink();
    final hasGemini = app.audioModel != null;
    return Container(
      key: const Key('ai-panel'),
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.auto_awesome, size: 18, color: p.accent),
          const SizedBox(width: 8),
          Expanded(child: Text('AI', style: TextStyle(fontWeight: FontWeight.w700, color: p.text))),
        ]),
        if (!hasGemini)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Add a Gemini key in Settings › AI agent to unlock: what did I miss, song meaning, skipping ads.',
                style: TextStyle(fontSize: 12.5, color: p.muted)),
          )
        else ...[
          if (app.adNote != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                Icon(Icons.fast_forward_rounded, size: 16, color: p.accent2),
                const SizedBox(width: 6),
                Expanded(child: Text(app.adNote!, style: TextStyle(fontSize: 12.5, color: p.text))),
                TextButton(key: const Key('ad-back'), onPressed: () => AppScope.read(context).backFromHop(), child: const Text('Back now')),
              ]),
            ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            ActionChip(
              key: const Key('ai-catchup'),
              avatar: app.catchUpBusy ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.history_rounded, size: 16),
              label: const Text('What did I miss?'),
              onPressed: app.catchUpBusy ? null : () => _catchUp(context),
            ),
            ActionChip(
              key: const Key('ai-meaning'),
              avatar: app.meaningBusy ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.translate_rounded, size: 16),
              label: const Text('Song meaning'),
              onPressed: app.meaningBusy || !app.canExplainSong ? null : () => _meaning(context),
            ),
            FilterChip(
              key: const Key('ai-adskip'),
              avatar: const Icon(Icons.block_rounded, size: 16),
              label: const Text('Skip ads'),
              selected: app.adSkip,
              onSelected: (v) => AppScope.read(context).setAdSkip(v),
            ),
            ...extraAiChips(context),
          ]),
        ],
      ]),
    );
  }

  Future<void> _catchUp(BuildContext context) async {
    final app = AppScope.read(context);
    if (!app.canCatchUp) {
      await app.whatDidIMiss(5); // explains why not
      return;
    }
    final avail = app.rewind?.available ?? Duration.zero;
    final mins = await showModalBottomSheet<int>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: Text('What did I miss?', style: TextStyle(fontWeight: FontWeight.w800)), subtitle: Text('A short summary of what was said, in English')),
          for (final m in const [2, 5, 10, 15])
            ListTile(
              enabled: avail.inSeconds >= (m == 2 ? 20 : (m - 1) * 60),
              title: Text('Last $m minutes'),
              onTap: () => Navigator.pop(c, m),
            ),
        ]),
      ),
    );
    if (mins == null || !context.mounted) return;
    final r = await app.whatDidIMiss(mins);
    if (r == null || r.isEmpty || !context.mounted) return;
    await _sheet(context, 'The last ${r.minutes} min on ${r.station}', [
      if (r.language.isNotEmpty && r.language.toLowerCase() != 'english') _muted(context, 'Translated from ${r.language}'),
      for (final pt in r.points) _bullet(context, pt),
      if (r.music.isNotEmpty) _muted(context, '♪ ${r.music}'),
    ]);
  }

  Future<void> _meaning(BuildContext context) async {
    final app = AppScope.read(context);
    final r = await app.explainSong();
    if (r == null || !context.mounted) return;
    await _sheet(context, r.display.isEmpty ? 'This song' : r.display, [
      if (r.language.isNotEmpty) _muted(context, 'Sung in ${r.language}'),
      if (r.about.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(r.about)),
      for (final l in r.lines) _line(context, l),
      if (r.artistNote.isNotEmpty) _muted(context, r.artistNote),
    ]);
  }

  static Widget _muted(BuildContext context, String t) =>
      Padding(padding: const EdgeInsets.only(top: 8), child: Text(t, style: TextStyle(fontSize: 12.5, color: AppScope.read(context).palette.muted)));

  static Widget _bullet(BuildContext context, String t) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('•  '), Expanded(child: Text(t))]),
      );

  static Widget _line(BuildContext context, SongLine l) {
    final p = AppScope.read(context).palette;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(l.original, style: TextStyle(fontWeight: FontWeight.w600, color: p.text)),
        if (l.english.isNotEmpty) Text(l.english, style: TextStyle(fontStyle: FontStyle.italic, color: p.soft)),
      ]),
    );
  }

  static Future<void> _sheet(BuildContext context, String title, List<Widget> body) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (c) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.55,
          maxChildSize: 0.9,
          builder: (c, ctl) => ListView(controller: ctl, padding: const EdgeInsets.fromLTRB(20, 18, 20, 28), children: [
            Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            ...body,
          ]),
        ),
      );
}

/// The DJ (off → World Tour only → always) and themed tours.
List<Widget> extraAiChips(BuildContext context) {
  final app = AppScope.of(context);
  final next = {DjMode.off: DjMode.tour, DjMode.tour: DjMode.always, DjMode.always: DjMode.off};
  return [
    FilterChip(
      key: const Key('ai-dj'),
      avatar: app.djTalking ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.record_voice_over_outlined, size: 16),
      label: Text(switch (app.djMode) { DjMode.off => 'DJ', DjMode.tour => 'DJ · tours', DjMode.always => 'DJ · always' }),
      selected: app.djMode != DjMode.off,
      onSelected: (_) {
        final m = next[app.djMode]!;
        AppScope.read(context).setDjMode(m);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
          content: Text(switch (m) {
            DjMode.off => 'DJ off',
            DjMode.tour => 'The DJ introduces each World Tour stop',
            DjMode.always => 'The DJ chats every few songs and at tour stops',
          }),
          duration: const Duration(seconds: 2),
        ));
      },
    ),
    FilterChip(
      key: const Key('ai-catcher'),
      avatar: const Icon(Icons.library_music_outlined, size: 16),
      label: Text(app.songCatcher ? 'Catcher · ${app.caughtToday} today' : 'Song catcher'),
      selected: app.songCatcher,
      onSelected: (v) {
        AppScope.read(context).setSongCatcher(v);
        if (v) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
            content: Text('Every song you hear is kept in Library › Your week, ready to make a playlist'),
            duration: Duration(seconds: 3),
          ));
        }
      },
    ),
    if (app.songCatcher && app.digest.tracks.isNotEmpty)
      ActionChip(key: const Key('ai-catcher-view'), avatar: const Icon(Icons.queue_music_rounded, size: 16), label: const Text('Caught songs'), onPressed: () => showDigest(context)),
    ActionChip(
      key: const Key('ai-themed-tour'),
      avatar: app.tourPlanBusy ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.route_outlined, size: 16),
      label: const Text('Themed tour'),
      onPressed: app.tourPlanBusy ? null : () => showThemedTour(context),
    ),
  ];
}
