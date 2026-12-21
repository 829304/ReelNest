import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  static var pendingOpenFiles: [[String: Any]] = []

  override func application(_ application: NSApplication, open urls: [URL]) {
    enqueueOpenFiles(urls)
  }

  // Match AppState.playExternalFiles: one file per Finder request.
  private func enqueueOpenFiles(_ urls: [URL]) {
    guard let url = urls.first(where: \.isFileURL) else { return }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    var event: [String: Any] = ["path": url.standardizedFileURL.path]
    if let data = try? url.bookmarkData(
      options: [.withSecurityScope],
      includingResourceValuesForKeys: nil,
      relativeTo: nil
    ) {
      event["bookmark"] = FlutterStandardTypedData(bytes: data)
    }
    Self.pendingOpenFiles.append(event)
    NotificationCenter.default.post(name: .reelnestOpenFiles, object: nil)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    // AppKit also asks when the last visible window is ordered out.
    return (mainFlutterWindow as? MainFlutterWindow)?.isClosing ?? true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}

extension Notification.Name {
  static let reelnestOpenFiles = Notification.Name("reelnest.openFiles")
}
