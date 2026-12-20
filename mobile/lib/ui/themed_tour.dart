import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// "Take me on a Silk Road tour": the AI plans a route of cities, World Tour plays it with a note at each stop.
Future<void> showThemedTour(BuildContext context) async {
  final app = AppScope.read(context);
  final ctl = TextEditingController();
  const ideas = ['Silk Road', 'Monsoon coast', 'Jazz cities', 'Island hopping', 'Desert nights', 'Bollywood to Lollywood', 'Fado and flamenco', 'Arctic circle'];
  final theme = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) => Padding(
      padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(c).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Themed tour', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text('Name a theme and the AI plans a World Tour of 6–8 cities, with a note at each stop.', style: TextStyle(fontSize: 13, color: app.palette.muted)),
        const SizedBox(height: 12),
        TextField(
          key: const Key('themed-tour-input'),
          controller: ctl,
          autofocus: true,
          textInputAction: TextInputAction.go,
          onSubmitted: (v) => Navigator.pop(c, v),
          decoration: const InputDecoration(hintText: 'e.g. the Silk Road', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final i in ideas) ActionChip(label: Text(i), onPressed: () => Navigator.pop(c, i))]),
        const SizedBox(height: 12),
        FilledButton(key: const Key('themed-tour-go'), onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Plan the tour')),
      ]),
    ),
  );
  ctl.dispose();
  if (theme == null || theme.trim().isEmpty) return;
  await app.startThemedTour(theme);
}
