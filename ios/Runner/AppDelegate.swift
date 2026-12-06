import os
import UIKit
import Flutter
import AVFoundation

@UIApplicationMain
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplicationLaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    // Ask the system to (re)scan the bundled EestiTtsiOS speech provider so
    // the voices show up right after install/update. This is the host app's
    // job: the extension itself must not call it (every call triggers a
    // rescan that instantiates the extension again).
    AVSpeechSynthesisProviderVoice.updateSpeechVoices()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
