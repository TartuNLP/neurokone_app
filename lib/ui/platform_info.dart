import 'dart:io' show Platform;

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/services.dart';

/// Facts about the device that the UI adapts to.
abstract final class PlatformInfo {
  static const MethodChannel _channel = MethodChannel(
    'ee.ut.cs.nlp.neurokone/device',
  );
  static Future<int?>? _androidSdk;

  /// The Android API level, or null on other platforms (or if unknown).
  static Future<int?> androidSdk() =>
      _androidSdk ??=
          Platform.isAndroid
              ? _channel
                  .invokeMethod<int>('sdkInt')
                  .then((int? v) => v, onError: (Object _) => null)
              : Future<int?>.value(null);

  /// The display name of the Android speech engine in [package], or null.
  static Future<String?> engineLabel(String package) =>
      _call<String>('engineLabel', {'package': package});

  /// The voice chosen in the Neurokõne engine's own settings (Android).
  static Future<String?> engineVoice() => _call<String>('engineVoice');

  /// Makes [voice] the Neurokõne engine's voice (Android).
  static Future<void> setEngineVoice(String voice) =>
      _call<void>('setEngineVoice', {'voice': voice});

  /// The package of the default speech engine (Android), or null.
  static Future<String?> defaultEngine() => _call<String>('defaultEngine');

  /// Whether TalkBack or Select to Speak is on (Android).
  static Future<bool> screenReaderOn() async =>
      await _call<bool>('screenReaderOn') ?? false;

  /// Opens Android's text-to-speech settings.
  static Future<void> openTtsSettings() =>
      const AndroidIntent(action: 'com.android.settings.TTS_SETTINGS').launch();

  /// Opens Android's accessibility settings.
  static Future<void> openAccessibilitySettings() =>
      const AndroidIntent(
        action: 'android.settings.ACCESSIBILITY_SETTINGS',
      ).launch();

  static Future<T?> _call<T>(String method, [Object? args]) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Android 13 (API 33) and later confirm clipboard copies themselves.
  static Future<bool> systemConfirmsCopy() async =>
      ((await androidSdk()) ?? 0) >= 33;
}
