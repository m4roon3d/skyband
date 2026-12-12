import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'common.dart';

/// Settings › Song recognition: which service "What's this song?" uses, and its key.
class RecognitionSettings extends StatefulWidget {
  const RecognitionSettings({super.key});

  @override
  State<RecognitionSettings> createState() => _RecognitionSettingsState();
}

class _RecognitionSettingsState extends State<RecognitionSettings> {
  late String _svc;
  late final TextEditingController _c;
  bool _show = false;

  static const _info = {
    'audiotag': ('AudioTag API key', 'https://user.audiotag.info/', 'Free up to 3 hours of audio a month, about 700 songs. Sign up, then copy the key from “API keys”.'),
    'audd': ('AudD API token', 'https://dashboard.audd.io/', '300 free identifications, then paid.'),
  };

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    _svc = app.recognitionService;
    _c = TextEditingController(text: app.recognitionKey(_svc));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final rec = app.recognizer;
    final (label, url, note) = _info[_svc]!;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: p.line)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.manage_search_rounded, color: rec != null || app.identifyWithAi ? p.accent2 : p.muted),
              const SizedBox(width: 12),
              Expanded(child: Text('What’s this song?', style: TextStyle(fontWeight: FontWeight.w600, color: p.text))),
              Text(
                rec != null ? 'On · ${rec.name}${app.identifyWithAi ? ' + AI' : ''}' : (app.identifyWithAi ? 'On · AI' : 'Off'),
                key: const Key('recognition-status'),
                style: TextStyle(fontWeight: FontWeight.w800, color: rec != null || app.identifyWithAi ? p.accent2 : p.muted),
              ),
            ]),
            const SizedBox(height: 6),
            Text(
              'Records a few seconds of the station’s own stream (not your microphone) and identifies it. '
              'More reliable than Shazam, which has to hear the song through the phone. With a Gemini key '
              '(Settings › AI agent) the AI also listens: it names songs these services miss and checks its answer '
              'on Apple Music and Deezer. A key here is optional.',
              style: TextStyle(fontSize: 12.5, height: 1.35, color: p.muted),
            ),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              key: const Key('recognition-service'),
              segments: const [
                ButtonSegment(value: 'audiotag', label: Text('AudioTag (free)')),
                ButtonSegment(value: 'audd', label: Text('AudD')),
              ],
              selected: {_svc},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() {
                _svc = v.first;
                _c.text = AppScope.read(context).recognitionKey(_svc);
              }),
            ),
            const SizedBox(height: 8),
            Text(note, style: TextStyle(fontSize: 12, color: p.muted)),
            const SizedBox(height: 8),
            TextField(
              key: const Key('recognition-token'),
              controller: _c,
              obscureText: !_show,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: label,
                isDense: true,
                suffixIcon: IconButton(
                  tooltip: _show ? 'Hide' : 'Show',
                  onPressed: () => setState(() => _show = !_show),
                  icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(children: [
              TextButton(
                onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                child: const Text('Get a key'),
              ),
              const Spacer(),
              FilledButton(
                key: const Key('recognition-save'),
                onPressed: () {
                  AppScope.read(context).setRecognition(_svc, _c.text);
                  FocusScope.of(context).unfocus();
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_c.text.trim().isEmpty ? 'Key removed' : 'Saved')));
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
