import AVFoundation
import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationDidFinishLaunching(_ notification: Notification) {
    // Nudge the system to (re)query the bundled EestiTtsMacOS speech provider
    // extension — its own updateSpeechVoices() only runs once the extension
    // has been loaded at least once.
    AVSpeechSynthesisProviderVoice.updateSpeechVoices()
    super.applicationDidFinishLaunching(notification)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
