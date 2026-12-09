import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'benefits_tab.dart';
import 'concierge_tab.dart';
import 'more_tab.dart';
import 'native_auth.dart';
import 'theme.dart';
import 'widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

NativeAuth _createDemoAuth() {
  if (kConciergeSource == 'local' ||
      const bool.fromEnvironment('CONCIERGE_MOCK_AUTH_CODES')) {
    return NativeAuth(
      cardCodeSources: const {1: DemoAuthCodeSource(kDemoSecondCardAuthCode)},
    );
  }
  if (const bool.fromEnvironment('CONCIERGE_SYNTHETIC_AUTH_CODES')) {
    return NativeAuth(
      codeSource: SyntheticAuthCodeSource(1),
      cardCodeSources: {1: SyntheticAuthCodeSource(2)},
    );
  }
  final pools = StagingAuthCodePools(
    reserved: const bool.fromEnvironment('CONCIERGE_LEGACY_URL_AUTH')
        ? Uri.parse(kConciergeUrl).queryParametersAll['authcode'] ?? const []
        : const [],
  );
  return NativeAuth(
    codeSource: pools.forCard(
      const String.fromEnvironment('CONCIERGE_AUTH_CODES_CARD_1'),
    ),
    cardCodeSources: {
      1: pools.forCard(
        const String.fromEnvironment('CONCIERGE_AUTH_CODES_CARD_2'),
      ),
    },
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Concierge Demo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kBgColor,
        colorScheme: const ColorScheme.dark(
          surface: kBgColor,
          primary: kAccentColor,
        ),
        fontFamily: 'Georgia',
      ),
      home: const RootShell(),
    );
  }
}

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  static const int _conciergeIndex = 3;

  static const _tabs = <_TabSpec>[
    _TabSpec('Home', Icons.home_outlined),
    _TabSpec('Benefits', Icons.search),
    _TabSpec('Membership', Icons.web_asset_outlined),
    _TabSpec('Concierge', Icons.chat_bubble_outline),
    _TabSpec('More', Icons.more_horiz),
  ];

  // The AI Concierge can ask the app to switch tabs via the MobiBridge
  // OPEN_PAGE message (see concierge_tab.dart) — this maps its page names
  // to the tab indices above. Keep in sync with _tabs.
  static const Map<String, int> _pageToTabIndex = {
    'home': 0,
    'benefits': 1,
    'membership': 2,
    'profile': 4,
    'cards': 4,
  };

  int _index = 0;
  String _locale = kLanguageOptions.first.code;
  String? _morePage;
  final NativeAuth _auth = _createDemoAuth();
  final GlobalKey<ConciergeTabState> _conciergeKey =
      GlobalKey<ConciergeTabState>();

  Future<bool> _clearCookiesAndReload() async {
    await WebViewCookieManager().clearCookies();
    return await _conciergeKey.currentState?.reload() ?? false;
  }

  // Triggered from the Language screen (More tab): just sends CHANGE_LOCALE
  // and updates the on-screen indicator — doesn't jump to the Concierge tab.
  Future<void> _changeLocale(String locale) async {
    if (locale == _locale) return;
    setState(() => _locale = locale);
    await _conciergeKey.currentState?.changeLocale(locale);
  }

  // Finish the native sign-out before telling the page, so it can't get a
  // code in between. While signed out, AUTH_REQUEST goes unanswered.
  Future<void> _logout() async {
    setState(_auth.signOut);
    await _conciergeKey.currentState?.logout();
  }

  // The signed-out page won't ask for a code by itself, so reload it: the
  // fresh load goes to /request-auth and sends AUTH_REQUEST.
  Future<void> _signIn() async {
    setState(_auth.signIn);
    await _conciergeKey.currentState?.signIn();
  }

  Future<void> _switchCard() async {
    if (!_auth.selectCard(1 - _auth.activeCard)) return;
    setState(() {});
    await _conciergeKey.currentState?.reload();
  }

  Future<void> _openPrompt(String prompt) async {
    setState(() => _index = _conciergeIndex);
    await _conciergeKey.currentState?.openPrompt(prompt);
  }

  void _openPage(String page) {
    final index = _pageToTabIndex[page];
    if (index == null) return;
    setState(() {
      _index = index;
      _morePage = index == 4 ? page : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      const PlaceholderTab(label: 'Home'),
      BenefitsTab(onOpenPrompt: _openPrompt),
      const PlaceholderTab(label: 'Membership'),
      ConciergeTab(
        key: _conciergeKey,
        auth: _auth,
        locale: _locale,
        onOpenPage: _openPage,
      ),
      MoreTab(
        onClearCookies: _clearCookiesAndReload,
        currentLocale: _locale,
        onChangeLocale: _changeLocale,
        page: _morePage,
        isSignedIn: _auth.isSignedIn,
        activeCard: _auth.activeCard,
        onOpenPage: _openPage,
        onBack: () => setState(() => _morePage = null),
        onLogout: _logout,
        onSignIn: _signIn,
        onSwitchCard: _switchCard,
      ),
    ];

    return Scaffold(
      backgroundColor: kBgColor,
      // On the concierge tab, let WKWebView handle the keyboard natively.
      // If Flutter also resizes the body, the two fight and the webview
      // content flashes down then scrolls back up.
      resizeToAvoidBottomInset: _index != _conciergeIndex,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            for (int i = 0; i < pages.length; i++)
              Offstage(offstage: _index != i, child: pages[i]),
            Positioned(top: 8, right: 16, child: LocaleBadge(locale: _locale)),
          ],
        ),
      ),
      bottomNavigationBar: _BottomNav(
        index: _index,
        tabs: _tabs,
        onTap: (i) => setState(() {
          _index = i;
          _morePage = null;
        }),
      ),
    );
  }
}

class _TabSpec {
  final String label;
  final IconData icon;
  const _TabSpec(this.label, this.icon);
}

class _BottomNav extends StatelessWidget {
  final int index;
  final List<_TabSpec> tabs;
  final ValueChanged<int> onTap;

  const _BottomNav({
    required this.index,
    required this.tabs,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: kBgColor,
        border: Border(top: BorderSide(color: Color(0xFF1C1C20))),
      ),
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: List.generate(tabs.length, (i) {
          final selected = i == index;
          final color = selected ? kAccentColor : Colors.white;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap(i),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(tabs[i].icon, color: color, size: 24),
                const SizedBox(height: 4),
                Text(
                  tabs[i].label,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontFamily: 'Helvetica',
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}
