import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let watchChannel = FlutterMethodChannel(
      name: "vidlooma/watch",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    watchChannel.setMethodCallHandler { call, result in
      guard call.method == "open" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let args = call.arguments as? [String: String],
            let raw = args["uri"],
            let parts = URLComponents(string: raw),
            parts.scheme == "https",
            parts.host == "vidlooma.onrender.com",
            parts.user == nil, parts.password == nil, parts.port == nil,
            parts.query == nil, parts.fragment == nil,
            parts.percentEncodedPath.range(
              of: #"^/[sv]/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$"#,
              options: .regularExpression
            ) != nil,
            let url = parts.url else {
        result(FlutterError(code: "link", message: "Enter a valid VidLooma watch link.", details: nil))
        return
      }
      UIApplication.shared.open(url, options: [:]) { opened in
        if opened {
          result(nil)
        } else {
          result(FlutterError(code: "browser", message: "No browser could open the watch link.", details: nil))
        }
      }
    }
  }
}
