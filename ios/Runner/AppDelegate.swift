import os
import UIKit
import Flutter
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Ask the system to (re)scan the bundled EestiTtsiOS speech provider so
    // the voices show up right after install/update. This is the host app's
    // job: the extension itself must not call it (every call triggers a
    // rescan that instantiates the extension again).
    AVSpeechSynthesisProviderVoice.updateSpeechVoices()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // UIScene lifecycle: FlutterSceneDelegate (Info.plist) creates the engine
  // after launch, so plugins register here, not in didFinishLaunching.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
