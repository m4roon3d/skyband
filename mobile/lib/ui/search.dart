import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import 'common.dart';
import 'theme.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  bool _placeBusy = false;
  bool _placeMissed = false;

  static const moods = ['jazz', 'lofi', 'classical', 'news', 'ambient', 'bollywood', 'kannada', 'rock', 'electronic', 'chill'];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit(String q) async {
    final app = AppScope.read(context);
    if (AppState.isAirShortcut(q)) {
      app.setTab(2);
      Navigator.of(context).pop();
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
    if (ok) {
      app.setTab(0);
      nav.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final q = _ctrl.text.trim();
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          key: const Key('search-field'),
          controller: _ctrl,
          autofocus: true,
          textInputAction: TextInputAction.search,
          style: const TextStyle(fontSize: 16),
          decoration: const InputDecoration(hintText: 'City, station or genre (try "AIR")', border: InputBorder.none),
          onChanged: (_) => setState(() {}),
          onSubmitted: _submit,
        ),
        actions: [
          if (q.isNotEmpty)
            IconButton(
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
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Sky.orange))
                  : const Icon(Icons.travel_explore, color: Sky.orange),
              title: Text('Fly to "$q"'),
              subtitle: Text(_placeMissed ? 'Couldn’t find that place' : 'Tune to stations around that place',
                  style: TextStyle(color: _placeMissed ? Sky.rose : Sky.muted, fontSize: 12)),
              onTap: _placeBusy ? null : _goPlace,
            ),
          if (q.isNotEmpty && AppState.isAirShortcut(q))
            ListTile(
              leading: const Icon(Icons.radio, color: Sky.orange),
              title: const Text('Open All India Radio'),
              onTap: () => _submit(q),
            ),
          if (app.searchQuery.isEmpty || q.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in moods)
                    ActionChip(
                      label: Text(m),
                      onPressed: () {
                        _ctrl.text = m;
                        _submit(m);
                      },
                    ),
                ],
              ),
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
