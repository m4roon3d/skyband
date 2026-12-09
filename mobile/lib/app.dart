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
  late final PageController _pages = PageController(initialPage: AppScope.read(context).tab);
  bool _jumping = false;
  late int _shownTab = AppScope.read(context).tab;

  /// The bottom bar (or anything else) changed the tab: slide there.
  void _follow(int tab) {
    if (!_pages.hasClients || _jumping) return;
    final at = _pages.page?.round();
    if (at == tab) return;
    _jumping = true;
    _pages.animateToPage(tab, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic).whenComplete(() => _jumping = false);
  }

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
    _pages.dispose();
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
      // Swipe left and right between tabs. On the map the globe owns horizontal drags, so it leaves by the bottom bar;
      // the tab only changes once a swipe settles, so a half swipe back stays put.
      body: Builder(builder: (context) {
        // Only a real tab change moves the pages: the app redraws often, and that must not tug at a swipe in progress.
        if (app.tab != _shownTab) {
          _shownTab = app.tab;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _follow(app.tab);
          });
        }
        return NotificationListener<ScrollEndNotification>(
          onNotification: (n) {
            if (n.depth == 0 && !_jumping && _pages.hasClients) {
              final i = _pages.page?.round() ?? app.tab;
              if (i != app.tab) AppScope.read(context).setTab(i);
            }
            return false;
          },
          child: PageView(
            key: const Key('tab-pages'),
            controller: _pages,
            physics: app.tab == 0 ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
            children: [
              // Off-screen tabs keep their state but stop animating.
              for (final (i, screen) in screens.indexed) _KeepAlive(child: TickerMode(enabled: i == app.tab, child: screen)),
            ],
          ),
        );
      }),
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

/// Keeps a tab alive (scroll position, map state) while another tab is showing.
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});
  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
