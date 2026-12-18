import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var playbackSleepChannel: FlutterMethodChannel?
  private var subtitleFontsChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // The player uses a movie-playback audio session so video audio ignores
    // the ring/silent switch and routes like a media app. Activation happens
    // only when playback actually starts.
    do {
      try AVAudioSession.sharedInstance().setCategory(
        .playback,
        mode: .moviePlayback
      )
    } catch {
      // Keep launching with the system default session; playback still works.
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()

    let sleep = FlutterMethodChannel(
      name: "reelnest/playback_sleep",
      binaryMessenger: messenger
    )
    sleep.setMethodCallHandler { call, result in
      guard call.method == "setActive" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let active = call.arguments as? Bool else {
        result(
          FlutterError(
            code: "invalid_argument",
            message: "Expected boolean",
            details: nil
          )
        )
        return
      }
      UIApplication.shared.isIdleTimerDisabled = active
      result(nil)
    }
    playbackSleepChannel = sleep

    let fonts = FlutterMethodChannel(
      name: "reelnest/subtitle_fonts",
      binaryMessenger: messenger
    )
    fonts.setMethodCallHandler { call, result in
      guard call.method == "families" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(UIFont.familyNames)
    }
    subtitleFontsChannel = fonts
  }
}
