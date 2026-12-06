import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// Settings › Lock screen: whether Android lets skyband's player show there, and a fix when it doesn't.
class LockScreenStatus extends StatefulWidget {
  const LockScreenStatus({super.key});

  @override
  State<LockScreenStatus> createState() => _LockScreenStatusState();
}

class _LockScreenStatusState extends State<LockScreenStatus> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.read(context).refreshLockScreenControls();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from the system notification page: show the new state.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) AppScope.read(context).refreshLockScreenControls();
  }

  Future<void> _check(BuildContext context) async {
    final report = await AppScope.read(context).lockScreenReport();
    if (!context.mounted) return;
    final text = report.entries.map((e) => '${e.key}: ${e.value}').join('\n');
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Lock screen check'),
        content: SingleChildScrollView(
          child: SelectableText(text, key: const Key('lock-report'), style: const TextStyle(fontSize: 12.5, height: 1.4)),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: 'skyband lock screen check\n$text'));
              Navigator.pop(c);
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied. Paste it to Claude.')));
            },
            child: const Text('Copy'),
          ),
          FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Close')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final on = app.lockScreenControls;
    final off = on == false;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: off ? p.accent.withValues(alpha: 0.12) : p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: off ? p.accent : p.line)),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(off ? Icons.lock_outline : Icons.lock_open_rounded, color: off ? p.accent : p.accent2),
              const SizedBox(width: 12),
              Expanded(
                child: Text('Lock screen controls', style: TextStyle(fontWeight: FontWeight.w600, color: p.text)),
              ),
              Text(
                on == null ? '' : (on ? 'On' : 'Off'),
                key: const Key('lock-status'),
                style: TextStyle(fontWeight: FontWeight.w800, color: off ? p.accent : p.accent2),
              ),
            ]),
            const SizedBox(height: 6),
            Text(
              off
                  ? 'Android is hiding skyband’s notifications, and the lock-screen player comes from them. Turn them on to get play, skip and save on your lock screen.'
                  : 'Play a station, then lock your phone. Still nothing? Your phone’s own lock-screen settings may hide media or notifications.',
              style: TextStyle(fontSize: 12.5, height: 1.35, color: p.muted),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('lock-check'),
                style: TextButton.styleFrom(foregroundColor: p.accent, padding: EdgeInsets.zero),
                onPressed: () => _check(context),
                icon: const Icon(Icons.troubleshoot, size: 18),
                label: const Text('Check (while a station plays)'),
              ),
            ),
            if (off) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const Key('lock-fix'),
                style: FilledButton.styleFrom(backgroundColor: p.accent, foregroundColor: p.onAccent),
                onPressed: () => AppScope.read(context).fixLockScreenControls(),
                icon: const Icon(Icons.notifications_active_outlined),
                label: const Text('Turn on'),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
