import AVFoundation
import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationDidFinishLaunching(_ notification: Notification) {
    // Nudge the system to (re)query the bundled EestiTtsMacOS speech provider
    // extension so the voices show up right after install/update. This is
    // the host app's job: the extension must not call it (every call triggers
    // a rescan that instantiates the extension again).
    AVSpeechSynthesisProviderVoice.updateSpeechVoices()
    // No super call: FlutterAppDelegate doesn't implement this selector at
    // runtime, so super.applicationDidFinishLaunching throws
    // "unrecognized selector" (it only exists as an optional protocol method).
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
