import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/station_probe.dart';
import 'common.dart';

/// Add a station: paste a stream link (or a .pls/.m3u playlist), skyband checks it, fills in what the
/// stream says about itself, and saves it, pinned to the place on the map.
Future<void> showAddStation(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const AddStationSheet(),
    );

class AddStationSheet extends StatefulWidget {
  const AddStationSheet({super.key});

  @override
  State<AddStationSheet> createState() => _AddStationSheetState();
}

class _AddStationSheetState extends State<AddStationSheet> {
  final _link = TextEditingController();
  final _name = TextEditingController();
  final _genre = TextEditingController();
  ProbedStream? _found;
  String? _error;
  bool _checking = false;
  bool _pinHere = true;

  @override
  void dispose() {
    _link.dispose();
    _name.dispose();
    _genre.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text case final t? when t.trim().isNotEmpty) {
      _link.text = t.trim();
      await _check();
    }
  }

  Future<void> _check() async {
    final app = AppScope.read(context);
    setState(() {
      _checking = true;
      _error = null;
      _found = null;
    });
    try {
      final f = await app.probeStation(_link.text);
      if (!mounted) return;
      setState(() {
        _found = f;
        if (_name.text.trim().isEmpty) _name.text = f.name;
        if (_genre.text.trim().isEmpty) _genre.text = f.genre;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final f = _found;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Add a station', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.text)),
          const SizedBox(height: 4),
          Text('Paste a stream link from a station’s website. Playlist links (.pls, .m3u) work too.', style: TextStyle(fontSize: 13, color: p.muted)),
          const SizedBox(height: 14),
          TextField(
            key: const Key('add-station-link'),
            controller: _link,
            keyboardType: TextInputType.url,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _check(),
            decoration: InputDecoration(
              labelText: 'Stream link',
              hintText: 'https://…',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(tooltip: 'Paste', onPressed: _paste, icon: const Icon(Icons.content_paste_rounded)),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            key: const Key('add-station-check'),
            onPressed: _checking ? null : _check,
            icon: _checking ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.wifi_tethering, size: 18),
            label: Text(_checking ? 'Checking…' : 'Check link'),
          ),
          if (_error != null)
            Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: p.rose, fontSize: 13))),
          if (f != null) ...[
            const SizedBox(height: 14),
            Row(children: [
              Icon(Icons.check_circle, color: p.accent2, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  ['Stream found', if (f.codec.isNotEmpty) f.codec, if (f.bitrate > 0) '${f.bitrate}k'].join(' · '),
                  style: TextStyle(fontWeight: FontWeight.w700, color: p.text),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            TextField(key: const Key('add-station-name'), controller: _name, decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: _genre, decoration: const InputDecoration(labelText: 'Genre (optional)', border: OutlineInputBorder())),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _pinHere,
              onChanged: (v) => setState(() => _pinHere = v),
              title: Text('Pin to ${app.place.subtitle.isEmpty ? 'the map’s place' : app.place.subtitle}', style: TextStyle(color: p.text)),
              subtitle: Text('Shows it on the map there. Pick a place on the map first to pin it somewhere else.', style: TextStyle(fontSize: 12, color: p.muted)),
            ),
            const SizedBox(height: 6),
            FilledButton.icon(
              key: const Key('add-station-save'),
              onPressed: () {
                final a = AppScope.read(context);
                final st = a.addCustomStation(f, name: _name.text, genre: _genre.text, pinHere: _pinHere);
                Navigator.of(context).pop();
                a.playFrom([st], st);
              },
              icon: const Icon(Icons.favorite, size: 18),
              label: const Text('Save and play'),
            ),
          ],
        ]),
      ),
    );
  }
}
