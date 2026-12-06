import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // Watson has no window most of the time: it waits for its hotkey.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  // Opened again while it runs, from Finder or Launchpad: show the bar,
  // or it looks as if nothing happened.
  override func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows flag: Bool
  ) -> Bool {
    (mainFlutterWindow as? MainFlutterWindow)?.reopen()
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
