import Carbon.HIToolbox
import Cocoa
import FlutterMacOS
import QuartzCore
import ServiceManagement

/// The bar: one borderless window that the hotkey shows over whatever
/// is in front, and that hides when it is left. It answers the
/// `watson/window` channel, as `windows/runner/flutter_window.cpp`
/// does on Windows.
class MainFlutterWindow: NSWindow, NSWindowDelegate {
  private static let barSize = NSSize(width: 720, height: 468)

  private var channel: FlutterMethodChannel!
  private var hotKey: EventHotKeyRef?
  private var hotKeyHandler: EventHandlerRef?
  private var statusItem: NSStatusItem?

  /// The app that was in front when the bar came up, to hand back to.
  private var cameFrom: NSRunningApplication?

  /// Set while a panel of ours is up, or the bar is going away, when
  /// losing the keyboard is not the user leaving.
  private var leavingOnPurpose = false

  private var pasteboardTimer: Timer?
  private var pasteboardCount = NSPasteboard.general.changeCount
  private var wantText = false
  private var wantImages = false
  private var wantFiles = false

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }

  override func awakeFromNib() {
    let controller = FlutterViewController()
    controller.backgroundColor = .clear
    contentViewController = controller
    RegisterGeneratedPlugins(registry: controller)

    styleMask = [.borderless]
    setContentSize(MainFlutterWindow.barSize)
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    level = .floating
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    isReleasedWhenClosed = false
    delegate = self
    if let view = contentView {
      view.wantsLayer = true
      view.layer?.cornerRadius = 10
      view.layer?.masksToBounds = true
      view.layer?.borderWidth = 1
    }

    channel = FlutterMethodChannel(
      name: "watson/window", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result) ?? result(FlutterMethodNotImplemented)
    }
    addStatusItem()

    super.awakeFromNib()
  }

  // MARK: Showing and hiding

  private func show() {
    let start = CACurrentMediaTime()
    let front = NSWorkspace.shared.frontmostApplication
    if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
      cameFrom = front
    }
    // In the upper middle of the screen the pointer is on.
    let mouse = NSEvent.mouseLocation
    let screen =
      NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
    if let area = screen?.visibleFrame {
      setFrameOrigin(
        NSPoint(
          x: area.midX - frame.width / 2,
          y: area.midY - frame.height / 2 + area.height * 0.08))
    }
    NSApp.activate(ignoringOtherApps: true)
    makeKeyAndOrderFront(nil)
    channel.invokeMethod(
      "shown",
      arguments: [
        "nativeMs": (CACurrentMediaTime() - start) * 1000,
        "foreground": isKeyWindow,
      ])
  }

  private func hideBar() {
    leavingOnPurpose = true
    orderOut(nil)
    leavingOnPurpose = false
    cameFrom?.activate(options: [])
  }

  func windowDidResignKey(_ notification: Notification) {
    if isVisible && !leavingOnPurpose {
      channel.invokeMethod("blur", arguments: nil)
    }
  }

  // MARK: The hotkey

  fileprivate func hotKeyPressed() {
    if isVisible && isKeyWindow {
      channel.invokeMethod("hotkey", arguments: nil)
    } else {
      show()
    }
  }

  /// Takes [key] with [modifiers], Carbon's own numbers for them, in
  /// place of whatever was held; or nothing, when [held] is false.
  private func setHotKey(modifiers: UInt32, key: UInt32, held: Bool) -> Bool {
    if let old = hotKey {
      UnregisterEventHotKey(old)
      hotKey = nil
    }
    if !held { return true }
    if hotKeyHandler == nil {
      var kind = EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      InstallEventHandler(
        GetApplicationEventTarget(),
        { _, _, context in
          if let context = context {
            Unmanaged<MainFlutterWindow>.fromOpaque(context).takeUnretainedValue()
              .hotKeyPressed()
          }
          return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &hotKeyHandler)
    }
    // "WTSN".
    let name = EventHotKeyID(signature: OSType(0x5754_534E), id: 1)
    var taken: EventHotKeyRef?
    let status = RegisterEventHotKey(
      key, modifiers, name, GetApplicationEventTarget(), 0, &taken)
    if status != noErr { return false }
    hotKey = taken
    return true
  }

  // MARK: The icon in the menu bar

  private func addStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    if let image = NSImage(
      systemSymbolName: "magnifyingglass", accessibilityDescription: "Watson")
    {
      image.isTemplate = true
      item.button?.image = image
    } else {
      item.button?.title = "W"
    }
    let menu = NSMenu()
    for (title, action) in [
      ("Show Watson", #selector(showFromMenu)),
      ("Settings…", #selector(settingsFromMenu)),
    ] {
      let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
      entry.target = self
      menu.addItem(entry)
    }
    menu.addItem(NSMenuItem.separator())
    let quit = NSMenuItem(title: "Quit Watson", action: #selector(quitFromMenu), keyEquivalent: "")
    quit.target = self
    menu.addItem(quit)
    item.menu = menu
    statusItem = item
  }

  @objc private func showFromMenu() { show() }

  @objc private func settingsFromMenu() {
    show()
    channel.invokeMethod("settings", arguments: nil)
  }

  @objc private func quitFromMenu() { NSApp.terminate(nil) }

  // MARK: The channel

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let map = call.arguments as? [String: Any]
    switch call.method {
    case "hide":
      hideBar()
      result(nil)
    case "setHotkey":
      let modifiers = (map?["modifiers"] as? NSNumber)?.uint32Value ?? 0
      let key = (map?["key"] as? NSNumber)?.uint32Value ?? 0
      let held = (map?["held"] as? Bool) ?? false
      result(setHotKey(modifiers: modifiers, key: key, held: held))
    case "setBorderColor":
      let rgb = (call.arguments as? NSNumber)?.intValue ?? 0
      contentView?.layer?.borderColor =
        CGColor(
          red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
          blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
      result(nil)
    case "startDrag":
      if let event = NSApp.currentEvent { performDrag(with: event) }
      result(nil)
    case "getStartAtSignIn":
      if #available(macOS 13.0, *) {
        result(SMAppService.mainApp.status == .enabled)
      } else {
        result(false)
      }
    case "setStartAtSignIn":
      if #available(macOS 13.0, *) {
        let on = (call.arguments as? Bool) ?? false
        do {
          if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
          result(nil)
        } catch {
          result(FlutterError(code: "sign-in", message: error.localizedDescription, details: nil))
        }
      } else {
        result(nil)
      }
    case "setClipboardKinds":
      wantText = (map?["text"] as? Bool) ?? false
      wantImages = (map?["images"] as? Bool) ?? false
      wantFiles = (map?["files"] as? Bool) ?? false
      watchPasteboard(wantText || wantImages || wantFiles)
      result(nil)
    case "copyImage":
      if let png = (map?["png"] as? FlutterStandardTypedData)?.data {
        let board = NSPasteboard.general
        board.clearContents()
        board.setData(png, forType: .png)
        if let tiff = NSImage(data: png)?.tiffRepresentation {
          board.setData(tiff, forType: .tiff)
        }
        // Our own copy is not one to remember again.
        pasteboardCount = board.changeCount
      }
      result(nil)
    case "copyFiles":
      let paths = (call.arguments as? [String]) ?? []
      let board = NSPasteboard.general
      board.clearContents()
      board.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
      pasteboardCount = board.changeCount
      result(nil)
    case "paste":
      paste()
      result(nil)
    case "pickFolder":
      result(pickFolder())
    case "loadIcons":
      let paths = (call.arguments as? [String]) ?? []
      DispatchQueue.global(qos: .userInitiated).async {
        let icons = paths.map { MainFlutterWindow.icon(of: $0) }
        DispatchQueue.main.async { result(icons) }
      }
    case "listWindows":
      result(openApps())
    case "focusWindow":
      let id = (call.arguments as? NSNumber)?.int32Value ?? 0
      // The bar goes first, or it would take the keyboard straight back.
      leavingOnPurpose = true
      orderOut(nil)
      leavingOnPurpose = false
      NSRunningApplication(processIdentifier: id)?.activate(options: [.activateAllWindows])
      result(nil)
    case "listTabs":
      // Not read on the Mac yet.
      result([Any]())
    case "selectTab":
      result(false)
    case "quit":
      result(nil)
      NSApp.terminate(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: The clipboard

  private func watchPasteboard(_ watch: Bool) {
    pasteboardTimer?.invalidate()
    pasteboardTimer = nil
    if !watch { return }
    pasteboardCount = NSPasteboard.general.changeCount
    // The pasteboard tells nobody when it changes; it has to be asked.
    pasteboardTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) {
      [weak self] _ in self?.readPasteboardIfChanged()
    }
  }

  private func readPasteboardIfChanged() {
    let board = NSPasteboard.general
    if board.changeCount == pasteboardCount { return }
    pasteboardCount = board.changeCount
    let types = board.types ?? []
    // How password managers mark what must not be kept: nspasteboard.org.
    for marked in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"] {
      if types.contains(NSPasteboard.PasteboardType(marked)) { return }
    }
    if wantFiles,
      let urls = board.readObjects(
        forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
      !urls.isEmpty
    {
      channel.invokeMethod("clipboardFiles", arguments: urls.map { $0.path })
      return
    }
    // Text before a picture: a spreadsheet's cells are copied as both.
    if let text = board.string(forType: .string), !text.isEmpty {
      if wantText { channel.invokeMethod("clipboard", arguments: text) }
      return
    }
    if wantImages {
      var png = board.data(forType: .png)
      if png == nil, let tiff = board.data(forType: .tiff) {
        png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
      }
      if let png = png {
        channel.invokeMethod(
          "clipboardImage", arguments: ["png": FlutterStandardTypedData(bytes: png)])
      }
    }
  }

  /// Presses Command-V in whichever app has the keyboard. macOS lets
  /// an app do this only once the user has allowed it under Privacy &
  /// Security, Accessibility; asking shows them where.
  private func paste() {
    let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    if !AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) { return }
    let source = CGEventSource(stateID: .combinedSessionState)
    let v = CGKeyCode(kVK_ANSI_V)
    for down in [true, false] {
      let event = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: down)
      event?.flags = .maskCommand
      event?.post(tap: .cgAnnotatedSessionEventTap)
    }
  }

  // MARK: Folders, icons and apps

  private func pickFolder() -> String? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.prompt = "Choose"
    leavingOnPurpose = true
    let answer = panel.runModal()
    leavingOnPurpose = false
    makeKeyAndOrderFront(nil)
    return answer == .OK ? panel.url?.path : nil
  }

  /// The icon Finder shows for [path], as 64 by 64 premultiplied BGRA
  /// pixels from the top row down; nil when nothing is there.
  private static func icon(of path: String) -> [String: Any]? {
    if !FileManager.default.fileExists(atPath: path) { return nil }
    let side = 64
    let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    guard
      let context = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info),
      let pixels = context.data
    else { return nil }
    let image = NSWorkspace.shared.icon(forFile: path)
    let graphics = NSGraphicsContext(cgContext: context, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphics
    image.draw(
      in: NSRect(x: 0, y: 0, width: side, height: side), from: .zero, operation: .copy,
      fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    let bytes = Data(bytes: pixels, count: side * side * 4)
    return ["bytes": FlutterStandardTypedData(bytes: bytes), "width": side, "height": side]
  }

  /// The apps with windows, the one in front first. An app stands for
  /// its windows here: macOS gives their titles only to an app allowed
  /// to record the screen.
  private func openApps() -> [[String: Any]] {
    let me = ProcessInfo.processInfo.processIdentifier
    var order: [pid_t] = []
    let onScreen =
      CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] ?? []
    for window in onScreen {
      let layer = (window[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1
      if layer != 0 { continue }
      if let pid = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
        !order.contains(pid)
      {
        order.append(pid)
      }
    }
    let apps = NSWorkspace.shared.runningApplications.filter {
      $0.activationPolicy == .regular && $0.processIdentifier != me
    }
    let sorted = apps.sorted {
      (order.firstIndex(of: $0.processIdentifier) ?? Int.max)
        < (order.firstIndex(of: $1.processIdentifier) ?? Int.max)
    }
    return sorted.map {
      [
        "id": Int($0.processIdentifier),
        "title": $0.localizedName ?? "",
        "program": $0.isHidden ? "Hidden" : "App",
        "path": $0.bundleURL?.path ?? "",
      ]
    }
  }
}
