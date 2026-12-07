import 'dart:async';

import 'package:flutter/services.dart';

/// What the home-screen widget shows. Colours are ARGB ints from the active theme.
class WidgetSnapshot {
  const WidgetSnapshot({
    required this.title,
    required this.subtitle,
    required this.status,
    required this.favorite,
    required this.hasStation,
    required this.opacity,
    required this.glow,
    required this.colors,
    this.initials = '♪',
    this.artPath,
  });

  final String title;
  final String subtitle;

  /// idle | loading | playing | paused
  final String status;
  final bool favorite;
  final bool hasStation;

  /// Background opacity, 0 (fully clear) to 100 (solid).
  final int opacity;
  final bool glow;

  /// bg, text, muted, accent, accent2, onAccent, gold.
  final Map<String, int> colors;
  final String initials;
  final String? artPath;

  Map<String, Object?> toMap() => {
        'title': title,
        'subtitle': subtitle,
        'status': status,
        'favorite': favorite,
        'hasStation': hasStation,
        'opacity': opacity,
        'glow': glow,
        'art': artPath,
        'initials': initials,
        ...colors,
      };

  /// Used to skip identical updates: AppState notifies often (tour countdown, stats).
  String get key => toMap().entries.map((e) => '${e.key}=${e.value}').join('|');
}

/// Native Android pieces skyband talks to: the home-screen widget and the system file picker.
abstract class DeviceBridge {
  /// Commands from the widget (and from a widget tap that opened the app): toggle, play, next, previous, favorite.
  Stream<String> get commands;

  Future<void> updateWidget(WidgetSnapshot s);

  /// Asks the launcher to add the widget. False when the launcher can't (then the user adds it by hand).
  Future<bool> requestPinWidget();

  /// Whether at least one skyband widget is on the home screen.
  Future<bool> hasWidget();

  /// Whether skyband may post notifications. The playback notification is what Android shows on the lock screen.
  Future<bool> notificationsEnabled();

  /// Asks for notification permission (Android 13+). True when notifications are on afterwards.
  Future<bool> requestNotifications();

  /// What Android reports about the player notification, service and restrictions (label → value).
  Future<Map<String, String>> diagnose();

  /// Opens Shazam (or its store page): 'opened', 'store' or 'failed'.
  Future<String> openShazam();

  /// Opens skyband's notification settings, for when the permission was refused before.
  Future<void> openNotificationSettings();

  /// Opens the system "Save to…" picker. True when the file was written.
  Future<bool> saveFile(String name, Uint8List bytes);

  /// Opens the system file picker. Null when cancelled.
  Future<Uint8List?> openFile();
}

class MethodChannelDeviceBridge implements DeviceBridge {
  MethodChannelDeviceBridge() {
    _widget.setMethodCallHandler((call) async {
      if (call.method == 'action' && call.arguments is String) _commands.add(call.arguments as String);
      return null;
    });
    // A widget tap that had to open the app first ("play" while skyband was closed).
    unawaited(_widget.invokeMethod<String>('takeLaunchAction').then((a) {
      if (a != null && a.isNotEmpty) _commands.add(a);
    }).catchError((Object _) {}));
  }

  static const _widget = MethodChannel('skyband/widget');
  static const _files = MethodChannel('skyband/files');
  final _commands = StreamController<String>.broadcast();

  @override
  Stream<String> get commands => _commands.stream;

  @override
  Future<void> updateWidget(WidgetSnapshot s) async {
    try {
      await _widget.invokeMethod<void>('update', s.toMap());
    } catch (_) {/* no widget support on this platform */}
  }

  @override
  Future<bool> requestPinWidget() async {
    try {
      return await _widget.invokeMethod<bool>('pin') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> hasWidget() async {
    try {
      return await _widget.invokeMethod<bool>('hasWidget') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> notificationsEnabled() async {
    try {
      return await _widget.invokeMethod<bool>('notificationsEnabled') ?? true;
    } catch (_) {
      return true;
    }
  }

  @override
  Future<bool> requestNotifications() async {
    try {
      return await _widget.invokeMethod<bool>('requestNotifications') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Map<String, String>> diagnose() async {
    try {
      final m = await _widget.invokeMapMethod<String, Object?>('diagnose') ?? const {};
      return {for (final e in m.entries) e.key: '${e.value}'};
    } catch (e) {
      return {'Error': '$e'};
    }
  }

  @override
  Future<String> openShazam() async {
    try {
      return await _widget.invokeMethod<String>('openShazam') ?? 'failed';
    } catch (_) {
      return 'failed';
    }
  }

  @override
  Future<void> openNotificationSettings() async {
    try {
      await _widget.invokeMethod<bool>('openNotificationSettings');
    } catch (_) {}
  }

  @override
  Future<bool> saveFile(String name, Uint8List bytes) async =>
      await _files.invokeMethod<bool>('save', {'name': name, 'bytes': bytes}) ?? false;

  @override
  Future<Uint8List?> openFile() => _files.invokeMethod<Uint8List>('open');
}
