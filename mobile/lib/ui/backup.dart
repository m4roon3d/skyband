import 'package:material_ui/material_ui.dart';

import '../services/backup.dart';
import '../state/app_state.dart';
import 'common.dart';

Future<void> openBackup(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BackupScreen()));

String _date(DateTime d) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${m[d.month - 1]} ${d.year}, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// Encrypted backup: save everything to a file only your passphrase opens, and restore it on any phone.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key, this.codec = const BackupCodec()});

  final BackupCodec codec;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  String? _busy;

  Future<void> _run(String label, Future<void> Function() job) async {
    setState(() => _busy = label);
    try {
      await job();
    } on BackupException catch (e) {
      _say(e.message);
    } catch (e) {
      _say('Something went wrong: $e');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _say(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _backup() async {
    final app = AppScope.read(context);
    final device = app.device;
    final pass = await askPassphrase(context, confirm: true);
    if (pass == null || !mounted) return;
    await _run('Encrypting…', () async {
      final bytes = await widget.codec.encrypt(app.buildBackup(), pass);
      if (device == null) throw const BackupException('Saving files isn’t available on this device');
      final n = app.now();
      final name = 'skyband-backup-${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}.skyband';
      if (await device.saveFile(name, bytes)) {
        app.markBackedUp();
        _say('Encrypted backup saved');
      }
    });
  }

  Future<void> _restore() async {
    final app = AppScope.read(context);
    final device = app.device;
    if (device == null) {
      _say('Opening files isn’t available on this device');
      return;
    }
    final bytes = await device.openFile();
    if (bytes == null || !mounted) return;
    final pass = await askPassphrase(context, confirm: false);
    if (pass == null || !mounted) return;
    Map<String, Object?>? data;
    await _run('Decrypting…', () async {
      data = await widget.codec.decrypt(bytes, pass);
    });
    final backup = data;
    if (backup == null || !mounted) return;
    final BackupPreview preview;
    try {
      preview = app.previewBackup(backup);
    } catch (_) {
      _say('That file isn’t a skyband backup');
      return;
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Restore this backup?'),
        content: Text([
          if (preview.created != null) 'Made ${_date(preview.created!)}.',
          '${preview.saved} saved stations and ${preview.stamps} passport stamps will be added to yours.',
          'Theme, font, map and widget settings will be replaced.',
        ].join('\n\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(key: const Key('confirm-restore'), onPressed: () => Navigator.pop(c, true), child: const Text('Restore')),
        ],
      ),
    );
    if (go != true || !mounted) return;
    await _run('Restoring…', () async {
      final r = await app.restoreBackup(backup);
      _say('Restored: ${r.savedAdded} new saved stations, ${r.stampsAdded} new stamps, ${r.settings} settings');
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final last = app.lastBackup;
    Widget item(IconData i, String t, String sub) => ListTile(
          dense: true,
          leading: Icon(i, color: p.accent2, size: 22),
          title: Text(t, style: TextStyle(fontWeight: FontWeight.w600, color: p.text)),
          subtitle: Text(sub, style: TextStyle(fontSize: 12, color: p.muted)),
        );
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Text('Encrypted backup', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
        backgroundColor: p.bg,
        foregroundColor: p.text,
      ),
      body: AbsorbPointer(
        absorbing: _busy != null,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: LinearGradient(
                colors: [p.accent.withValues(alpha: 0.22), p.accent2.withValues(alpha: 0.14)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(color: p.line),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(radius: 22, backgroundColor: p.accent, child: Icon(Icons.lock_rounded, color: p.onAccent)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Only your passphrase opens it', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.text)),
                  const SizedBox(height: 4),
                  Text(
                    'The file is locked with AES-256 on this phone before it’s saved. Keep it in Drive, Files or email; '
                    'without the passphrase it’s unreadable, and a forgotten passphrase can’t be recovered.',
                    style: TextStyle(fontSize: 12.5, height: 1.35, color: p.muted),
                  ),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          Text('WHAT’S INCLUDED', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.muted)),
          item(Icons.favorite, 'Saved stations', '${app.favorites.length} saved'),
          item(Icons.public, 'World Passport and log', '${app.passport.length} stamps · ${app.recent.length} in your log'),
          item(Icons.insights, 'Listening stats', '${AppState.formatListen(app.statsTotal)} listened'),
          item(Icons.palette_outlined, 'Settings', 'Theme, font, map view, widget style, auto-skip, last place'),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('backup-create'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: p.accent, foregroundColor: p.onAccent),
            onPressed: _busy == null ? _backup : null,
            icon: const Icon(Icons.enhanced_encryption),
            label: const Text('Create encrypted backup'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('backup-restore'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), foregroundColor: p.text, side: BorderSide(color: p.lineStrong)),
            onPressed: _busy == null ? _restore : null,
            icon: const Icon(Icons.settings_backup_restore),
            label: const Text('Restore from a backup'),
          ),
          const SizedBox(height: 14),
          if (_busy != null)
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: p.accent)),
              const SizedBox(width: 10),
              Text(_busy!, style: TextStyle(color: p.muted)),
            ])
          else
            Text(
              last == null ? 'No backup made from this phone yet' : 'Last backup: ${_date(last)}',
              key: const Key('backup-last'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.muted),
            ),
          const SizedBox(height: 6),
          Text(
            'Restoring adds saved stations and stamps to what’s already here. Nothing is deleted.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: p.muted),
          ),
        ]),
      ),
    );
  }
}

/// Passphrase prompt. With [confirm], it's typed twice and must be at least 8 characters.
Future<String?> askPassphrase(BuildContext context, {required bool confirm}) => showDialog<String>(
      context: context,
      builder: (_) => _PassphraseDialog(confirm: confirm),
    );

class _PassphraseDialog extends StatefulWidget {
  const _PassphraseDialog({required this.confirm});
  final bool confirm;

  @override
  State<_PassphraseDialog> createState() => _PassphraseDialogState();
}

class _PassphraseDialogState extends State<_PassphraseDialog> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  void _submit() {
    final a = _a.text;
    if (widget.confirm) {
      if (a.length < BackupCodec.minPassphrase) {
        setState(() => _error = 'Use at least ${BackupCodec.minPassphrase} characters');
        return;
      }
      if (a != _b.text) {
        setState(() => _error = 'The two passphrases don’t match');
        return;
      }
    } else if (a.isEmpty) {
      return;
    }
    Navigator.pop(context, a);
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          suffixIcon: IconButton(
            tooltip: _show ? 'Hide' : 'Show',
            onPressed: () => setState(() => _show = !_show),
            icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
          ),
        );
    return AlertDialog(
      title: Text(widget.confirm ? 'Choose a passphrase' : 'Enter the passphrase'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          key: const Key('pass-1'),
          controller: _a,
          obscureText: !_show,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: deco('Passphrase'),
          onSubmitted: widget.confirm ? null : (_) => _submit(),
        ),
        if (widget.confirm) ...[
          const SizedBox(height: 8),
          TextField(
            key: const Key('pass-2'),
            controller: _b,
            obscureText: !_show,
            autocorrect: false,
            enableSuggestions: false,
            decoration: deco('Type it again'),
            onSubmitted: (_) => _submit(),
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_error!, key: const Key('pass-error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        if (widget.confirm)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text('Write it down: skyband can’t recover a forgotten passphrase.', style: TextStyle(fontSize: 12)),
          ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(key: const Key('pass-ok'), onPressed: _submit, child: Text(widget.confirm ? 'Encrypt' : 'Unlock')),
      ],
    );
  }
}
