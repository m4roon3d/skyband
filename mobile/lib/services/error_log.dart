/// The last few uncaught errors, for Settings › Lock screen › Check.
///
/// audio_service reports a failed foreground start (no notification, no lock-screen controls, and on
/// Android 17 muted audio when idle) only as an uncaught PlatformException, so it's kept here to be seen.
class ErrorLog {
  ErrorLog._();

  static final _entries = <String>[];

  static List<String> get entries => List.unmodifiable(_entries);

  static void add(Object error) {
    final t = DateTime.now();
    final hh = t.hour.toString().padLeft(2, '0'), mm = t.minute.toString().padLeft(2, '0'), ss = t.second.toString().padLeft(2, '0');
    var text = '$error'.replaceAll('\n', ' ');
    if (text.length > 400) text = '${text.substring(0, 400)}…';
    _entries.add('$hh:$mm:$ss $text');
    if (_entries.length > 8) _entries.removeAt(0);
  }
}
