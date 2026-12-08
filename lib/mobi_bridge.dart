typedef BridgePayload = Map<String, Object>;

class MobiBridgeOutbox {
  MobiBridgeOutbox({required this.post, required this.isSignedIn});

  final Future<bool> Function(BridgePayload) post;
  final _pending = <BridgePayload>[];
  bool _ready = false;
  bool _draining = false;
  int _navigation = 0;
  final bool Function() isSignedIn;
  bool _logoutPending = false;
  int _logoutGeneration = 0;
  bool? _online;
  bool? _lastSentOnline;

  void pageLoading() {
    _ready = false;
    _navigation++;
    _lastSentOnline = null;
  }

  Future<void> pageReady() {
    _ready = true;
    return _flush();
  }

  Future<void> signOut() {
    _logoutPending = true;
    _logoutGeneration++;
    _pending.removeWhere((message) => message['type'] == 'OPEN_PROMPT');
    return _flush();
  }

  void signIn() {
    _logoutPending = false;
  }

  Future<void> changeLocale(String locale) {
    _pending.removeWhere((message) => message['type'] == 'CHANGE_LOCALE');
    _pending.add({'type': 'CHANGE_LOCALE', 'locale': locale});
    return _flush();
  }

  Future<void> openPrompt(String prompt) {
    if (isSignedIn()) _pending.add({'type': 'OPEN_PROMPT', 'prompt': prompt});
    return _flush();
  }

  Future<void> observeConnectivity(bool online) {
    _online = online;
    return _flush();
  }

  Future<void> assumeOfflineIfUnknown() {
    _online ??= false;
    return _flush();
  }

  Future<void> _flush() async {
    if (!_ready || _draining) return;
    _draining = true;
    try {
      while (_ready) {
        final navigation = _navigation;
        if (_logoutPending) {
          final generation = _logoutGeneration;
          final sent = await post({'type': 'LOGOUT'});
          if (generation != _logoutGeneration || !_logoutPending) continue;
          if (!sent && navigation == _navigation) break;
          if (sent && !isSignedIn()) {
            _logoutPending = false;
            if (navigation == _navigation) pageLoading();
          }
          continue;
        }
        if (!isSignedIn()) break;
        // A new document starts with its own default connection state.
        // Initialize it before sending any queued prompt.
        final online = _online;
        if (online == null) break;
        if (online != _lastSentOnline) {
          final sent = await post({
            'type': 'CONNECTIVITY_CHANGE',
            'isOnline': online,
          });
          if (navigation != _navigation) continue;
          if (!sent) {
            if (_logoutPending || _online != online) continue;
            break;
          }
          _lastSentOnline = online;
          continue;
        }
        if (_pending.isEmpty) break;
        final message = _pending.first;
        if (!await post(message)) {
          if (navigation == _navigation && !_logoutPending) break;
          continue;
        }
        _pending.removeWhere((pending) => identical(pending, message));
      }
    } finally {
      _draining = false;
    }
  }
}

/// Origin and route policy for the main frame. The local asset is a separate,
/// offline stand-in with an opaque file origin and a simulated chat route.
class MobiPage {
  MobiPage({required this.base, this.localAsset});

  final Uri base;
  final String? localAsset;

  Uri entry(String locale, {bool legacy = false}) => legacy
      ? base
      : Uri.parse(base.origin).replace(pathSegments: [locale, 'request-auth']);

  bool trusts(Uri? uri) {
    if (uri == null) return false;
    if (localAsset != null) {
      return uri.scheme == 'file' &&
          uri.host.isEmpty &&
          uri.path.endsWith('/$localAsset');
    }
    return (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.userInfo.isEmpty &&
        uri.origin == base.origin;
  }

  bool isRequestAuth(Uri uri) => localAsset != null
      ? uri.fragment != 'chat'
      : uri.pathSegments.where((part) => part.isNotEmpty).lastOrNull ==
            'request-auth';

  bool accepts(Uri? uri, {required bool credential}) =>
      uri != null && trusts(uri) && isRequestAuth(uri) == credential;
}
