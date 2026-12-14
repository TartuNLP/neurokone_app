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
    registerTextChannel(engineBridge.applicationRegistrar.messenger())
  }

  // The in-app voices use the same text pipeline (nknorm) as the speech
  // extension: lib/synth/native_text.dart. Never log the text.
  private let textQueue = DispatchQueue(label: "ee.ut.cs.nlp.neurokone.text", qos: .userInitiated)
  private let textPipeline = TextPipeline()

  private func registerTextChannel(_ messenger: FlutterBinaryMessenger) {
    let pipeline = textPipeline
    // Load the lexicons now rather than on the first request.
    textQueue.async { pipeline.warmUp() }
    let channel = FlutterMethodChannel(name: "ee.ut.cs.nlp.neurokone/text", binaryMessenger: messenger)
    channel.setMethodCallHandler { [textQueue] call, result in
      guard call.method == "split" || call.method == "modelInputs" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let args = call.arguments as? [String: Any]
      let durationScale = (args?["durationScale"] as? Double) ?? 1
      guard let text = args?["text"] as? String else {
        result(FlutterError(code: "bad_args", message: "text is required", details: nil))
        return
      }
      textQueue.async {
        // nil tells Dart to use its own preprocessor instead.
        let out: [String]?
        if !pipeline.normalising {
          out = nil
        } else if call.method == "split" {
          out = pipeline.split(text)
        } else {
          out = pipeline.modelInputs(text, durationScale: durationScale)
        }
        DispatchQueue.main.async { result(out) }
      }
    }
  }
}
