import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var initialized = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool { return super.application(application, didFinishLaunchingWithOptions: launchOptions) }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    let methods = FlutterMethodChannel(name: "ailab_mnn/native", binaryMessenger: messenger)
    methods.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "capabilities": result(["llm": false, "asr": false, "tts": false, "live2d": false, "reason": "native SDK/model not installed"])
      case "initialize", "generate": result(FlutterError(code: "NATIVE_NOT_INSTALLED", message: "Place native MNN/Cubism modules and local models first.", details: nil))
      case "interrupt", "dispose": self?.initialized = false; result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
    let events = FlutterEventChannel(name: "ailab_mnn/events", binaryMessenger: messenger)
    events.setStreamHandler(OfflineEventStream())
  }
}

private final class OfflineEventStream: NSObject, FlutterStreamHandler {
  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? { return nil }
  func onCancel(withArguments arguments: Any?) -> FlutterError? { return nil }
}
