package com.example.concierge_demo_app

import androidx.webkit.WebMessageCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "mobi_bridge").setMethodCallHandler { call, result ->
            if (call.method != "install") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val id = call.argument<Number>("id")?.toLong()
            val origin = call.argument<String>("origin")
            val view = id?.let { WebViewFlutterAndroidExternalApi.getWebView(flutterEngine, it) }
            if (view == null || origin == null ||
                !WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)
            ) {
                result.success(false)
                return@setMethodCallHandler
            }

            val events = MethodChannel(messenger, "mobi_bridge/$id")
            // WebView injects this object at document start only at allowed origins.
            // Unlike JavascriptInterface, the listener identifies the sending frame.
            try {
                WebViewCompat.addWebMessageListener(view, "MobiBridge", setOf(origin)) {
                    webView, message, sourceOrigin, isMainFrame, _ ->
                    if (isMainFrame && message.type == WebMessageCompat.TYPE_STRING) {
                        // file:// is an opaque origin. The listener already limits
                        // it to file pages; Dart verifies the current asset path.
                        val sender = if (origin == "file://") webView.url else sourceOrigin.toString()
                        events.invokeMethod("message", mapOf("sender" to sender, "data" to message.data))
                    }
                }
                result.success(true)
            } catch (_: IllegalArgumentException) {
                result.success(false)
            }
        }
    }
}
