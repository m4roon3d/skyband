import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// Rewind live radio: back 30 s, forward 30 s, and back to live. Shown when the station can be rewound.
class RewindBar extends StatefulWidget {
  const RewindBar({super.key});

  @override
  State<RewindBar> createState() => _RewindBarState();
}

class _RewindBarState extends State<RewindBar> {
  Timer? _tick;

  /// The memory grows and "behind live" moves while paused, so refresh once a second while it's shown.
  void _ticking(bool on) {
    if (on && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!on) {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  static String clock(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final r = app.casting ? null : app.rewind; // the TV or speaker plays live from the station itself
    _ticking(r != null);
    if (r == null) return const SizedBox(height: 6);
    final canBack = r.available - r.behind > const Duration(seconds: 3);
    return Padding(
      key: const Key('rewind-bar'),
      padding: const EdgeInsets.only(top: 10),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(
          key: const Key('rewind-back'),
          tooltip: 'Back 30 seconds',
          onPressed: canBack ? () => AppScope.read(context).rewindBy(const Duration(seconds: 30)) : null,
          icon: Icon(Icons.replay_30_rounded, color: canBack ? p.text : p.muted),
        ),
        const SizedBox(width: 6),
        r.isLive
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: p.rose.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.circle, size: 8, color: p.rose),
                  const SizedBox(width: 6),
                  Text('LIVE · ${clock(r.available)} to rewind', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.text)),
                ]),
              )
            : ActionChip(
                key: const Key('go-live'),
                avatar: Icon(Icons.fast_forward_rounded, size: 16, color: p.accent),
                label: Text('−${clock(r.behind)} · Go live'),
                onPressed: () => AppScope.read(context).goLive(),
              ),
        const SizedBox(width: 6),
        IconButton(
          key: const Key('rewind-forward'),
          tooltip: 'Forward 30 seconds',
          onPressed: r.isLive ? null : () => AppScope.read(context).forwardBy(const Duration(seconds: 30)),
          icon: Icon(Icons.forward_30_rounded, color: r.isLive ? p.muted : p.text),
        ),
      ]),
    );
  }
}
