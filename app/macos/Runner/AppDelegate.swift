import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // Watson has no window most of the time: it waits for its hotkey.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
