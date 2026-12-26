import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class SensitiveClipboard {
  static const channel = MethodChannel('me.tbtparent.lockora/security');
  static const lifetime = Duration(seconds: 30);
  static Timer? _timer;
  static String? _fallbackText;

  static bool get _native =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows);

  static Future<void> copy(String text) async {
    if (_native) {
      await channel.invokeMethod<void>('copySensitive', text);
    } else {
      await Clipboard.setData(ClipboardData(text: text));
      _fallbackText = text;
    }
    _timer?.cancel();
    _timer = Timer(lifetime, clear);
  }

  static Future<void> clear() async {
    if (_timer == null) return;
    _timer!.cancel();
    _timer = null;
    final text = _fallbackText;
    _fallbackText = null;
    try {
      if (_native) {
        await channel.invokeMethod<void>('clearSensitive');
      } else if (text != null &&
          (await Clipboard.getData(Clipboard.kTextPlain))?.text == text &&
          _timer == null) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } on PlatformException {
      // Clipboard access can be denied while the screen is locked.
    }
  }
}
