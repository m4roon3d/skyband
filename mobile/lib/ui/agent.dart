import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'common.dart';

// =================================================================== Discover › Ask for a mood

/// "calm instrumental for a rainy drive" → a short queue of matching stations.
class MoodAskCard extends StatefulWidget {
  const MoodAskCard({super.key});

  @override
  State<MoodAskCard> createState() => _MoodAskCardState();
}

class _MoodAskCardState extends State<MoodAskCard> {
  final _c = TextEditingController();

  static const examples = ['calm instrumental for a rainy drive', 'upbeat Tamil retro', 'Persian pop', '80s synth', 'jazz for dinner'];

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _go(String text) async {
    if (text.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    final app = AppScope.read(context);
    final ok = await app.askMood(text);
    if (ok && mounted) _c.clear();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        key: const Key('mood-ask'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [p.accent.withValues(alpha: 0.14), p.surface], begin: Alignment.topLeft, end: const Alignment(0.5, 0.5)),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: p.accent.withValues(alpha: 0.3)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.auto_awesome_rounded, size: 18, color: p.accent),
            const SizedBox(width: 8),
            Expanded(child: Text('Ask for a mood', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: p.text))),
            Text(app.agentOn ? 'AI · ${app.textModel!.name}' : 'Word match', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.muted)),
          ]),
          const SizedBox(height: 10),
          TextField(
            key: const Key('mood-ask-field'),
            controller: _c,
            enabled: !app.moodBusy,
            textInputAction: TextInputAction.go,
            onSubmitted: _go,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Say or type what you feel like hearing',
              filled: true,
              fillColor: p.bg.withValues(alpha: 0.5),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              suffixIcon: app.moodBusy
                  ? Padding(padding: const EdgeInsets.all(12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: p.accent)))
                  : IconButton(key: const Key('mood-ask-go'), tooltip: 'Play', onPressed: () => _go(_c.text), icon: Icon(Icons.play_arrow_rounded, color: p.accent)),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final e in examples)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(visualDensity: VisualDensity.compact, label: Text(e, style: const TextStyle(fontSize: 12)), onPressed: app.moodBusy ? null : () => _go(e)),
                ),
            ]),
          ),
          if (!app.agentOn)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Add a Claude or Gemini key in Settings › AI agent to understand any request.', style: TextStyle(fontSize: 11.5, color: p.muted)),
            ),
        ]),
      ),
    );
  }
}

// =================================================================== Now Playing › captions

/// Talk radio in English: a switch, and the latest captions.
class CaptionsPanel extends StatelessWidget {
  const CaptionsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    if (app.current == null || app.sampler == null) return const SizedBox.shrink();
    final can = app.canTranslate;
    return Container(
      key: const Key('captions-panel'),
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 10),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.translate_rounded, size: 18, color: app.translating ? p.accent2 : p.muted),
          const SizedBox(width: 8),
          Expanded(child: Text('Translate talk to English', style: TextStyle(fontWeight: FontWeight.w700, color: p.text))),
          Switch(
            key: const Key('captions-switch'),
            value: app.translating,
            activeTrackColor: p.accent2,
            onChanged: can ? (v) => AppScope.read(context).setTranslate(v) : null,
          ),
        ]),
        if (!can)
          Text('Needs a Gemini key in Settings › AI agent (Gemini can listen to audio).', style: TextStyle(fontSize: 12, color: p.muted))
        else if (app.translating) ...[
          if (app.captions.isEmpty)
            Row(children: [
              if (app.captionBusy) ...[
                SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: p.accent2)),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(app.captionMusic ? 'Music playing: captions appear when someone talks.' : 'Listening… the first caption takes about 20 seconds.',
                    style: TextStyle(fontSize: 12.5, color: p.muted)),
              ),
            ])
          else ...[
            for (final (i, c) in app.captions.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 6, right: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (i == 0 && c.language.isNotEmpty)
                    Text('FROM ${c.language.toUpperCase()}', style: TextStyle(fontSize: 10.5, letterSpacing: 1, fontWeight: FontWeight.w800, color: p.muted)),
                  Text(c.english,
                      key: i == 0 ? const Key('caption-latest') : null,
                      style: TextStyle(fontSize: i == 0 ? 15 : 13, height: 1.35, color: i == 0 ? p.text : p.muted)),
                ]),
              ),
            if (app.captionMusic) Text('Music playing now.', style: TextStyle(fontSize: 12, color: p.muted)),
          ],
          Text('About 15 to 20 seconds behind the radio, with short gaps.', style: TextStyle(fontSize: 11, color: p.muted)),
        ] else
          Text('Live English captions when a foreign station is talking rather than playing music.', style: TextStyle(fontSize: 12, color: p.muted)),
      ]),
    );
  }
}

// =================================================================== Library › Your week

class DigestCard extends StatelessWidget {
  const DigestCard({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final d = app.digest;
    if (d.isEmpty) return const SizedBox.shrink();
    final fresh = app.digestReady;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: fresh ? p.accent : p.line)),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: const Key('digest-card'),
          leading: Icon(Icons.insights_rounded, color: p.accent),
          title: Row(children: [
            Text('Your week', style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
            if (fresh) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(8)),
                child: Text('NEW', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: p.onAccent)),
              ),
            ],
          ]),
          subtitle: Text(app.digestNote ?? d.summary, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.muted)),
          trailing: Icon(Icons.chevron_right, color: p.muted),
          onTap: () => showDigest(context),
        ),
      ),
    );
  }
}

Future<void> showDigest(BuildContext context) {
  final app = AppScope.read(context);
  app.markDigestSeen();
  if (app.agentOn && app.digestNote == null) app.describeWeek();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) {
      final app = AppScope.of(c);
      final p = app.palette;
      final d = app.digest;
      final tracks = d.tracks;
      Widget facts(String label, List<(String, int)> xs) => xs.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: '$label  ', style: TextStyle(color: p.muted, fontSize: 12.5)),
                TextSpan(text: xs.map((x) => '${x.$1} (${x.$2})').join(' · '), style: TextStyle(color: p.soft, fontSize: 12.5)),
              ])),
            );
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.8),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 16), children: [
            Text('Your week on skyband', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.text)),
            const SizedBox(height: 6),
            Text(app.digestNote ?? d.summary, key: const Key('digest-summary'), style: TextStyle(fontSize: 15, height: 1.35, color: p.text)),
            if (app.digestBusy)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Asking ${app.textModel?.name ?? 'the AI'} to describe it…', style: TextStyle(fontSize: 12, color: p.muted)),
              ),
            facts('Artists', d.topArtists),
            facts('Genres', d.topTags),
            facts('Stations', d.topStations),
            facts('Countries', d.countries),
            const SizedBox(height: 14),
            Text('Make it a playlist', style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
            const SizedBox(height: 4),
            Text('Copies the ${tracks.length} songs as a list. Paste it into TuneMyMusic to build a Spotify or YouTube Music playlist.',
                style: TextStyle(fontSize: 12.5, color: p.muted)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                key: const Key('digest-copy'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: d.playlistText));
                  launchUrl(Uri.parse('https://www.tunemymusic.com/transfer'), mode: LaunchMode.externalApplication);
                },
                icon: const Icon(Icons.playlist_add_rounded),
                label: const Text('Copy and open TuneMyMusic'),
              ),
              OutlinedButton.icon(
                key: const Key('digest-share'),
                onPressed: () => SharePlus.instance.share(ShareParams(text: 'My week on skyband\n\n${d.playlistText}')),
                icon: const Icon(Icons.ios_share),
                label: const Text('Share list'),
              ),
            ]),
            const SizedBox(height: 14),
            Text('Songs', style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
            for (final s in tracks.take(100))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: p.text)),
                subtitle: Text([s.artist, s.station].where((x) => x.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted)),
              ),
          ]),
        ),
      );
    },
  );
}

// =================================================================== Settings › AI agent

class AgentSettings extends StatefulWidget {
  const AgentSettings({super.key});

  @override
  State<AgentSettings> createState() => _AgentSettingsState();
}

class _AgentSettingsState extends State<AgentSettings> {
  late final TextEditingController _claude, _gemini;
  bool _show = false;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    _claude = TextEditingController(text: app.claudeKey);
    _gemini = TextEditingController(text: app.geminiKey);
  }

  @override
  void dispose() {
    _claude.dispose();
    _gemini.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          isDense: true,
          suffixIcon: IconButton(
            tooltip: _show ? 'Hide' : 'Show',
            onPressed: () => setState(() => _show = !_show),
            icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
          ),
        );
    final status = [
      if (app.claudeKey.isNotEmpty) 'Claude',
      if (app.geminiKey.isNotEmpty) 'Gemini',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: p.line)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.auto_awesome_rounded, color: status.isEmpty ? p.muted : p.accent2),
              const SizedBox(width: 12),
              Expanded(child: Text('AI agent', style: TextStyle(fontWeight: FontWeight.w600, color: p.text))),
              Text(status.isEmpty ? 'Off' : 'On · ${status.join(' + ')}',
                  key: const Key('agent-status'), style: TextStyle(fontWeight: FontWeight.w800, color: status.isEmpty ? p.muted : p.accent2)),
            ]),
            const SizedBox(height: 6),
            Text(
              'Understands mood requests, describes your week, and checks “same station?” when fixing a dead saved station. '
              'A Gemini key also turns on English captions for talk radio. Keys stay on this phone and are never backed up. '
              'The model is only called when you ask for something or a saved station breaks; captions call it every 15 seconds while on.',
              style: TextStyle(fontSize: 12.5, height: 1.35, color: p.muted),
            ),
            const SizedBox(height: 10),
            TextField(key: const Key('agent-claude-key'), controller: _claude, obscureText: !_show, autocorrect: false, enableSuggestions: false, decoration: deco('Claude API key (Haiku)')),
            const SizedBox(height: 8),
            TextField(key: const Key('agent-gemini-key'), controller: _gemini, obscureText: !_show, autocorrect: false, enableSuggestions: false, decoration: deco('Gemini API key (Flash, for captions)')),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Wrap(children: [
                  TextButton(onPressed: () => launchUrl(Uri.parse('https://console.anthropic.com/settings/keys'), mode: LaunchMode.externalApplication), child: const Text('Get Claude key')),
                  TextButton(onPressed: () => launchUrl(Uri.parse('https://aistudio.google.com/apikey'), mode: LaunchMode.externalApplication), child: const Text('Get Gemini key')),
                ]),
              ),
              FilledButton(
                key: const Key('agent-save'),
                onPressed: () {
                  AppScope.read(context).setAgentKeys(claude: _claude.text, gemini: _gemini.text);
                  FocusScope.of(context).unfocus();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved')));
                },
                child: const Text('Save'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

