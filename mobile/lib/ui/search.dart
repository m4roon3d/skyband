import 'package:material_ui/material_ui.dart';

import '../data/catalogue.dart';
import '../state/app_state.dart';
import 'common.dart';
import 'lists.dart';

Future<void> openSearch(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SearchScreen()));

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  bool _placeBusy = false;
  bool _placeMissed = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit(String q) async {
    final app = AppScope.read(context);
    if (AppState.isAirShortcut(q)) {
      final nav = Navigator.of(context);
      nav.pop();
      await openAir(nav.context);
      return;
    }
    setState(() => _placeMissed = false);
    await app.search(q);
  }

  Future<void> _goPlace() async {
    final app = AppScope.read(context);
    final nav = Navigator.of(context);
    setState(() => _placeBusy = true);
    final ok = await app.goToPlace(_ctrl.text);
    if (!mounted) return;
    setState(() {
      _placeBusy = false;
      _placeMissed = !ok;
    });
    if (ok) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final q = _ctrl.text.trim();
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.bg,
        foregroundColor: p.text,
        titleSpacing: 0,
        title: TextField(
          key: const Key('search-field'),
          controller: _ctrl,
          autofocus: true,
          textInputAction: TextInputAction.search,
          style: TextStyle(fontSize: 16, color: p.text),
          decoration: InputDecoration(hintText: 'City, station or genre (try "AIR")', hintStyle: TextStyle(color: p.muted), border: InputBorder.none),
          onChanged: (_) => setState(() {}),
          onSubmitted: _submit,
        ),
        actions: [
          if (q.isNotEmpty)
            IconButton(
              tooltip: 'Clear',
              icon: const Icon(Icons.close),
              onPressed: () {
                _ctrl.clear();
                AppScope.read(context).search('');
                setState(() {});
              },
            ),
        ],
      ),
      body: Column(
        children: [
          if (q.length >= 3 && !AppState.isAirShortcut(q))
            ListTile(
              leading: _placeBusy
                  ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: p.accent))
                  : Icon(Icons.travel_explore, color: p.accent),
              title: Text('Fly to "$q"', style: TextStyle(color: p.text)),
              subtitle: Text(_placeMissed ? 'Couldn’t find that place' : 'Tune to stations around that place',
                  style: TextStyle(color: _placeMissed ? p.rose : p.muted, fontSize: 12)),
              onTap: _placeBusy ? null : _goPlace,
            ),
          if (q.isNotEmpty && AppState.isAirShortcut(q))
            ListTile(
              leading: Icon(Icons.radio, color: p.accent),
              title: Text('Open All India Radio', style: TextStyle(color: p.text)),
              onTap: () => _submit(q),
            ),
          if (app.searchQuery.isEmpty || q.isEmpty)
            Expanded(
              child: ListView(padding: const EdgeInsets.all(16), children: [
                Text('Moods', style: TextStyle(color: p.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                MoodGrid(onPicked: () => Navigator.of(context).pop()),
                const SizedBox(height: 18),
                Text('Genres', style: TextStyle(color: p.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final g in knownGenres)
                    ActionChip(
                      label: Text(g),
                      onPressed: () {
                        _ctrl.text = g;
                        _submit(g);
                      },
                    ),
                ]),
              ]),
            )
          else
            Expanded(
              child: StationListView(
                stations: app.searchResults,
                status: app.searchStatus,
                onRetry: () => _submit(app.searchQuery),
                loadingText: 'Searching worldwide…',
                emptyText: 'No stations named "${app.searchQuery}".',
              ),
            ),
        ],
      ),
    );
  }
}
