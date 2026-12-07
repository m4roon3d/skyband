import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'common.dart';

/// Settings › Song recognition: the AudD API token behind "What's this song?".
class RecognitionSettings extends StatefulWidget {
  const RecognitionSettings({super.key});

  @override
  State<RecognitionSettings> createState() => _RecognitionSettingsState();
}

class _RecognitionSettingsState extends State<RecognitionSettings> {
  late final TextEditingController _c;
  bool _show = false;

  @override
  void initState() {
    super.initState();
    _c = TextEditingController(text: AppScope.read(context).recognitionToken);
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
    final own = app.recognitionToken.isNotEmpty;
    final on = app.recognizer != null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: p.line)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.manage_search_rounded, color: on ? p.accent2 : p.muted),
              const SizedBox(width: 12),
              Expanded(child: Text('What’s this song?', style: TextStyle(fontWeight: FontWeight.w600, color: p.text))),
              Text(
                on ? (own ? 'On' : 'On (built in)') : 'Off',
                key: const Key('recognition-status'),
                style: TextStyle(fontWeight: FontWeight.w800, color: on ? p.accent2 : p.muted),
              ),
            ]),
            const SizedBox(height: 6),
            Text(
              'Many stations name their songs in the stream, and skyband shows those for free. For the rest, '
              '“What’s this song?” sends about 10 seconds of the stream (not your microphone) to AudD. '
              'It needs your own AudD API token.',
              style: TextStyle(fontSize: 12.5, height: 1.35, color: p.muted),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('recognition-token'),
              controller: _c,
              obscureText: !_show,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'AudD API token',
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
                onPressed: () => launchUrl(Uri.parse('https://dashboard.audd.io/'), mode: LaunchMode.externalApplication),
                child: const Text('Get a token'),
              ),
              const Spacer(),
              if (own)
                TextButton(
                  onPressed: () {
                    _c.clear();
                    AppScope.read(context).setRecognitionToken('');
                  },
                  child: const Text('Remove'),
                ),
              FilledButton(
                key: const Key('recognition-save'),
                onPressed: () {
                  AppScope.read(context).setRecognitionToken(_c.text);
                  FocusScope.of(context).unfocus();
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_c.text.trim().isEmpty ? 'Token removed' : 'Saved')));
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
