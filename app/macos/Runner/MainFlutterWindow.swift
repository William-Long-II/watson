import Carbon.HIToolbox
import Cocoa
import CoreAudio
import FlutterMacOS
import IOKit
import QuartzCore
import ServiceManagement
import UserNotifications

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
    // Flutter would otherwise start only when the window first shows, and
    // until it has, there is no hotkey to show the window with.
    controller.engine.run(withEntrypoint: nil)
    addStatusItem()
    watchSession()

    super.awakeFromNib()
  }

  // MARK: Showing and hiding

  /// Shows the bar when the app is opened while it is already running.
  func reopen() {
    if !isVisible { show() }
  }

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
    let wasUp = isVisible
    leavingOnPurpose = true
    orderOut(nil)
    leavingOnPurpose = false
    // Handed back only by a bar that was up and still has the keyboard:
    // not after a window was chosen, nor when the user clicked elsewhere.
    if wasUp && NSApp.isActive { cameFrom?.activate(options: []) }
    cameFrom = nil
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
    item.button?.image = MainFlutterWindow.mark()
    item.button?.setAccessibilityLabel("Watson")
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

  /// The W of the app's icon, in one colour for macOS to tint.
  private static func mark() -> NSImage {
    let size: CGFloat = 18
    let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
      // The strokes as the icon has them, on its grid of 512.
      let strokes: [(CGFloat, CGFloat)] = [
        (80, 144), (168, 384), (256, 232), (344, 384), (432, 144),
      ]
      let scale: CGFloat = 13.0 / 352
      let top = (size - 240 * scale) / 2
      let path = NSBezierPath()
      for (index, point) in strokes.enumerated() {
        let place = NSPoint(x: 2.5 + (point.0 - 80) * scale, y: top + (point.1 - 144) * scale)
        if index == 0 { path.move(to: place) } else { path.line(to: place) }
      }
      path.lineWidth = 2
      path.lineCapStyle = .round
      path.lineJoinStyle = .round
      NSColor.black.setStroke()
      path.stroke()
      return true
    }
    image.isTemplate = true
    return image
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
    case "show":
      show()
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
    case "copyConcealed":
      let text = (call.arguments as? String) ?? ""
      let board = NSPasteboard.general
      board.clearContents()
      board.setString(text, forType: .string)
      // How password managers mark a copy that history tools are to
      // leave out (nspasteboard.org); readPasteboardIfChanged skips it.
      for marked in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"] {
        board.setData(Data(), forType: NSPasteboard.PasteboardType(marked))
      }
      pasteboardCount = board.changeCount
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
    case "pickFile":
      result(pickFolder(files: true))
    case "loadIcons":
      let paths = (call.arguments as? [String]) ?? []
      DispatchQueue.global(qos: .userInitiated).async {
        let icons = paths.map { MainFlutterWindow.icon(of: $0) }
        DispatchQueue.main.async { result(icons) }
      }
    case "listWindows":
      let ask = askForAccessibilityOnce()
      work.async {
        let found = MainFlutterWindow.openWindows(trusted: ask)
        DispatchQueue.main.async {
          self.tabWindows = [:]
          result(
            self.number(found).map { id, window in
              [
                "id": id, "title": window.title, "program": window.program,
                "path": window.path, "isApp": window.element == nil,
              ]
            })
        }
      }
    case "focusWindow":
      let id = (call.arguments as? NSNumber)?.intValue ?? 0
      // The bar goes first, or it would take the keyboard straight back.
      leavingOnPurpose = true
      orderOut(nil)
      leavingOnPurpose = false
      // The keyboard is the chosen window's, not the app's before.
      cameFrom = nil
      if let window = listed[id] {
        if let element = window.element {
          AXUIElementSetAttributeValue(
            element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
          AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        }
        NSRunningApplication(processIdentifier: window.pid)?.activate(
          options: window.element == nil ? [.activateAllWindows] : [])
      }
      result(nil)
    case "changeWindow":
      let change = map?["change"] as? String ?? ""
      // With no window named, the focused one of the app in front: the
      // app the bar was opened over, once the bar has gone.
      if let id = (map?["window"] as? NSNumber)?.intValue {
        if let element = listed[id]?.element {
          MainFlutterWindow.change(element, to: change)
        }
      } else if let element = focusedWindow() {
        MainFlutterWindow.change(element, to: change)
      }
      result(nil)
    case "placeWindow":
      if let id = (map?["window"] as? NSNumber)?.intValue,
        let element = listed[id]?.element
      {
        MainFlutterWindow.place(
          element, part: map?["part"] as? String ?? "",
          screen: (map?["screen"] as? NSNumber)?.intValue ?? 0)
      }
      result(nil)
    case "whatOpens":
      result(MainFlutterWindow.whatOpens(call.arguments as? String ?? ""))
    case "mayPlaceWindows":
      result(AXIsProcessTrusted())
    case "listTabs":
      let ids = (call.arguments as? [NSNumber])?.map { $0.intValue } ?? []
      let windows = listed
      work.async {
        let (titles, places) = MainFlutterWindow.tabs(of: ids, among: windows)
        DispatchQueue.main.async {
          self.tabWindows = places
          result(titles)
        }
      }
    case "selectTab":
      let id = (map?["window"] as? NSNumber)?.intValue ?? 0
      let index = (map?["index"] as? NSNumber)?.intValue ?? 0
      let title = (map?["title"] as? String) ?? ""
      guard let place = tabWindows[id] else {
        result(false)
        return
      }
      work.async {
        let done = MainFlutterWindow.selectTab(place, index: index, title: title)
        DispatchQueue.main.async { result(done) }
      }
    case "getBrightness":
      result(SystemSettings.brightness().map { Int(($0 * 100).rounded()) })
    case "setBrightness":
      let percent = (call.arguments as? NSNumber)?.floatValue ?? 0
      SystemSettings.setBrightness(percent / 100)
      result(nil)
    case "listOutputs":
      result(SystemSettings.outputs())
    case "useOutput":
      if let uid = call.arguments as? String {
        SystemSettings.useOutput(uid)
      }
      result(nil)
    case "isLocked":
      result(MainFlutterWindow.isLocked())
    case "screens":
      result(MainFlutterWindow.screens())
    case "notify":
      if let args = call.arguments as? [String: Any] {
        MainFlutterWindow.notify(
          title: args["title"] as? String ?? "",
          body: args["body"] as? String ?? "",
          tag: args["tag"] as? String ?? "")
      }
      result(nil)
    case "notificationsAllowed":
      // Not yet asked is not refused: the user is asked once a scene is
      // given a time.
      UNUserNotificationCenter.current().getNotificationSettings { settings in
        let refused = settings.authorizationStatus == .denied
        DispatchQueue.main.async { result(!refused) }
      }
    case "allowNotifications":
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) {
        granted, _ in
        DispatchQueue.main.async { result(granted) }
      }
    case "quit":
      result(nil)
      NSApp.terminate(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: The session

  /// Tells Dart when the Mac sleeps and wakes, the screen is locked and
  /// unlocked, and the clock is changed, for scenes that start by
  /// themselves; and when one of Watson's notifications is clicked.
  private func watchSession() {
    func tell(_ method: String) -> (Notification) -> Void {
      return { [weak self] _ in self?.channel.invokeMethod(method, arguments: nil) }
    }
    let workspace = NSWorkspace.shared.notificationCenter
    workspace.addObserver(
      forName: NSWorkspace.willSleepNotification, object: nil, queue: .main,
      using: tell("sleeping"))
    workspace.addObserver(
      forName: NSWorkspace.didWakeNotification, object: nil, queue: .main,
      using: tell("woke"))
    // A monitor may drop off as the displays sleep, and coming back is
    // not being connected.
    workspace.addObserver(
      forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main,
      using: tell("screensAsleep"))
    workspace.addObserver(
      forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main,
      using: tell("screensAwake"))
    let distributed = DistributedNotificationCenter.default()
    distributed.addObserver(
      forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main,
      using: tell("locked"))
    distributed.addObserver(
      forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil,
      queue: .main, using: tell("unlocked"))
    NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil,
      queue: .main, using: tell("screensChanged"))
    NotificationCenter.default.addObserver(
      forName: .NSSystemClockDidChange, object: nil, queue: .main,
      using: tell("clockChanged"))
    NotificationCenter.default.addObserver(
      forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main,
      using: tell("clockChanged"))
    UNUserNotificationCenter.current().delegate = self
  }

  /// The screens in use, each with the maker, product and serial
  /// numbers its EDID gives, and the serial in words where the Mac
  /// keeps it, from which Dart puts its id together.
  private static func screens() -> [[String: Any]] {
    let number = NSDeviceDescriptionKey("NSScreenNumber")
    let texts = serialTexts()
    return NSScreen.screens.compactMap { screen in
      guard let id = screen.deviceDescription[number] as? NSNumber else { return nil }
      let display = CGDirectDisplayID(id.uint32Value)
      let vendor = Int(CGDisplayVendorNumber(display))
      let product = Int(CGDisplayModelNumber(display))
      let serial = Int(CGDisplaySerialNumber(display))
      var found: [String: Any] = [
        "name": screen.localizedName,
        "vendor": vendor,
        "product": product,
        "serial": serial,
        "builtIn": CGDisplayIsBuiltin(display) != 0,
      ]
      if let text = texts["\(vendor):\(product):\(serial)"] {
        found["serialText"] = text
      }
      return found
    }
  }

  /// The serials in words that a Mac with Apple silicon keeps for each
  /// display, by its maker, product and serial numbers. One whose
  /// numbers two displays share is left out, as which is which cannot
  /// be told; an Intel Mac keeps none, and the numbers alone are used.
  private static func serialTexts() -> [String: String] {
    var found: [String: String] = [:]
    var shared = Set<String>()
    var iterator: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(
        kIOMainPortDefault, IOServiceMatching("IOMobileFramebuffer"), &iterator)
        == KERN_SUCCESS
    else { return found }
    defer { IOObjectRelease(iterator) }
    var service = IOIteratorNext(iterator)
    while service != 0 {
      if let attributes = IORegistryEntryCreateCFProperty(
        service, "DisplayAttributes" as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue() as? [String: Any],
        let product = attributes["ProductAttributes"] as? [String: Any],
        let vendor = product["LegacyManufacturerID"] as? Int,
        let model = product["ProductID"] as? Int,
        let text = product["AlphanumericSerialNumber"] as? String,
        !text.isEmpty
      {
        let key = "\(vendor):\(model):\(product["SerialNumber"] as? Int ?? 0)"
        if found[key] != nil { shared.insert(key) } else { found[key] = text }
      }
      IOObjectRelease(service)
      service = IOIteratorNext(iterator)
    }
    for key in shared { found.removeValue(forKey: key) }
    return found
  }

  private static func isLocked() -> Bool {
    guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else {
      return false
    }
    return (session["CGSSessionScreenIsLocked"] as? Bool) ?? false
  }

  private static func notify(title: String, body: String, tag: String) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.userInfo = ["tag": tag]
    UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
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
    // The pasteboard does not say who wrote to it, so the app in front is
    // taken to have: one switched away from within the half second, or a
    // menu-bar helper, is not seen.
    // The name is translated where macOS is not set to English; the
    // bundle identifier is not, so both are sent.
    let front = NSWorkspace.shared.frontmostApplication
    let app = front?.localizedName ?? ""
    let appId = front?.bundleIdentifier ?? ""
    if wantFiles,
      let urls = board.readObjects(
        forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
      !urls.isEmpty
    {
      channel.invokeMethod(
        "clipboardFiles", arguments: ["paths": urls.map { $0.path }, "app": app, "appId": appId] as [String: Any])
      return
    }
    // Text before a picture: a spreadsheet's cells are copied as both.
    if let text = board.string(forType: .string), !text.isEmpty {
      if wantText {
        channel.invokeMethod("clipboard", arguments: ["text": text, "app": app, "appId": appId])
      }
      return
    }
    if wantImages {
      var png = board.data(forType: .png)
      if png == nil, let tiff = board.data(forType: .tiff) {
        png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
      }
      if let png = png {
        channel.invokeMethod(
          "clipboardImage",
          arguments: [
            "png": FlutterStandardTypedData(bytes: png), "app": app, "appId": appId,
          ] as [String: Any])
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

  private func pickFolder(files: Bool = false) -> String? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = !files
    panel.canChooseFiles = files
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

  // MARK: Other apps' windows

  /// A window of another app, or the app itself when macOS will not
  /// say what its windows are.
  fileprivate struct Listed {
    let pid: pid_t
    let bundle: String
    let title: String
    let program: String
    let path: String
    let element: AXUIElement?
    /// False for an app that did not say in time what its windows are:
    /// they are still open, and keep the ids they had.
    var answered = true
  }

  /// Where a browser window's tabs are to its own scripting: the
  /// browser, and the window's place among its windows.
  fileprivate struct TabPlace {
    let bundle: String
    let window: Int
  }

  /// What the last "listWindows" answered, by id. A window keeps its
  /// id from one answer to the next, so a row chosen just as the list
  /// is asked for again still means the window it named.
  private var listed: [Int: Listed] = [:]
  private var lastId = 0
  private var tabWindows: [Int: TabPlace] = [:]

  /// Asking other apps can take a moment, and must not hold up typing.
  private let work = DispatchQueue(label: "watson.windows")

  /// Gives each window [found] the id it had last time, or a new one.
  private func number(_ found: [Listed]) -> [(Int, Listed)] {
    var before = listed
    var numbered: [(Int, Listed)] = []
    for window in found {
      if !window.answered {
        let kept = before.filter { $0.value.pid == window.pid && $0.value.element != nil }
        if !kept.isEmpty {
          for (id, old) in kept.sorted(by: { $0.key < $1.key }) {
            before.removeValue(forKey: id)
            numbered.append((id, old))
          }
          continue
        }
      }
      let same = before.first { _, old in
        if old.pid != window.pid { return false }
        if let a = old.element, let b = window.element { return CFEqual(a, b) }
        return old.element == nil && window.element == nil
      }
      let id: Int
      if let same = same {
        id = same.key
        before.removeValue(forKey: id)
      } else {
        lastId += 1
        id = lastId
      }
      numbered.append((id, window))
    }
    listed = [:]
    for (id, window) in numbered { listed[id] = window }
    return numbered
  }

  /// Whether Watson may read other apps' windows. The first time ever,
  /// macOS is asked to show the user where to allow it; after that it
  /// is their choice, and they are not asked each time the bar opens.
  private func askForAccessibilityOnce() -> Bool {
    if AXIsProcessTrusted() { return true }
    let asked = "askedForAccessibility"
    if !UserDefaults.standard.bool(forKey: asked) {
      UserDefaults.standard.set(true, forKey: asked)
      let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
      _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }
    return false
  }

  /// The window with the keyboard in the app in front, unless that app is
  /// Watson, when the one it was opened over.
  private func focusedWindow() -> AXUIElement? {
    let me = ProcessInfo.processInfo.processIdentifier
    guard
      let app = [NSWorkspace.shared.frontmostApplication, cameFrom]
        .compactMap({ $0 }).first(where: { $0.processIdentifier != me })
    else { return nil }
    var window: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(
        AXUIElementCreateApplication(app.processIdentifier),
        kAXFocusedWindowAttribute as CFString, &window) == .success,
      let window, CFGetTypeID(window) == AXUIElementGetTypeID()
    else { return nil }
    return (window as! AXUIElement)
  }

  /// Closes [window] with its own close button, so an app with unsaved
  /// work still asks; minimises it; moves it to the next screen; or
  /// fills its screen, or half of it, or puts it in the middle.
  private static func change(_ window: AXUIElement, to change: String) {
    switch change {
    case "close":
      var button: CFTypeRef?
      if AXUIElementCopyAttributeValue(
        window, kAXCloseButtonAttribute as CFString, &button) == .success,
        let button, CFGetTypeID(button) == AXUIElementGetTypeID()
      {
        AXUIElementPerformAction(
          button as! AXUIElement, kAXPressAction as CFString)
      }
    case "minimise":
      AXUIElementSetAttributeValue(
        window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    case "nextScreen":
      moveToNextScreen(window)
    case "maximise", "leftHalf", "rightHalf", "centre":
      snap(window, to: change)
    default:
      break
    }
  }

  /// Each screen's area for windows, as Accessibility measures: down
  /// from the main screen's top, where AppKit counts up from its bottom.
  private static func screenAreas() -> [CGRect] {
    guard let main = NSScreen.screens.first else { return [] }
    return NSScreen.screens.map { screen in
      CGRect(
        x: screen.visibleFrame.minX,
        y: main.frame.maxY - screen.visibleFrame.maxY,
        width: screen.visibleFrame.width, height: screen.visibleFrame.height)
    }
  }

  /// Fills [window]'s screen, or its left or right half, or puts the
  /// window in the middle of it at its size; at two thirds of the screen
  /// if it fills it.
  /// With [chosen], in that screen area rather than the window's own.
  private static func snap(
    _ window: AXUIElement, to place: String, in chosen: CGRect? = nil
  ) {
    guard
      let position = read(window, kAXPositionAttribute, .cgPoint, CGPoint.zero),
      let size = read(window, kAXSizeAttribute, .cgSize, CGSize.zero)
    else { return }
    let areas = screenAreas()
    let middle = CGPoint(x: position.x + size.width / 2, y: position.y + size.height / 2)
    guard let area = chosen ?? areas.first(where: { $0.contains(middle) }) ?? areas.first
    else { return }
    let half = (area.width / 2).rounded(.down)
    var frame: CGRect
    switch place {
    case "leftHalf":
      frame = CGRect(x: area.minX, y: area.minY, width: half, height: area.height)
    case "rightHalf":
      frame = CGRect(
        x: area.minX + half, y: area.minY, width: area.width - half, height: area.height)
    case "centre":
      let fills = size.width >= area.width && size.height >= area.height
      let width = fills ? (area.width * 2 / 3).rounded() : min(size.width, area.width)
      let height = fills ? (area.height * 2 / 3).rounded() : min(size.height, area.height)
      frame = CGRect(
        x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
    default:
      frame = area
    }
    // Placed, sized, and placed again: a window may not grow past the
    // screen's edge from where it was.
    var origin = frame.origin
    var extent = frame.size
    if let point = AXValueCreate(.cgPoint, &origin),
      let dimensions = AXValueCreate(.cgSize, &extent)
    {
      AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, point)
      AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions)
      AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, point)
    }
  }

  /// Puts [window] in a part of the screen a scene names: the main one
  /// for 0, otherwise the one of that number counted from 1 left to
  /// right (top to bottom where two share a column), and the main one
  /// again when there is no such one. Full is the screen's area for
  /// windows, not full screen, which would make a Space of its own.
  private static func place(_ window: AXUIElement, part: String, screen: Int) {
    let areas = screenAreas()
    guard let main = areas.first else { return }
    var area = main
    if screen >= 1 && screen <= areas.count {
      let arranged = areas.sorted {
        $0.minX != $1.minX ? $0.minX < $1.minX : $0.minY < $1.minY
      }
      area = arranged[screen - 1]
    }
    let to = ["left": "leftHalf", "right": "rightHalf", "centre": "centre"][part] ?? "maximise"
    // Already filling that area: sizing it again would only flicker.
    if to == "maximise",
      let position = read(window, kAXPositionAttribute, .cgPoint, CGPoint.zero),
      let size = read(window, kAXSizeAttribute, .cgSize, CGSize.zero),
      abs(position.x - area.minX) < 1, abs(position.y - area.minY) < 1,
      abs(size.width - area.width) < 1, abs(size.height - area.height) < 1
    {
      return
    }
    snap(window, to: to, in: area)
  }

  /// The app [target] opens in, as the open windows list names apps by
  /// their bundle: an app itself, or the one macOS opens the file,
  /// folder or link with. Nil when that is not known.
  private static func whatOpens(_ target: String) -> String? {
    if target.hasSuffix(".app") || target.hasSuffix(".app/") { return target }
    let url = target.hasPrefix("/") ? URL(fileURLWithPath: target) : URL(string: target)
    guard let url else { return nil }
    return NSWorkspace.shared.urlForApplication(toOpen: url)?.path
  }

  /// The same place on the next screen, pulled in if it would hang off.
  private static func moveToNextScreen(_ window: AXUIElement) {
    let areas = screenAreas()
    guard areas.count > 1,
      let position = read(window, kAXPositionAttribute, .cgPoint, CGPoint.zero),
      let size = read(window, kAXSizeAttribute, .cgSize, CGSize.zero)
    else { return }
    let middle = CGPoint(x: position.x + size.width / 2, y: position.y + size.height / 2)
    let at = areas.firstIndex { $0.contains(middle) } ?? 0
    let from = areas[at]
    let to = areas[(at + 1) % areas.count]
    var point = CGPoint(
      x: max(to.minX, min(position.x - from.minX + to.minX, to.maxX - size.width)),
      y: max(to.minY, min(position.y - from.minY + to.minY, to.maxY - size.height)))
    if let value = AXValueCreate(.cgPoint, &point) {
      AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
    }
  }

  /// A point or size attribute of [window], or nil if it has none.
  private static func read<T>(
    _ window: AXUIElement, _ attribute: String, _ type: AXValueType, _ empty: T
  ) -> T? {
    var value: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(window, attribute as CFString, &value) == .success,
      let value, CFGetTypeID(value) == AXValueGetTypeID()
    else { return nil }
    var out = empty
    return AXValueGetValue(value as! AXValue, type, &out) ? out : nil
  }

  /// Every app's windows by title, the app in front first. Without
  /// leave to read them, each app stands for its windows.
  private static func openWindows(trusted: Bool) -> [Listed] {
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
    }.sorted {
      (order.firstIndex(of: $0.processIdentifier) ?? Int.max)
        < (order.firstIndex(of: $1.processIdentifier) ?? Int.max)
    }

    var found: [Listed] = []
    for app in apps {
      let name = app.localizedName ?? ""
      let path = app.bundleURL?.path ?? ""
      let bundle = app.bundleIdentifier ?? ""
      var windows: [Listed] = []
      var answered = true
      if trusted {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        // An app that is busy must not hold the list up.
        AXUIElementSetMessagingTimeout(element, 0.3)
        var value: CFTypeRef?
        let asked = AXUIElementCopyAttributeValue(
          element, kAXWindowsAttribute as CFString, &value)
        answered = asked != .cannotComplete
        if asked == .success, let all = value as? [AXUIElement] {
          for window in all {
            var text: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &text)
            let title = (text as? String) ?? ""
            if title.isEmpty { continue }
            windows.append(
              Listed(
                pid: app.processIdentifier, bundle: bundle, title: title, program: name,
                path: path, element: window))
          }
        }
      }
      if windows.isEmpty {
        // No window with a name, or no leave to ask: the app itself.
        windows.append(
          Listed(
            pid: app.processIdentifier, bundle: bundle, title: name,
            program: app.isHidden ? "Hidden" : "App", path: path, element: nil,
            answered: answered))
      }
      found.append(contentsOf: windows)
    }
    return found
  }

  // MARK: Browser tabs

  /// The browsers whose tabs can be asked for, and the word each uses
  /// for a tab's title and for the tab in front.
  private static let browsers: [String: (title: String, front: String)] = [
    "com.apple.Safari": ("name", "current tab"),
    "com.google.Chrome": ("title", "active tab"),
    "com.microsoft.edgemac": ("title", "active tab"),
    "com.brave.Browser": ("title", "active tab"),
    "com.vivaldi.Vivaldi": ("title", "active tab"),
    "com.operasoftware.Opera": ("title", "active tab"),
    "org.chromium.Chromium": ("title", "active tab"),
  ]

  private static let windowMark = "«watson-window»"

  /// Runs AppleScript in a process of its own, so a browser that is
  /// slow, or a question macOS is asking the user, holds nothing up.
  /// Values go in through the environment, never into the script.
  private static func runScript(_ source: String, _ values: [String: String] = [:]) -> String? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    process.arguments = ["-e", source]
    var environment = ProcessInfo.processInfo.environment
    for (name, value) in values { environment[name] = value }
    process.environment = environment
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return nil }

    final class Box { var data = Data() }
    let box = Box()
    let read = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      box.data = output.fileHandleForReading.readDataToEndOfFile()
      read.signal()
    }
    if read.wait(timeout: .now() + 3) == .timedOut {
      process.terminate()
      return nil
    }
    process.waitUntilExit()
    if process.terminationStatus != 0 { return nil }
    return String(data: box.data, encoding: .utf8)
  }

  /// Each window of the browser [bundle]: the title of the tab in
  /// front, then of every tab. Nil when it cannot be asked.
  private static func scriptedTabs(_ bundle: String) -> [(front: String, titles: [String])]? {
    guard let words = browsers[bundle] else { return nil }
    let source = """
      set text item delimiters to linefeed
      set found to {}
      tell application id "\(bundle)"
        repeat with w in windows
          try
            set names to \(words.title) of tabs of w
            set end of found to "\(windowMark)"
            set end of found to (\(words.title) of \(words.front) of w) as text
            set end of found to names as text
          end try
        end repeat
      end tell
      return found as text
      """
    guard let printed = runScript(source) else { return nil }
    var windows: [(front: String, titles: [String])] = []
    var lines: [String]? = nil
    func close() {
      if let lines = lines, let front = lines.first {
        windows.append((front, Array(lines.dropFirst())))
      }
    }
    for line in printed.components(separatedBy: "\n") {
      if line == windowMark {
        close()
        lines = []
      } else {
        lines?.append(line)
      }
    }
    // osascript ends what it prints with a line of its own.
    if var last = lines, last.last == "" {
      last.removeLast()
      lines = last
    }
    close()
    return windows
  }

  /// The tabs of the windows with these ids, and where each window is
  /// to its browser. A window is matched to the browser's own by the
  /// title of its tab in front, which is how its title starts.
  private static func tabs(of ids: [Int], among listed: [Int: Listed])
    -> ([[String: Any]], [Int: TabPlace])
  {
    var titles: [[String: Any]] = []
    var places: [Int: TabPlace] = [:]
    var byBrowser: [String: [Int]] = [:]
    for id in ids {
      guard let window = listed[id] else { continue }
      if window.element != nil && browsers[window.bundle] != nil {
        byBrowser[window.bundle, default: []].append(id)
      }
    }
    for (bundle, wanted) in byBrowser {
      guard let scripted = scriptedTabs(bundle) else { continue }
      var free = Array(scripted.indices)
      for id in wanted {
        let title = listed[id]?.title ?? ""
        let matches = free.filter {
          !scripted[$0].front.isEmpty && title.hasPrefix(scripted[$0].front)
        }
        // The longest is the surest: "Mail" also starts "Mail - Inbox".
        guard let at = matches.max(by: { scripted[$0].front.count < scripted[$1].front.count })
        else { continue }
        free.removeAll { $0 == at }
        titles.append(["window": id, "titles": scripted[at].titles])
        places[id] = TabPlace(bundle: bundle, window: at + 1)
      }
    }
    return (titles, places)
  }

  /// Brings the tab called [title] to the front of its window: the one
  /// at [index], counted from nought, if that is still its name, or
  /// else the first with that name.
  private static func selectTab(_ place: TabPlace, index: Int, title: String) -> Bool {
    guard let words = browsers[place.bundle] else { return false }
    let choose =
      place.bundle == "com.apple.Safari"
      ? "set current tab of w to tab n of w" : "set active tab index of w to n"
    let source = """
      set wanted to system attribute "WATSON_TAB_TITLE"
      set n to (system attribute "WATSON_TAB_INDEX") as integer
      tell application id "\(place.bundle)"
        set w to window \(place.window)
        set total to count of tabs of w
        if n > total or (\(words.title) of tab n of w) is not wanted then
          set n to 0
          repeat with i from 1 to total
            if (\(words.title) of tab i of w) is wanted then
              set n to i
              exit repeat
            end if
          end repeat
        end if
        if n is 0 then return "no"
        \(choose)
        return "yes"
      end tell
      """
    let answer = runScript(
      source, ["WATSON_TAB_TITLE": title, "WATSON_TAB_INDEX": String(index + 1)])
    return answer?.trimmingCharacters(in: .whitespacesAndNewlines) == "yes"
  }
}

/// The screen's brightness and where sound plays, which AppleScript
/// cannot reach. See `SystemControl` in `lib/platform/platform.dart`.
enum SystemSettings {
  private typealias GetBrightness = @convention(c) (
    CGDirectDisplayID, UnsafeMutablePointer<Float>
  ) -> Int32
  private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

  /// Apple's own, as the brightness keys use: the only way that works
  /// on Apple silicon. Not a public framework, so looked for, not
  /// linked.
  private static let displayServices = dlopen(
    "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)

  private static func function<T>(_ name: String, as type: T.Type) -> T? {
    guard let library = displayServices, let found = dlsym(library, name) else { return nil }
    return unsafeBitCast(found, to: type)
  }

  /// The Mac's own screen, which is the one brightness reaches; the
  /// main screen when there is no built-in one.
  private static func screen() -> CGDirectDisplayID {
    var count: UInt32 = 0
    var ids = [CGDirectDisplayID](repeating: 0, count: 16)
    if CGGetOnlineDisplayList(16, &ids, &count) == .success {
      if let builtIn = ids.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 }) {
        return builtIn
      }
    }
    return CGMainDisplayID()
  }

  /// From 0 to 1; nil for a screen that does not say.
  static func brightness() -> Float? {
    guard let get = function("DisplayServicesGetBrightness", as: GetBrightness.self) else {
      return nil
    }
    var level: Float = 0
    return get(screen(), &level) == 0 ? level : nil
  }

  static func setBrightness(_ level: Float) {
    guard let set = function("DisplayServicesSetBrightness", as: SetBrightness.self) else {
      return
    }
    _ = set(screen(), min(max(level, 0), 1))
  }

  private static func address(
    _ selector: AudioObjectPropertySelector,
    _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
  ) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
      mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
  }

  private static let system = AudioObjectID(kAudioObjectSystemObject)

  private static func defaultOutput() -> AudioDeviceID? {
    var place = address(kAudioHardwarePropertyDefaultOutputDevice)
    var id = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    let status = AudioObjectGetPropertyData(system, &place, 0, nil, &size, &id)
    return status == noErr ? id : nil
  }

  /// Every audio device there is now.
  private static func devices() -> [AudioDeviceID] {
    var devices = address(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &devices, 0, nil, &size) == noErr else {
      return []
    }
    var ids = [AudioDeviceID](
      repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(system, &devices, 0, nil, &size, &ids) == noErr else {
      return []
    }
    return ids
  }

  /// A string property of [id], such as its name or its UID.
  private static func text(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector)
    -> String?
  {
    var place = address(selector)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &place, 0, nil, &size, &value) == noErr,
      let said = value?.takeRetainedValue()
    else { return nil }
    return said as String
  }

  /// Each device that plays sound, by the name Sound settings shows.
  /// Its id is its UID, which stays the same when it is plugged in
  /// again or the Mac restarts; its AudioDeviceID may not.
  static func outputs() -> [[String: Any]] {
    let inUse = defaultOutput()
    return devices().compactMap { id in
      // A microphone has no streams out.
      var streams = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput)
      var streamsSize: UInt32 = 0
      guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamsSize) == noErr,
        streamsSize > 0
      else { return nil }
      guard let name = text(id, kAudioObjectPropertyName),
        let uid = text(id, kAudioDevicePropertyDeviceUID)
      else { return nil }
      return ["id": uid, "name": name, "inUse": id == inUse]
    }
  }

  /// Makes the device whose UID is [uid] the output, if it is there.
  static func useOutput(_ uid: String) {
    guard let found = devices().first(where: { text($0, kAudioDevicePropertyDeviceUID) == uid })
    else { return }
    var place = address(kAudioHardwarePropertyDefaultOutputDevice)
    var chosen = found
    _ = AudioObjectSetPropertyData(
      system, &place, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &chosen)
  }
}

extension MainFlutterWindow: UNUserNotificationCenterDelegate {
  // Shown even while Watson is the app in front, as when its bar is up.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler:
      @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let tag = response.notification.request.content.userInfo["tag"] as? String
    DispatchQueue.main.async { [weak self] in
      if let tag = tag {
        self?.channel.invokeMethod("notificationClicked", arguments: tag)
      }
      completionHandler()
    }
  }
}
