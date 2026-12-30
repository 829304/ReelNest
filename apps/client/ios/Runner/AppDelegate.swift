import AVFoundation
import Flutter
import Photos
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var playbackSleepChannel: FlutterMethodChannel?
  private var playbackAudioChannel: FlutterMethodChannel?
  private var subtitleFontsChannel: FlutterMethodChannel?
  private var shareChannel: FlutterMethodChannel?
  private var externalLinksChannel: FlutterMethodChannel?
  private var screenshotsChannel: FlutterMethodChannel?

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

    // Activate the movie-playback audio session only while a session is
    // actually producing audio. Together with UIBackgroundModes audio this
    // lets remote video keep playing sound after the app is backgrounded;
    // deactivating on pause/close returns audio focus to other apps.
    let audio = FlutterMethodChannel(
      name: "reelnest/playback_audio",
      binaryMessenger: messenger
    )
    audio.setMethodCallHandler { call, result in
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
      do {
        try AVAudioSession.sharedInstance().setActive(
          active,
          options: active ? [] : [.notifyOthersOnDeactivation]
        )
        result(nil)
      } catch {
        result(
          FlutterError(
            code: "audio_session",
            message: error.localizedDescription,
            details: nil
          )
        )
      }
    }
    playbackAudioChannel = audio
    let session = AVAudioSession.sharedInstance()
    NotificationCenter.default.addObserver(
      forName: AVAudioSession.interruptionNotification,
      object: session,
      queue: .main
    ) { [weak self] notification in
      guard
        let rawType =
          (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue,
        let type = AVAudioSession.InterruptionType(rawValue: rawType)
      else { return }
      let rawOptions =
        (notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? NSNumber)?.uintValue ?? 0
      let shouldResume = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
        .contains(.shouldResume)
      self?.playbackAudioChannel?.invokeMethod(
        "interruption",
        arguments: ["began": type == .began, "shouldResume": shouldResume]
      )
    }
    NotificationCenter.default.addObserver(
      forName: AVAudioSession.routeChangeNotification,
      object: session,
      queue: .main
    ) { [weak self] notification in
      guard
        let rawReason =
          (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?.uintValue,
        let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason),
        reason == .oldDeviceUnavailable
      else { return }
      self?.playbackAudioChannel?.invokeMethod(
        "routeChange",
        arguments: ["reason": "oldDeviceUnavailable"]
      )
    }
    NotificationCenter.default.addObserver(
      forName: AVAudioSession.mediaServicesWereResetNotification,
      object: session,
      queue: .main
    ) { [weak self] _ in
      self?.playbackAudioChannel?.invokeMethod("mediaServicesReset", arguments: nil)
    }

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

    let share = FlutterMethodChannel(
      name: "reelnest/share",
      binaryMessenger: messenger
    )
    share.setMethodCallHandler { [weak self] call, result in
      guard call.method == "shareText" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let arguments = call.arguments as? [String: Any],
        let text = arguments["text"] as? String,
        !text.isEmpty
      else {
        result(
          FlutterError(
            code: "invalid_argument",
            message: "Expected non-empty text",
            details: nil
          )
        )
        return
      }
      DispatchQueue.main.async {
        guard let top = Self.topViewController() else {
          result(
            FlutterError(
              code: "unavailable",
              message: "Unable to present share sheet",
              details: nil
            )
          )
          return
        }
        let activity = UIActivityViewController(
          activityItems: [text],
          applicationActivities: nil
        )
        if let popover = activity.popoverPresentationController {
          popover.sourceView = top.view
          popover.sourceRect = CGRect(
            x: top.view.bounds.midX,
            y: top.view.bounds.midY,
            width: 1,
            height: 1
          )
          popover.permittedArrowDirections = []
        }
        top.present(activity, animated: true) {
          result(nil)
        }
      }
    }
    shareChannel = share

    let screenshots = FlutterMethodChannel(
      name: "reelnest/screenshots",
      binaryMessenger: messenger
    )
    screenshots.setMethodCallHandler { call, result in
      guard call.method == "saveToPhotos" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let typed = call.arguments as? FlutterStandardTypedData,
        let image = UIImage(data: typed.data)
      else {
        result(
          FlutterError(
            code: "invalid_argument",
            message: "Expected valid PNG image data",
            details: nil
          )
        )
        return
      }
      PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
        guard status == .authorized || status == .limited else {
          DispatchQueue.main.async {
            result(
              FlutterError(
                code: "permission",
                message: "Photo library add permission denied",
                details: nil
              )
            )
          }
          return
        }
        PHPhotoLibrary.shared().performChanges({
          PHAssetChangeRequest.creationRequestForAsset(from: image)
        }) { success, _ in
          DispatchQueue.main.async {
            if success {
              result(true)
            } else {
              result(
                FlutterError(
                  code: "save_failed",
                  message: "Unable to save screenshot",
                  details: nil
                )
              )
            }
          }
        }
      }
    }
    screenshotsChannel = screenshots

    let links = FlutterMethodChannel(
      name: "reelnest/external_links",
      binaryMessenger: messenger
    )
    links.setMethodCallHandler { call, result in
      guard call.method == "open" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let raw = call.arguments as? String,
        let url = URL(string: raw),
        let scheme = url.scheme?.lowercased(),
        scheme == "https" || scheme == "http",
        url.host != nil,
        url.user == nil
      else {
        result(
          FlutterError(
            code: "invalid_argument",
            message: "Invalid external link",
            details: nil
          )
        )
        return
      }
      DispatchQueue.main.async {
        UIApplication.shared.open(url, options: [:]) { success in
          result(success)
        }
      }
    }
    externalLinksChannel = links
  }

  /// Flutter uses the UIScene lifecycle, so the AppDelegate window is often
  /// nil. Resolve the active scene window and its top-most view controller.
  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap {
      $0 as? UIWindowScene
    }
    let windows = scenes.flatMap { $0.windows }
    let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }
}
