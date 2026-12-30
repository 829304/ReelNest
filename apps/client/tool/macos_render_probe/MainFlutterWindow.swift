import Cocoa
import FlutterMacOS
import media_kit_video

private func logProbe(_ line: String) {
  FileHandle.standardError.write(Data("PROBE \(line)\n".utf8))
}

// Immutable pixel buffers are retained across raster-thread reads.
private final class SampleTexture: NSObject, FlutterTexture {
  private let lock = NSLock()
  private var buffer: CVPixelBuffer?
  private var reads = 0
  func update(_ width: Int, _ height: Int) {
    var next: CVPixelBuffer?
    let attrs = [kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary]
    precondition(CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA,
      attrs as CFDictionary, &next) == kCVReturnSuccess)
    let image = next!
    CVPixelBufferLockBaseAddress(image, [])
    memset(CVPixelBufferGetBaseAddress(image), 0xff, CVPixelBufferGetDataSize(image))
    CVPixelBufferUnlockBaseAddress(image, [])
    lock.lock()
    buffer = image
    lock.unlock()
  }
  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    reads += 1
    return buffer.map { Unmanaged.passRetained($0) }
  }
  func count() -> Int {
    lock.lock()
    defer { lock.unlock() }
    return reads
  }
}

class MainFlutterWindow: NSWindow {
  private var child: NSWindow?
  private var round = 0
  private let env = ProcessInfo.processInfo.environment
  private var mode: String { env["PROBE_MODE"] ?? "flutter" }
  private var resize: String { env["PROBE_RESIZE"] ?? "burst" }

  override func awakeFromNib() {
    if let policy = env["PROBE_CACHE"], ["model", "verify", "guard", "observe"].contains(policy) {
      BufferProbe.install(policy)
    }
    let root = FlutterViewController()
    contentViewController = root
    setContentSize(NSSize(width: 880, height: 540))
    _ = root.engine.run(withEntrypoint: nil)
    super.awakeFromNib()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.openChild() }
  }

  private func openChild() {
    round += 1
    let number = round
    logProbe("round=\(number) mode=\(mode) resize=\(resize)")
    let project = FlutterDartProject()
    project.dartEntrypointArguments = ["probe", mode]
    let controller = FlutterViewController(project: project)
    let window = NSWindow(contentRect: NSRect(x: 10, y: 10, width: 800, height: 600),
      styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
    child = window
    window.isReleasedWhenClosed = false
    window.contentViewController = controller
    if mode == "video" {
      MediaKitVideoPlugin.register(with: controller.registrar(forPlugin: "MediaKitVideoPlugin"))
    }
    let registry = controller.registrar(forPlugin: "RenderProbe").textures
    let channel = FlutterMethodChannel(name: "probe", binaryMessenger: controller.engine.binaryMessenger)
    var texture: SampleTexture?
    var textureID: Int64 = -1
    channel.setMethodCallHandler { [weak self, weak window] call, result in
      guard let self, let window, self.child === window else { return }
      switch call.method {
      case "texture":
        let sample = SampleTexture()
        sample.update(160, 90)
        texture = sample
        textureID = registry.register(sample)
        registry.textureFrameAvailable(textureID)
        result(textureID)
      case "ready":
        result(nil)
        self.exercise(window, channel, texture, registry, textureID)
      case "done":
        let reads = texture?.count() ?? 0
        logProbe("done=\(number) samples=\(reads) \(call.arguments ?? "-")")
        if textureID >= 0 {
          registry.unregisterTexture(textureID)
          if reads == 0 { exit(4) }
        }
        result(nil)
        DispatchQueue.main.async { self.closeChild(window) }
      default: result(FlutterMethodNotImplemented)
      }
    }
    window.title = "RenderProbe · \(mode)"
    window.setContentSize(NSSize(width: 1120, height: 630))
    if resize == "aspect" { window.contentAspectRatio = NSSize(width: 16, height: 9) }
    window.center()
    window.makeKeyAndOrderFront(nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak window] in
      if let window, self.child === window { logProbe("timeout"); exit(3) }
    }
  }

  private func exercise(_ window: NSWindow, _ channel: FlutterMethodChannel,
                        _ texture: SampleTexture?, _ registry: FlutterTextureRegistry, _ id: Int64) {
    let widths = resize == "alternate"
      ? (0..<42).map { $0 % 3 == 1 ? 2026 : 1120 }
      : [1120, 1351, 1585, 1813, 2026, 2025, 1120, 2026]
    for (index, width) in widths.enumerated() {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.10 + Double(index) * 0.016) {
        guard self.child === window else { return }
        if index == 4 {
          texture?.update(1120, 630)
        }
        if texture != nil { registry.textureFrameAvailable(id) }
        if ["burst", "alternate"].contains(self.resize) {
          window.setContentSize(NSSize(width: CGFloat(width), height: CGFloat(width) * 9 / 16))
        }
        let pixels = window.contentView!.convertToBacking(window.contentView!.bounds).size
        logProbe("step=\(index) pixels=\(pixels)")
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
      channel.invokeMethod("finish", arguments: nil)
    }
  }

  private func closeChild(_ window: NSWindow) {
    let controller = window.contentViewController
    window.close()
    window.contentViewController = nil
    child = nil
    let delay = ["video", "decode"].contains(mode) ? 5.5 : 0.1
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { withExtendedLifetime(controller) {} }
    if round < (Int(env["PROBE_ROUNDS"] ?? "") ?? 3) {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.openChild() }
    } else {
      DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.2) { logProbe("passed"); exit(0) }
    }
  }
}

// Probe-only inspection of the pinned macOS engine. Never link this
// file into the product. Returning nil uses the engine's normal cache miss.
private enum BufferProbe {
  typealias Read = @convention(c) (AnyObject, Selector, CGSize) -> Unmanaged<AnyObject>?
  typealias Size = @convention(c) (AnyObject, Selector) -> CGSize
  private final class FakeSurface: NSObject {
    @objc let size: CGSize
    @objc var isInUse = false
    init(_ size: CGSize) { self.size = size }
  }
  static func install(_ policy: String) {
    let selector = NSSelectorFromString("removeSurfaceForSize:")
    let sizeKey = NSSelectorFromString("size")
    guard let cache = NSClassFromString("FlutterBackBufferCache") as? NSObject.Type,
          let surface = NSClassFromString("FlutterSurface"),
          let getter = class_getInstanceMethod(surface, sizeKey),
          let method = class_getInstanceMethod(cache, selector) else {
      logProbe("unsupported engine"); exit(6)
    }
    let read = unsafeBitCast(method_getImplementation(method), to: Read.self)
    if policy == "model" || policy == "verify" {
      let instance = cache.init()
      let a = FakeSurface(CGSize(width: 1120, height: 630))
      let b = FakeSurface(CGSize(width: 2026, height: 1140))
      let put = NSSelectorFromString("returnSurfaces:")
      _ = instance.perform(put, with: [a])
      _ = instance.perform(put, with: [b])
      let selected = read(instance, selector, a.size)?.takeUnretainedValue() as? FakeSurface
      logProbe("model requested=\(a.size) selected=\(String(describing: selected?.size))")
      if policy == "model" { exit(selected === b ? 0 : 7) }
      guard selected === a else { exit(7) }
      a.isInUse = true
      _ = instance.perform(put, with: [a])
      _ = instance.perform(put, with: [b])
      guard read(instance, selector, a.size) == nil else { exit(8) }
      a.isInUse = false
      guard read(instance, selector, a.size)?.takeUnretainedValue() === a,
            read(instance, selector, b.size) == nil else { exit(9) }
      logProbe("verified mixed sizes, busy buffer, reuse and miss")
      exit(0)
    }
    let getSize = unsafeBitCast(method_getImplementation(getter), to: Size.self)
    let check: @convention(block) (AnyObject, CGSize) -> AnyObject? = { owner, wanted in
      guard let value = read(owner, selector, wanted)?.takeUnretainedValue() else { return nil }
      let actual = getSize(value, sizeKey)
      if actual != wanted {
        logProbe("mismatch requested=\(wanted) actual=\(actual) policy=\(policy)")
        if policy == "guard" { return nil }
      }
      return value
    }
    method_setImplementation(method, imp_implementationWithBlock(check))
    logProbe("cache=\(policy)")
  }
}
