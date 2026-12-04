import 'package:material_ui/material_ui.dart';

import 'state/app_state.dart';
import 'ui/common.dart';
import 'ui/discover.dart';
import 'ui/library.dart';
import 'ui/lists.dart';
import 'ui/map_screen.dart';
import 'ui/now_playing.dart';
import 'ui/theme.dart';

class SkybandApp extends StatelessWidget {
  const SkybandApp({super.key, required this.state, this.showMap = true});

  final AppState state;
  final bool showMap;

  @override
  Widget build(BuildContext context) {
    openNowPlaying = showNowPlaying;
    return AppScope(
      state: state,
      child: Builder(builder: (context) {
        final app = AppScope.of(context);
        final theme = buildTheme(app.palette, app.font);
        return MaterialApp(
          title: 'skyband',
          debugShowCheckedModeBanner: false,
          theme: theme,
          home: HomeShell(showMap: showMap),
        );
      }),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.showMap = true});

  final bool showMap;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  AppState? _app;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = AppScope.read(context);
    if (!identical(app, _app)) {
      _app?.removeListener(_toast);
      _app = app..addListener(_toast);
    }
  }

  @override
  void dispose() {
    _app?.removeListener(_toast);
    super.dispose();
  }

  void _toast() {
    final m = _app?.takeMessage();
    if (m == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final screens = <Widget>[MapScreen(showMap: widget.showMap), const DiscoverScreen(), const LibraryScreen()];
    return Scaffold(
      backgroundColor: p.bg,
      body: IndexedStack(
        index: app.tab,
        children: [
          // Hidden tabs keep their state but stop animating.
          for (final (i, screen) in screens.indexed) TickerMode(enabled: i == app.tab, child: screen),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ColoredBox(color: app.tab == 0 ? p.surface : p.bg, child: PlayerBar(onOpen: () => showNowPlaying(context))),
          NavigationBar(
            selectedIndex: app.tab,
            onDestinationSelected: (i) => AppScope.read(context).setTab(i),
            height: 64,
            destinations: const [
              NavigationDestination(icon: Icon(Icons.public), label: 'Map'),
              NavigationDestination(icon: Icon(Icons.explore_outlined), selectedIcon: Icon(Icons.explore), label: 'Discover'),
              NavigationDestination(icon: Icon(Icons.favorite_border), selectedIcon: Icon(Icons.favorite), label: 'Library'),
            ],
          ),
        ],
      ),
    );
  }
}
