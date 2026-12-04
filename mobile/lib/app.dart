import 'package:material_ui/material_ui.dart';

import 'state/app_state.dart';
import 'ui/common.dart';
import 'ui/explore.dart';
import 'ui/lists.dart';
import 'ui/player.dart';
import 'ui/theme.dart';

class SkybandApp extends StatelessWidget {
  const SkybandApp({super.key, required this.state, this.showMap = true});

  final AppState state;
  final bool showMap;

  @override
  Widget build(BuildContext context) => AppScope(
        state: state,
        child: MaterialApp(
          title: 'skyband',
          debugShowCheckedModeBanner: false,
          theme: skyTheme(),
          darkTheme: skyTheme(),
          themeMode: ThemeMode.dark,
          home: HomeShell(showMap: showMap),
        ),
      );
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
    return Scaffold(
      body: IndexedStack(
        index: app.tab,
        children: [
          // Hidden tabs keep their state but stop animating (no spinners burning battery off-screen).
          for (final (i, screen) in [
            ExploreScreen(showMap: widget.showMap),
            const FeaturedScreen(),
            const AirScreen(),
            const LibraryScreen(),
          ].indexed)
            TickerMode(enabled: i == app.tab, child: screen),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayer(),
          NavigationBar(
            selectedIndex: app.tab,
            onDestinationSelected: (i) => AppScope.read(context).setTab(i),
            height: 64,
            destinations: const [
              NavigationDestination(icon: Icon(Icons.public), label: 'Explore'),
              NavigationDestination(icon: Icon(Icons.star_border), selectedIcon: Icon(Icons.star), label: 'Featured'),
              NavigationDestination(icon: Icon(Icons.radio_outlined), selectedIcon: Icon(Icons.radio), label: 'AIR'),
              NavigationDestination(icon: Icon(Icons.favorite_border), selectedIcon: Icon(Icons.favorite), label: 'Library'),
            ],
          ),
        ],
      ),
    );
  }
}
