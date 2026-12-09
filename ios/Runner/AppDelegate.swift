import Flutter
import UIKit
import WebKit
import webview_flutter_wkwebview

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    let registry = engineBridge.pluginRegistry
    GeneratedPluginRegistrant.register(with: registry)
    guard let registrar = registry.registrar(forPlugin: "MobiBridge") else { return }
    let messenger = registrar.messenger()
    FlutterMethodChannel(name: "mobi_bridge", binaryMessenger: messenger)
      .setMethodCallHandler { [weak registry] call, result in
        guard call.method == "install" else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard let registry,
          let args = call.arguments as? [String: Any],
          let id = args["id"] as? NSNumber,
          let view = FWFWebViewFlutterWKWebViewExternalAPI.webView(
            forIdentifier: id.int64Value, withPluginRegistry: registry
          )
        else {
          result(false)
          return
        }
        let events = FlutterMethodChannel(
          name: "mobi_bridge/\(id.int64Value)", binaryMessenger: messenger
        )
        let controller = view.configuration.userContentController
        controller.add(MobiBridgeReceiver(events: events), name: "MobiBridge")
        controller.addUserScript(WKUserScript(
          source: "window.MobiBridge = window.webkit.messageHandlers.MobiBridge;",
          injectionTime: .atDocumentStart,
          forMainFrameOnly: true
        ))
        result(true)
      }
  }
}

private final class MobiBridgeReceiver: NSObject, WKScriptMessageHandler {
  let events: FlutterMethodChannel

  init(events: FlutterMethodChannel) {
    self.events = events
  }

  func userContentController(
    _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    // The WKWebView fallback is visible in subframes even when the alias is not.
    guard message.frameInfo.isMainFrame,
      let sender = message.frameInfo.request.url?.absoluteString,
      let data = message.body as? String
    else { return }
    events.invokeMethod("message", arguments: ["sender": sender, "data": data])
  }
}
