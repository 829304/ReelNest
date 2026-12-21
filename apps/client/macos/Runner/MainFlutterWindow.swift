import Cocoa
import FlutterMacOS
import desktop_multi_window

import NetFS

// AppKit may restore the previous key window when activating from Finder.
final class DocumentWindows {
  weak var player: NSWindow?
  private weak var pending: NSWindow?

  init() {
    NotificationCenter.default.addObserver(self, selector: #selector(activated),
      name: NSApplication.didBecomeActiveNotification, object: NSApp)
  }

  @objc private func activated() {
    defer { pending = nil }
    guard let window = pending, window.isVisible, !window.isMiniaturized else { return }
    window.makeKeyAndOrderFront(nil)
  }

  func present(_ window: NSWindow) {
    if window.isMiniaturized { window.deminiaturize(nil) }
    window.makeKeyAndOrderFront(nil)
    pending = NSApp.isActive ? nil : window
    if pending != nil { NSApp.activate(ignoringOtherApps: true) }
  }

  func showError(_ message: String, main: NSWindow, completion: @escaping () -> Void) {
    let host = player.flatMap { $0.isVisible && !$0.isMiniaturized ? $0 : nil } ?? main
    present(host)
    let alert = NSAlert()
    alert.messageText = "无法播放"
    alert.informativeText = message
    alert.addButton(withTitle: "好")
    alert.beginSheetModal(for: host) { _ in completion() }
  }
}

private class OpenFilesPlugin: NSObject, FlutterPlugin {
  private var observer: NSObjectProtocol?
  static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = OpenFilesPlugin()
    let channel = FlutterMethodChannel(name: "reelnest/open_files", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(plugin, channel: channel)
    plugin.observer = NotificationCenter.default.addObserver(forName: .reelnestOpenFiles, object: nil, queue: .main) { _ in
      channel.invokeMethod("pending", arguments: nil)
    }
  }
  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "showError", let message = call.arguments as? String,
       let main = (NSApp.delegate as? AppDelegate)?.mainFlutterWindow as? MainFlutterWindow,
       !main.isClosing {
      main.documents.showError(message, main: main) { result(true) }
      return
    }
    guard call.method == "takePending" else { result(FlutterMethodNotImplemented); return }
    let pending = AppDelegate.pendingOpenFiles
    AppDelegate.pendingOpenFiles.removeAll()
    result(pending)
  }
  deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
}

private class MacosNetworkPlugin: NSObject, FlutterPlugin {
  private let worker = DispatchQueue(label: "reelnest.network-mount", qos: .userInitiated)

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "reelnest/macos_network", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(MacosNetworkPlugin(), channel: channel)
  }
  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "mount", let args = call.arguments as? [String: Any],
          let address = args["address"] as? String,
          let url = URL(string: address), url.scheme == "smb", url.host != nil,
          url.user == nil, url.password == nil else {
      result(FlutterError(code: "invalid_address", message: "请输入有效的 SMB 共享地址。", details: nil))
      return
    }
    let username = args["username"] as? String
    let password = args["password"] as? String
    worker.async {
      let options = NSMutableDictionary(dictionary: ["UIOption": "NoUI"])
      if username == nil { options["Guest"] = true }
      var mountPoints: Unmanaged<CFArray>?
      let status = NetFSMountURLSync(url as CFURL, nil, username as CFString?, password as CFString?, options as CFMutableDictionary, nil, &mountPoints)
      let paths = mountPoints?.takeRetainedValue() as? [String]
      DispatchQueue.main.async {
        if status == 0, let path = paths?.first, path.hasPrefix("/") {
          result(path)
        } else {
          result(FlutterError(code: "mount_failed", message: "无法挂载 SMB 共享，请检查地址、网络和登录权限。", details: nil))
        }
      }
    }
  }
}

private class EmbyDevicePlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "reelnest/emby_device", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(EmbyDevicePlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "localizedName" else {
      result(FlutterMethodNotImplemented)
      return
    }
    DispatchQueue.global(qos: .utility).async {
      let name = Host.current().localizedName
      DispatchQueue.main.async { result(name) }
    }
  }
}

private class ExternalPlayerPlugin: NSObject, FlutterPlugin {
  private static let players = [
    ("IINA", "com.colliderli.iina", "/Applications/IINA.app"),
    ("VLC", "org.videolan.vlc", "/Applications/VLC.app"),
    ("Movist Pro", "com.movist.MovistPro", "/Applications/Movist Pro.app"),
    ("QuickTime Player", "com.apple.QuickTimePlayerX", "/System/Applications/QuickTime Player.app")
  ]
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "reelnest/external_player", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(ExternalPlayerPlugin(), channel: channel)
  }
  private func available() -> [(String, URL)] {
    return Self.players.compactMap { name, identifier, fallback in
      let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) ?? URL(fileURLWithPath: fallback)
      return FileManager.default.fileExists(atPath: url.path) ? (name, url) : nil
    }
  }
  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "availablePlayers" {
      result(available().map { ["name": $0.0, "path": $0.1.path] })
      return
    }
    guard call.method == "open", let args = call.arguments as? [String: Any], let location = args["location"] as? String else {
      result(FlutterMethodNotImplemented)
      return
    }
    let remote = URL(string: location).map { ["http", "https"].contains($0.scheme?.lowercased() ?? "") } ?? false
    let media = remote ? URL(string: location)! : URL(fileURLWithPath: location)
    if !remote && !FileManager.default.fileExists(atPath: media.path) {
      result(FlutterError(code: "media_missing", message: "Media unavailable", details: nil))
      return
    }
    let workspace = NSWorkspace.shared
    let application: URL?
    if let path = args["applicationPath"] as? String, !path.isEmpty {
      application = URL(fileURLWithPath: path)
    } else if remote, let known = available().first {
      application = known.1
    } else {
      application = workspace.urlForApplication(toOpen: media)
    }
    guard let app = application, app.resolvingSymlinksInPath().standardizedFileURL != Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL else {
      result(FlutterError(code: "application_missing", message: "External application unavailable", details: nil))
      return
    }
    workspace.open([media], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { application, error in
      DispatchQueue.main.async {
        if application != nil && error == nil { result(nil) }
        else { result(FlutterError(code: "launch_failed", message: "External application launch failed", details: nil)) }
      }
    }
  }
}

/// Keep resolved URLs alive in the engine which owns the decoder. Bookmark
/// bytes cross engines in memory and are never written to user defaults/files.
final class TransientFileAccessPlugin: NSObject, FlutterPlugin {
  private var leases: [String: (URL, Bool)] = [:]
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "reelnest/transient_file_access", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(TransientFileAccessPlugin(), channel: channel)
  }
  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    if call.method == "release", let token = args["token"] as? String {
      if let lease = leases.removeValue(forKey: token), lease.1 { lease.0.stopAccessingSecurityScopedResource() }
      result(nil)
      return
    }
    guard call.method == "acquire", let path = args["path"] as? String else {
      result(FlutterMethodNotImplemented)
      return
    }
    do {
      var url = URL(fileURLWithPath: path).standardizedFileURL
      if let data = args["bookmark"] as? FlutterStandardTypedData {
        var stale = false
        let resolved = try URL(
          resolvingBookmarkData: data.data, options: [.withSecurityScope, .withoutUI, .withoutMounting],
          relativeTo: nil, bookmarkDataIsStale: &stale)
        // A stale bookmark may resolve to a replacement at the original path.
        guard !stale, resolved.isFileURL, resolved.standardizedFileURL.path == url.path else {
          result(FlutterError(code: "file_access_denied", message: "File access denied", details: nil))
          return
        }
        url = resolved
      }
      let started = url.startAccessingSecurityScopedResource()
      guard started || FileManager.default.isReadableFile(atPath: url.path) else {
        result(FlutterError(code: "file_access_denied", message: "File access denied", details: nil))
        return
      }
      do {
        let data = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        let token = UUID().uuidString
        leases[token] = (url, started)
        result(["token": token, "bookmark": FlutterStandardTypedData(bytes: data)])
      } catch {
        if started { url.stopAccessingSecurityScopedResource() }
        throw error
      }
    } catch {
      result(FlutterError(code: "file_access_denied", message: "File access denied", details: nil))
    }
  }
  deinit {
    for lease in leases.values where lease.1 { lease.0.stopAccessingSecurityScopedResource() }
  }
}

/// Each engine owns its grants. Closing the player must not revoke the main window's access.
final class DirectoryAccessPlugin: NSObject, FlutterPlugin {
  private let worker = DispatchQueue(label: "reelnest.directory-access", qos: .userInitiated)
  private var leases: [String: URL] = [:]

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "reelnest/directory_access", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(DirectoryAccessPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    worker.async {
      let response = self.perform(call)
      DispatchQueue.main.async { result(response) }
    }
  }

  private func perform(_ call: FlutterMethodCall) -> Any? {
    let args = call.arguments as? [String: Any] ?? [:]
    if call.method == "release", let token = args["token"] as? String {
      leases.removeValue(forKey: token)?.stopAccessingSecurityScopedResource()
      return nil
    }
    guard let path = args["path"] as? String, path.hasPrefix("/"), !path.utf8.contains(0) else {
      return FlutterError(code: "invalid_argument", message: "无效的目录路径。", details: nil)
    }
    if call.method == "identity" { return Self.identity(path) }

    do {
      let bookmark: Data
      switch call.method {
      case "create":
        let selected = URL(fileURLWithPath: path, isDirectory: true)
        bookmark = try Self.bookmark(for: selected)
      case "restore":
        guard let value = args["bookmark"] as? FlutterStandardTypedData, !value.data.isEmpty else {
          return Self.accessDenied
        }
        bookmark = value.data
      default:
        return FlutterMethodNotImplemented
      }

      // Verify even a new bookmark before the source and its grant can be saved.
      var stale = false
      let url = try URL(
        resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting],
        relativeTo: nil, bookmarkDataIsStale: &stale)
      guard url.isFileURL, url.path == path, url.startAccessingSecurityScopedResource() else {
        return Self.accessDenied
      }
      let token = UUID().uuidString
      defer {
        if leases[token] == nil { url.stopAccessingSecurityScopedResource() }
      }
      guard let identity = Self.identity(path) else {
        return FlutterError(
          code: "directory_identity_unavailable",
          message: "无法确认媒体目录所在卷或目录身份，请检查挂载状态后重新选择目录。", details: nil)
      }
      // Never renew a stale bookmark or publish a lease for a replacement volume.
      if call.method == "restore", args["expectedIdentity"] as? String != identity {
        return Self.accessDenied
      }
      let current = stale ? try Self.bookmark(for: url) : bookmark
      leases[token] = url
      return ["token": token, "identity": identity, "bookmark": FlutterStandardTypedData(bytes: current)]
    } catch {
      return Self.accessDenied
    }
  }

  private static var accessDenied: FlutterError {
    FlutterError(
      code: "directory_access_denied", message: "目录授权不可用，请检查挂载状态并重新选择目录。", details: nil)
  }

  private static func bookmark(for url: URL) throws -> Data {
    try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
  }

  private static func identity(_ path: String) -> String? {
    // Pin the directory during the volume lookup and reject a concurrent remount or replacement.
    let descriptor = Darwin.open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard descriptor >= 0 else { return nil }
    defer { Darwin.close(descriptor) }
    var opened = stat()
    var current = stat()
    let url = URL(fileURLWithPath: path, isDirectory: true)
    guard fstat(descriptor, &opened) == 0, opened.st_ino != 0,
          access(path, R_OK | X_OK) == 0,
          let uuid = try? url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString,
          !uuid.isEmpty, lstat(path, &current) == 0,
          opened.st_dev == current.st_dev, opened.st_ino == current.st_ino else { return nil }
    return "macos:\(uuid.lowercased()):\(opened.st_ino)"
  }

  deinit {
    for url in leases.values { url.stopAccessingSecurityScopedResource() }
  }
}

private class SubtitleFontsPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "reelnest/subtitle_fonts", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(SubtitleFontsPlugin(), channel: channel)
  }
  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "families" else { result(FlutterMethodNotImplemented); return }
    result(NSFontManager.shared.availableFontFamilies)
  }
}

private class PlaybackSleepPlugin: NSObject, FlutterPlugin {
  private var activity: NSObjectProtocol?
  static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = PlaybackSleepPlugin()
    let channel = FlutterMethodChannel(name: "reelnest/playback_sleep", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(plugin, channel: channel)
  }
  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "setActive" else { result(FlutterMethodNotImplemented); return }
    guard let active = call.arguments as? Bool else {
      result(FlutterError(code: "invalid_argument", message: "Expected boolean", details: nil)); return
    }
    if active, activity == nil {
      activity = ProcessInfo.processInfo.beginActivity(
        options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
        reason: "ReelNest 正在播放视频")
    } else if !active { releaseActivity() }
    result(nil)
  }
  private func releaseActivity() {
    if let activity { ProcessInfo.processInfo.endActivity(activity) }
    activity = nil
  }
  deinit { releaseActivity() }
}

class MainFlutterWindow: NSWindow {
  let documents = DocumentWindows()
  private(set) var isClosing = false

  override func close() {
    isClosing = true
    super.close()
  }

  private let drainedWindows = NSHashTable<NSWindow>.weakObjects()

  @objc private func childWillClose(_ notification: Notification) {
    guard let window = notification.object as? NSWindow else { return }
    NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: window)
    if documents.player === window { documents.player = nil }
    // media_kit 1.2.6 schedules mpv_terminate_destroy five seconds after
    // Player.dispose. Closing the engine earlier cancels that Dart timer.
    // Detach immediately, then let the child isolate finish its own cleanup.
    let drained = drainedWindows.contains(window)
    DispatchQueue.main.async {
      let controller = window.contentViewController
      window.contentViewController = nil
      guard !drained else { return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 5.5) {
        withExtendedLifetime(controller) {}
      }
    }
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    // ContentView.MainWindowToolbarVisibilityGuard.minimumContentSize.
    self.contentMinSize = NSSize(width: 1088, height: 720)
    let contentSize = self.contentRect(forFrameRect: self.frame).size
    self.setContentSize(NSSize(
      width: max(contentSize.width, 1088), height: max(contentSize.height, 720)))

    // desktop_multi_window sends onWindowsChanged during registration and needs a running engine.
    _ = flutterViewController.engine.run(withEntrypoint: nil)
    RegisterGeneratedPlugins(registry: flutterViewController)
    OpenFilesPlugin.register(with: flutterViewController.registrar(forPlugin: "ReelNestOpenFiles"))
    MacosNetworkPlugin.register(with: flutterViewController.registrar(forPlugin: "ReelNestMacosNetwork"))
    EmbyDevicePlugin.register(with: flutterViewController.registrar(forPlugin: "ReelNestEmbyDevice"))
    ExternalPlayerPlugin.register(with: flutterViewController.registrar(forPlugin: "ReelNestExternalPlayer"))
    TransientFileAccessPlugin.register(with: flutterViewController.registrar(forPlugin: "ReelNestTransientFileAccess"))
    DirectoryAccessPlugin.register(with: flutterViewController.registrar(forPlugin: "ReelNestDirectoryAccess"))
    PlaybackSleepPlugin.register(with: flutterViewController.registrar(forPlugin: "ReelNestPlaybackSleep"))
    SubtitleFontsPlugin.register(with: flutterViewController.registrar(forPlugin: "ReelNestSubtitleFonts"))
    FlutterMultiWindowPlugin.setOnWindowCreatedCallback { [weak self] controller in
      if let self, let window = controller.view.window {
        let channel = FlutterMethodChannel(name: "reelnest/player_window", binaryMessenger: controller.engine.binaryMessenger)
        channel.setMethodCallHandler { [weak self, weak window] call, result in
          if call.method == "present", let self, let window, !self.isClosing,
             window.contentViewController != nil, !self.drainedWindows.contains(window) {
            self.documents.player = window
            self.documents.present(window)
            result(nil)
            return
          }
          guard call.method == "drained" else { result(FlutterMethodNotImplemented); return }
          if let window { self?.drainedWindows.add(window) }
          result(nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(childWillClose(_:)),
          name: NSWindow.willCloseNotification, object: window)
      }
      RegisterGeneratedPlugins(registry: controller)
      EmbyDevicePlugin.register(with: controller.registrar(forPlugin: "ReelNestEmbyDevice"))
      ExternalPlayerPlugin.register(with: controller.registrar(forPlugin: "ReelNestExternalPlayer"))
      TransientFileAccessPlugin.register(with: controller.registrar(forPlugin: "ReelNestTransientFileAccess"))
      DirectoryAccessPlugin.register(with: controller.registrar(forPlugin: "ReelNestDirectoryAccess"))
      PlaybackSleepPlugin.register(with: controller.registrar(forPlugin: "ReelNestPlaybackSleep"))
      SubtitleFontsPlugin.register(with: controller.registrar(forPlugin: "ReelNestSubtitleFonts"))
    }

    super.awakeFromNib()
  }
}
