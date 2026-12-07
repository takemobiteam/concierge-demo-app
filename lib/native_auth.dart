// Demo value for the code the shell sends in AUTH_CODE, set with
// `--dart-define=DEMO_AUTH_CODE=...` (or the .env*.json files). A concierge
// deployment running with MOCK_AUTH=true accepts a mock user id such as
// `usr-002` as the code, and its mock exchanges aren't single-use, so one
// fixed value works for every request.
//
// Real deployments need a fresh single-use code from the identity provider
// for every AUTH_REQUEST. This demo can't mint those; plug a real
// AuthCodeSource into NativeAuth instead.
const String kDemoAuthCode = String.fromEnvironment(
  'DEMO_AUTH_CODE',
  defaultValue: 'usr-002',
);

const String kDemoSecondCardAuthCode = String.fromEnvironment(
  'DEMO_AUTH_CODE_CARD_2',
  defaultValue: 'usr-003',
);

/// Supplies the code the shell sends to the concierge page in `AUTH_CODE`.
///
/// A real implementation asks the identity provider for a new single-use
/// code on every call. It must never return a code it has returned before,
/// since the page exchanges each code exactly once.
abstract interface class AuthCodeSource {
  Future<String> nextCode();
}

/// Returns the same configured value every time. Only suitable for a
/// MOCK_AUTH concierge deployment (or the bundled local demo page), where
/// codes are mock user ids and exchanges aren't single-use.
class DemoAuthCodeSource implements AuthCodeSource {
  final String code;

  const DemoAuthCodeSource([this.code = kDemoAuthCode]);

  @override
  Future<String> nextCode() async => code;
}

/// The shell's own signed-in state, which decides whether the concierge page
/// may be signed in at all. Stands in for a real native session.
class NativeAuth {
  final AuthCodeSource codeSource;
  final Map<int, AuthCodeSource> cardCodeSources;
  bool _isSignedIn;
  int _generation = 0;
  int _activeCard = 0;

  NativeAuth({
    this.codeSource = const DemoAuthCodeSource(),
    this.cardCodeSources = const {},
    bool isSignedIn = true,
  }) : _isSignedIn = isSignedIn;

  bool get isSignedIn => _isSignedIn;

  void signIn() => _isSignedIn = true;

  int get generation => _generation;

  int get activeCard => _activeCard;

  void signOut() {
    _isSignedIn = false;
    _generation++;
  }

  bool selectCard(int card) {
    if (!_isSignedIn || card == _activeCard) return false;
    _activeCard = card;
    _generation++;
    return true;
  }

  /// Mints a code for one `AUTH_REQUEST`, or returns null while signed out.
  Future<String?> codeForAuthRequest() async {
    if (!_isSignedIn) return null;
    final generation = _generation;
    final source = cardCodeSources[_activeCard] ?? codeSource;
    final code = await source.nextCode();
    // The active native session may have changed while the provider worked,
    // even if the app is signed in again by the time this request completes.
    return _isSignedIn && generation == _generation ? code : null;
  }
}
