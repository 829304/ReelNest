import FlutterMacOS

// Child engines are single-use. In Flutter 3.52 beta the text input plugin
// unregisters in dealloc, after the engine's weak messenger relay has expired.
// Own the registration token, release it before shutdown, and make just that
// token's second cleanup idempotent. Do not change normal plugin messaging.
final class ReelNestPlayerEngine: FlutterEngine {
  private var initializing = true
  private var startupMessenger: StartupMessenger?

  override init(name: String, project: FlutterDartProject?, allowHeadlessExecution: Bool) {
    super.init(name: name, project: project, allowHeadlessExecution: allowHeadlessExecution)
    initializing = false
  }

  override var binaryMessenger: FlutterBinaryMessenger {
    guard initializing else { return super.binaryMessenger }
    if let startupMessenger { return startupMessenger }
    let messenger = StartupMessenger(super.binaryMessenger)
    startupMessenger = messenger
    return messenger
  }

  // The runner clears the implicit view after media_kit drains. Do not
  // override shutDownEngine: Flutter also calls it from its own dealloc.
  override var viewController: FlutterViewController? {
    willSet {
      if newValue == nil && super.viewController != nil {
        startupMessenger?.retireTextInput()
      }
    }
  }
}

private final class StartupMessenger: NSObject, FlutterBinaryMessenger {
  private let relay: FlutterBinaryMessenger
  private var textInput: FlutterBinaryMessengerConnection?
  private var retired: FlutterBinaryMessengerConnection?

  init(_ relay: FlutterBinaryMessenger) { self.relay = relay }

  func send(onChannel channel: String, message: Data?) {
    relay.send(onChannel: channel, message: message)
  }

  func send(onChannel channel: String, message: Data?, binaryReply callback: FlutterBinaryReply?) {
    relay.send(onChannel: channel, message: message, binaryReply: callback)
  }

  func setMessageHandlerOnChannel(_ channel: String, binaryMessageHandler handler: FlutterBinaryMessageHandler?) -> FlutterBinaryMessengerConnection {
    let token = relay.setMessageHandlerOnChannel(channel, binaryMessageHandler: handler)
    if channel == "flutter/textinput" && handler != nil && token > 0 { textInput = token }
    return token
  }

  func cleanUpConnection(_ token: FlutterBinaryMessengerConnection) {
    guard token != retired else { return }
    if textInput == token { textInput = nil }
    relay.cleanUpConnection(token)
  }

  func retireTextInput() {
    guard let token = textInput else { return }
    textInput = nil
    retired = token
    relay.cleanUpConnection(token)
  }
}
