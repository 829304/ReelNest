import Cocoa
import FlutterMacOS
import XCTest
@testable import ReelNest

final class RunnerTests: XCTestCase {
  private var directory: URL!

  override func setUpWithError() throws {
    directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
  }

  override func tearDownWithError() throws {
    AppDelegate.pendingOpenFiles.removeAll()
    try FileManager.default.removeItem(at: directory)
  }

  func testFinderOpensFirstFilePerRequestInOrder() throws {
    let first = directory.appendingPathComponent("first.mp4")
    let second = directory.appendingPathComponent("second.mkv")
    try Data([1]).write(to: first)
    try Data([2]).write(to: second)

    let delegate = AppDelegate()
    delegate.application(NSApplication.shared, open: [second, first])

    delegate.application(NSApplication.shared, open: [first])
    XCTAssertEqual(
      AppDelegate.pendingOpenFiles.compactMap { $0["path"] as? String },
      [second.standardizedFileURL.path, first.standardizedFileURL.path]
    )
    XCTAssertTrue(
      AppDelegate.pendingOpenFiles.allSatisfy { $0["bookmark"] is FlutterStandardTypedData }
    )
  }

  @MainActor
  func testFinderPresentsPlayerAndAttachesErrorToVisibleWindow() throws {
    let main = NSWindow(contentRect: NSMakeRect(0, 0, 320, 180), styleMask: [.titled], backing: .buffered, defer: false)
    let player = NSWindow(contentRect: main.frame, styleMask: [.titled, .miniaturizable], backing: .buffered, defer: false)
    defer { player.orderOut(nil); main.orderOut(nil) }
    let windows = DocumentWindows()
    windows.player = player
    windows.present(player)
    player.miniaturize(nil)
    windows.present(main)
    windows.present(player)
    XCTAssertFalse(player.isMiniaturized)
    XCTAssertTrue(player.isVisible)
    for host in [player, main] {
      let dismissed = expectation(description: "dismiss")
      windows.showError("无法读取视频文件", main: main) { dismissed.fulfill() }
      let sheet = try XCTUnwrap(host.attachedSheet)
      XCTAssertTrue(sheet.isVisible)
      host.endSheet(sheet)
      wait(for: [dismissed], timeout: 5)
      host.orderOut(nil)
    }
  }

  func testFinderBookmarkRejectsMovedFileAndAllowsReselection() throws {
    let original = directory.appendingPathComponent("原 视频.mkv")
    let moved = directory.appendingPathComponent("新 视频.mkv")
    try Data([1]).write(to: original)
    let plugin = TransientFileAccessPlugin()
    func call(_ method: String, _ args: [String: Any]) -> Any? {
      var reply: Any?
      plugin.handle(FlutterMethodCall(methodName: method, arguments: args)) { reply = $0 }
      return reply
    }
    func select(_ url: URL) throws -> FlutterStandardTypedData {
      let grant = try XCTUnwrap(call("acquire", ["path": url.path]) as? [String: Any])
      let token = try XCTUnwrap(grant["token"] as? String)
      XCTAssertNil(call("release", ["token": token]))
      return try XCTUnwrap(grant["bookmark"] as? FlutterStandardTypedData)
    }
    let saved = try select(original)
    try FileManager.default.moveItem(at: original, to: moved)
    try Data([2]).write(to: original)
    for invalid in [saved, FlutterStandardTypedData(bytes: Data([1, 2]))] {
      let error = call("acquire", ["path": original.path, "bookmark": invalid]) as? FlutterError
      XCTAssertEqual(error?.code, "file_access_denied")
    }
    let fresh = try select(moved)
    let restored = try XCTUnwrap(
      call("acquire", ["path": moved.path, "bookmark": fresh]) as? [String: Any])
    XCTAssertNil(call("release", ["token": try XCTUnwrap(restored["token"] as? String)]))
  }

  private func invoke(
    _ plugin: DirectoryAccessPlugin, _ method: String, _ arguments: [String: Any]
  ) -> Any? {
    let completed = expectation(description: method)
    var reply: Any?
    plugin.handle(FlutterMethodCall(methodName: method, arguments: arguments)) { value in
      XCTAssertTrue(Thread.isMainThread)
      reply = value
      completed.fulfill()
    }
    wait(for: [completed], timeout: 10)
    return reply
  }

  func testIdentityRejectsFilesLinksAndReplacedDirectories() throws {
    let plugin = DirectoryAccessPlugin()
    let folder = directory.appendingPathComponent("媒体", isDirectory: true)
    let moved = directory.appendingPathComponent("原目录", isDirectory: true)
    let file = directory.appendingPathComponent("file.txt")
    let manager = FileManager.default
    try Data().write(to: file)
    XCTAssertNil(invoke(plugin, "identity", ["path": file.path]))
    XCTAssertNil(invoke(plugin, "identity", ["path": folder.path]))
    try manager.createDirectory(at: folder, withIntermediateDirectories: false)
    let first = try XCTUnwrap(invoke(plugin, "identity", ["path": folder.path]) as? String)
    try manager.moveItem(at: folder, to: moved)
    try manager.createSymbolicLink(at: folder, withDestinationURL: moved)
    XCTAssertNil(invoke(plugin, "identity", ["path": folder.path]))
    try manager.removeItem(at: folder)
    try manager.createDirectory(at: folder, withIntermediateDirectories: false)
    let second = try XCTUnwrap(invoke(plugin, "identity", ["path": folder.path]) as? String)
    XCTAssertNotEqual(first, second)
  }

  func testMissingOrDamagedBookmarkCannotRestoreReadableDirectory() {
    let plugin = DirectoryAccessPlugin()
    let path = directory.path
    let invalid = FlutterStandardTypedData(bytes: Data([0, 1, 2]))
    XCTAssertTrue(invoke(plugin, "restore", ["path": path]) is FlutterError)
    XCTAssertTrue(invoke(plugin, "restore", ["path": path, "bookmark": invalid]) is FlutterError)
  }

  func testBookmarkRestoresInAnotherEngineOnlyAtOriginalPath() throws {
    let main = DirectoryAccessPlugin()
    let player = DirectoryAccessPlugin()
    let path = directory.path
    let grant = try XCTUnwrap(invoke(main, "create", ["path": path]) as? [String: Any])
    let token = try XCTUnwrap(grant["token"] as? String)
    let bookmark = try XCTUnwrap(grant["bookmark"] as? FlutterStandardTypedData)
    let identity = try XCTUnwrap(grant["identity"] as? String)
    XCTAssertNil(invoke(main, "release", ["token": token]))
    XCTAssertNil(invoke(main, "release", ["token": token]))
    let wrong = directory.deletingLastPathComponent().path
    XCTAssertTrue(invoke(player, "restore", ["path": wrong, "bookmark": bookmark, "expectedIdentity": identity]) is FlutterError)
    var request: [String: Any] = ["path": path, "bookmark": bookmark]
    XCTAssertTrue(invoke(player, "restore", request) is FlutterError)
    request["expectedIdentity"] = "macos:replacement:1"
    XCTAssertTrue(invoke(player, "restore", request) is FlutterError)
    request["expectedIdentity"] = identity
    let restored = try XCTUnwrap(invoke(player, "restore", request) as? [String: Any])
    XCTAssertEqual(restored["identity"] as? String, identity)
    let playerToken = try XCTUnwrap(restored["token"] as? String)
    XCTAssertNotEqual(token, playerToken)
    XCTAssertNil(invoke(player, "release", ["token": playerToken]))
  }
}
