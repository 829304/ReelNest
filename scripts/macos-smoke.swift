import AppKit

// Only launch and terminate the temporary copy created by macos-release.py.
guard CommandLine.arguments.count == 3 else { exit(2) }
let url = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
let id = CommandLine.arguments[2]
guard id == "io.github.user829304.reelnest.qa.releasesmoke",
      url.lastPathComponent == "ReelNestSmoke.app",
      Bundle(url: url)?.bundleIdentifier == id,
      NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else {
  print("Invalid smoke copy or an earlier smoke process is still running")
  exit(3)
}
let config = NSWorkspace.OpenConfiguration()
config.activates = false
config.createsNewApplicationInstance = true
NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
  guard let app, app.bundleIdentifier == id,
        app.bundleURL?.resolvingSymlinksInPath().path == url.path else {
    print("Smoke launch failed", error?.localizedDescription ?? "Unexpected application")
    exit(4)
  }
  DispatchQueue.main.asyncAfter(deadline: .now() + 7) {
    let ready = app.isFinishedLaunching && !app.isTerminated
    guard !app.isTerminated, app.terminate() else { exit(5) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
      guard ready, app.isTerminated else { exit(6) }
      print("Isolated Release launched, stayed alive for 7 seconds and terminated.")
      exit(0)
    }
  }
}
RunLoop.main.run()
