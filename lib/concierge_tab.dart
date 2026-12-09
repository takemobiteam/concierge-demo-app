import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import 'mobi_bridge.dart';
import 'native_auth.dart';
import 'theme.dart';

const String kConciergeUrl = String.fromEnvironment(
  'CONCIERGE_URL',
  defaultValue: 'https://example.com',
);

// Dev toggle: 'remote' loads kConciergeUrl, 'local' loads the bundled
// assets/concierge_demo.html to exercise the MobiBridge message passing
// without depending on a live concierge deployment. Defaults to 'local' so
// the app runs out of the box without any config.
const String kConciergeSource = String.fromEnvironment(
  'CONCIERGE_SOURCE',
  defaultValue: 'local',
);
const String kLocalConciergeAsset = 'assets/concierge_demo.html';
const _local = kConciergeSource == 'local';
const _legacy = bool.fromEnvironment('CONCIERGE_LEGACY_URL_AUTH');
const _externalHostConfig = String.fromEnvironment(
  'CONCIERGE_EXTERNAL_HOSTS',
  defaultValue: 'example.com',
);
final _externalHosts = _externalHostConfig
    .split(',')
    .map((host) => host.trim().toLowerCase())
    .where((host) => host.isNotEmpty)
    .toSet();
const _supportedPages = {'home', 'benefits', 'membership', 'profile', 'cards'};

typedef ExternalUrlLauncher =
    Future<bool> Function(Uri url, {required LaunchMode mode});
typedef BridgeLogger = void Function(String message);

Future<bool> _launchUrl(Uri url, {required LaunchMode mode}) async {
  if (await supportsLaunchMode(mode)) return launchUrl(url, mode: mode);
  // Do not let url_launcher fall back to an external browser.
  const fallback = LaunchMode.inAppWebView;
  if (await supportsLaunchMode(fallback)) return launchUrl(url, mode: fallback);
  return false;
}

/// Opens an allowlisted HTTP(S) URL in the platform’s in-app browser.
@visibleForTesting
Future<void> openExternalUrl(
  Object? rawUrl, {
  Set<String>? externalHosts,
  ExternalUrlLauncher? launcher,
  BridgeLogger? logger,
}) async {
  final log = logger ?? debugPrint;
  final uri = rawUrl is String ? Uri.tryParse(rawUrl) : null;
  final isAllowed =
      uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.hasAuthority &&
      uri.userInfo.isEmpty &&
      (externalHosts ?? _externalHosts).contains(uri.host);

  if (!isAllowed) return;

  try {
    final didLaunch = await (launcher ?? _launchUrl)(
      uri,
      mode: LaunchMode.inAppBrowserView,
    );
    if (!didLaunch) {
      log('[Bridge] failed to open external URL: $uri');
    }
  } catch (error) {
    log('[Bridge] failed to open external URL: $uri ($error)');
  }
}

/// Answers one `AUTH_REQUEST` right away with a fresh `AUTH_CODE`, or stays
/// quiet while the shell is signed out. Never waits on user input: the page
/// shows a retry screen after 10 seconds, but still accepts a late reply.
@visibleForTesting
Future<void> answerAuthRequest(
  NativeAuth auth, {
  required Future<bool> Function(BridgePayload payload) postToPage,
  Future<bool> Function()? isCurrentRequest,
  BridgeLogger? logger,
}) async {
  final log = logger ?? debugPrint;
  final generation = auth.generation;
  if (!auth.isSignedIn) {
    log('[Bridge] ignored AUTH_REQUEST: signed out');
    return;
  }
  if (isCurrentRequest != null && !await isCurrentRequest()) return;
  if (auth.generation != generation) return;
  final String? code;
  try {
    code = await auth.codeForAuthRequest();
  } catch (_) {
    log('[Bridge] failed to get an auth code');
    return;
  }
  if (code == null || code.isEmpty) return;
  if (isCurrentRequest != null && !await isCurrentRequest()) return;
  if (!auth.isSignedIn || auth.generation != generation) return;
  if (await postToPage({'type': 'AUTH_CODE', 'code': code})) {
    // The code is a credential in real deployments, so it isn't logged.
    log('[Bridge] sent AUTH_CODE');
  }
}

/// Parses and dispatches one page-to-app MobiBridge message.
@visibleForTesting
Future<void> dispatchMobiBridgeMessage(
  String message, {
  required Future<void> Function() onAuthRequest,
  required ValueChanged<String> onOpenPage,
  ExternalUrlLauncher? externalUrlLauncher,
  BridgeLogger? logger,
}) async {
  final Object? data;
  try {
    data = jsonDecode(message);
  } on FormatException {
    return;
  }
  if (data is! Map<String, dynamic>) return;

  switch (data['type']) {
    case 'AUTH_REQUEST':
      await onAuthRequest();
    case 'OPEN_PAGE':
      final page = data['page'];
      if (page is String && _supportedPages.contains(page)) onOpenPage(page);
    case 'OPEN_EXTERNAL_URL':
      await openExternalUrl(
        data['url'],
        launcher: externalUrlLauncher,
        logger: logger,
      );
  }
}

/// Hosts AeroBlue’s WebView. NativeAuth owns sign-in and code minting; the
/// outbox holds non-credential messages until Mobi finishes leaving request-auth.
class ConciergeTab extends StatefulWidget {
  final NativeAuth auth;
  final String locale;
  final ValueChanged<String> onOpenPage;

  const ConciergeTab({
    super.key,
    required this.auth,
    required this.locale,
    required this.onOpenPage,
  });

  @override
  State<ConciergeTab> createState() => ConciergeTabState();
}

class ConciergeTabState extends State<ConciergeTab>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  late final WebViewController _controller;
  late final MobiBridgeOutbox _bridge;
  late final Future<bool> _setup;
  MethodChannel? _bridgeEvents;
  bool _bridgeUnavailable = false;
  final _page = MobiPage(
    base: Uri.parse(kConciergeUrl),
    localAsset: _local ? kLocalConciergeAsset : null,
  );
  final _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  int _connectivityVersion = 0;
  int _navigationVersion = 0;
  late String _locale;

  @override
  bool get wantKeepAlive => true;

  Future<bool> reload() => _loadConcierge();

  Future<void> changeLocale(String locale) {
    _locale = locale;
    return _bridge.changeLocale(locale);
  }

  Future<void> logout() => _bridge.signOut();

  Future<void> signIn() async {
    _bridge.signIn();
    await reload();
  }

  Future<void> openPrompt(String prompt) => _bridge.openPrompt(prompt);

  Future<bool> _postToPage(BridgePayload payload) async {
    if (!mounted) return false;
    final wantsAuth = payload['type'] == 'AUTH_CODE';
    final message = jsonEncode(payload);
    // Recheck in the executing document as navigation can race a native call.
    // Bundled file URLs have opaque origins: deliver a local MessageEvent in
    // that trusted document rather than using wildcard postMessage.
    final js = _local
        ? '''
          if (location.protocol !== 'file:' ||
              !decodeURI(location.pathname).endsWith(${jsonEncode('/$kLocalConciergeAsset')}) ||
              (location.hash !== '#chat') !== $wantsAuth) return false;
          window.dispatchEvent(new MessageEvent('message', {
            source: window, origin: location.origin, data: $message
          }));
          '''
        : '''
          const target = ${jsonEncode(_page.base.origin)};
          if (location.origin !== target ||
              (location.pathname.split('/').filter(Boolean).pop() === 'request-auth') !== $wantsAuth) return false;
          window.postMessage($message, target);
          ''';
    try {
      final delivered = await _controller.runJavaScriptReturningResult(
        '(() => { $js return true; })();',
      );
      return delivered == true || delivered == 'true';
    } catch (_) {
      // A document that is being replaced may no longer execute JavaScript.
      return false;
    }
  }

  Future<bool> _loadConcierge({bool initial = false}) async {
    _pageLoading();
    final bridgeInstalled = await _setup;
    if (!mounted) return false;
    if (!bridgeInstalled) {
      if (!_bridgeUnavailable) setState(() => _bridgeUnavailable = true);
      return false;
    }
    if (_local) {
      await _bridge.changeLocale(_locale);
      await _controller.loadFlutterAsset(kLocalConciergeAsset);
    } else {
      final entry = _page.entry(_locale, legacy: initial && _legacy);
      await _controller.loadRequest(entry);
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    _locale = widget.locale;
    _bridge = MobiBridgeOutbox(
      post: _postToPage,
      isSignedIn: () => widget.auth.isSignedIn,
    );
    _controller = WebViewController();
    _setup = _configureWebView();
    unawaited(_loadConcierge(initial: true));
    WidgetsBinding.instance.addObserver(this);
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen((
      results,
    ) {
      _connectivityVersion++;
      _onConnectivity(results);
    });
    unawaited(_checkConnectivity());
  }

  Future<bool> _configureWebView() async {
    final platform = _controller.platform;
    if (kDebugMode && platform is WebKitWebViewController) {
      try {
        await platform.setInspectable(true);
      } on PlatformException catch (error) {
        // Inspection is optional and only available starting with iOS 16.4.
        if (error.code != 'FWFUnsupportedVersionError') rethrow;
      }
    }
    await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await _controller.setBackgroundColor(kBgColor);
    await _controller.setOverScrollMode(WebViewOverScrollMode.never);
    await _controller.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: (request) {
          if (!request.isMainFrame) return NavigationDecision.navigate;
          final uri = Uri.tryParse(request.url);
          if (uri == null || !_page.trusts(uri)) {
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
        onPageStarted: (url) {
          if (!_local || Uri.tryParse(url)?.fragment != 'chat') _pageLoading();
        },
        onPageFinished: (url) => unawaited(_onPageFinished(url)),
        onUrlChange: (change) {
          final uri = Uri.tryParse(change.url ?? '');
          if (uri == null || !_page.trusts(uri)) return;
          if (_page.isRequestAuth(uri)) {
            _bridge.pageLoading();
          } else if (_local) {
            // The bundled page uses a fragment to emulate navigation to chat
            // after installing its chat handlers (no second HTML file).
            unawaited(_onPageFinished(change.url!));
          }
        },
      ),
    );
    if (!mounted) return false;
    final id = switch (platform) {
      AndroidWebViewController() => platform.webViewIdentifier,
      WebKitWebViewController() => platform.webViewIdentifier,
      _ => null,
    };
    if (id == null) return false;
    final events = MethodChannel('mobi_bridge/$id');
    _bridgeEvents = events;
    events.setMethodCallHandler((call) async {
      final arguments = call.arguments;
      if (call.method != 'message' || arguments is! Map) return;
      final sender = arguments['sender'];
      final data = arguments['data'];
      if (sender is String && data is String) {
        await _onBridgeMessage(sender, data);
      }
    });
    try {
      return await const MethodChannel('mobi_bridge').invokeMethod<bool>(
            'install',
            {'id': id, 'origin': _local ? 'file://' : _page.base.origin},
          ) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  void _pageLoading() {
    _navigationVersion++;
    _bridge.pageLoading();
  }

  Future<void> _onPageFinished(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !_page.trusts(uri) || _page.isRequestAuth(uri)) return;
    final navigation = _navigationVersion;
    final current = Uri.tryParse(await _controller.currentUrl() ?? '');
    // Mobi removes the signed-in query marker via history.replaceState.
    // That doesn't replace the document or invalidate its page-finished event.
    if (mounted &&
        navigation == _navigationVersion &&
        current != null &&
        _page.trusts(current) &&
        !_page.isRequestAuth(current) &&
        current.path == uri.path) {
      await _bridge.pageReady();
    }
  }

  Future<void> _onBridgeMessage(String sender, String message) async {
    // The native receiver has already rejected subframes. Check its sender
    // URL/origin separately from the current destination in the WebView.
    if (!mounted || !_page.trusts(Uri.tryParse(sender))) return;
    final navigation = _navigationVersion;
    final uri = Uri.tryParse(await _controller.currentUrl() ?? '');
    if (!mounted || navigation != _navigationVersion || !_page.trusts(uri)) {
      return;
    }
    await dispatchMobiBridgeMessage(
      message,
      onAuthRequest: () => answerAuthRequest(
        widget.auth,
        isCurrentRequest: () async {
          final current = Uri.tryParse(await _controller.currentUrl() ?? '');
          return mounted &&
              navigation == _navigationVersion &&
              current == uri &&
              _page.accepts(current, credential: true);
        },
        postToPage: _postToPage,
      ),
      onOpenPage: widget.onOpenPage,
    );
  }

  Future<void> _checkConnectivity() async {
    final version = _connectivityVersion;
    final List<ConnectivityResult> results;
    try {
      results = await _connectivity.checkConnectivity().timeout(
        const Duration(seconds: 3),
      );
    } on Exception {
      if (mounted && version == _connectivityVersion) {
        await _bridge.assumeOfflineIfUnknown();
      }
      return;
    }
    if (version == _connectivityVersion) _onConnectivity(results);
  }

  void _onConnectivity(List<ConnectivityResult> results) {
    if (!mounted) return;
    unawaited(
      _bridge.observeConnectivity(
        results.any((result) => result != ConnectivityResult.none),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_checkConnectivity());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _bridgeEvents?.setMethodCallHandler(null);
    unawaited(_connectivitySubscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_bridgeUnavailable) {
      return const Center(
        child: Text('MobiBridge is unavailable on this WebView.'),
      );
    }
    return WebViewWidget(controller: _controller);
  }
}
