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
    try FileManager.default.removeItem(at: directory)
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
    XCTAssertTrue(invoke(player, "restore", ["path": wrong, "bookmark": bookmark]) is FlutterError)
    let restored = try XCTUnwrap(
      invoke(player, "restore", ["path": path, "bookmark": bookmark]) as? [String: Any])
    XCTAssertEqual(restored["identity"] as? String, identity)
    let playerToken = try XCTUnwrap(restored["token"] as? String)
    XCTAssertNotEqual(token, playerToken)
    XCTAssertNil(invoke(player, "release", ["token": playerToken]))
  }
}
