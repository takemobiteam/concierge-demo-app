import 'package:flutter/material.dart';

import 'theme.dart';
import 'widgets.dart';

class LanguageOption {
  final String name;
  final String code;
  const LanguageOption(this.name, this.code);
}

const List<LanguageOption> kLanguageOptions = [
  LanguageOption('English', 'en-US'),
  LanguageOption('French', 'fr-CA'),
  LanguageOption('Spanish', 'es-LA'),
  LanguageOption('German', 'de-DE'),
  LanguageOption('Arabic', 'ar-QA'),
];

class MoreTab extends StatelessWidget {
  final Future<bool> Function() onClearCookies;
  final String currentLocale;
  final ValueChanged<String> onChangeLocale;
  final String? page;
  final bool isSignedIn;
  final int activeCard;
  final ValueChanged<String> onOpenPage;
  final VoidCallback onBack;
  final VoidCallback onLogout;
  final VoidCallback onSignIn;
  final VoidCallback onSwitchCard;

  const MoreTab({
    super.key,
    required this.onClearCookies,
    required this.currentLocale,
    required this.onChangeLocale,
    required this.page,
    required this.isSignedIn,
    required this.activeCard,
    required this.onOpenPage,
    required this.onBack,
    required this.onLogout,
    required this.onSignIn,
    required this.onSwitchCard,
  });

  Future<void> _clearWebViewData(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final reloaded = await onClearCookies();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            reloaded
                ? 'WebView cookies cleared & reloaded'
                : 'WebView cookies cleared, but the page was not reloaded',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Failed: $e')));
    }
  }

  String _currentLanguageName() {
    return kLanguageOptions
        .firstWhere(
          (option) => option.code == currentLocale,
          orElse: () => kLanguageOptions.first,
        )
        .name;
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 8),
        Text(switch (page) {
          'profile' => 'Profile',
          'cards' => 'Cards',
          _ => 'More',
        }, style: kScreenTitleStyle),
        const SizedBox(height: 24),
        if (page != null) ...[
          MoreRow(
            icon: Icons.arrow_back,
            label: 'Back to More',
            subtitle: '',
            onTap: onBack,
          ),
          const SizedBox(height: 10),
        ],
        if (page == 'profile')
          MoreRow(
            icon: isSignedIn ? Icons.logout_outlined : Icons.login_outlined,
            label: isSignedIn ? 'Sign out' : 'Sign in',
            subtitle: isSignedIn ? 'Signed in natively' : 'Signed out natively',
            onTap: isSignedIn ? onLogout : onSignIn,
          )
        else if (page == 'cards')
          MoreRow(
            icon: Icons.credit_card,
            label: 'Active card: Card ${activeCard + 1}',
            subtitle: isSignedIn
                ? 'Switch active card'
                : 'Sign in to switch cards',
            onTap: onSwitchCard,
          )
        else ...[
          MoreRow(
            icon: Icons.person_outline,
            label: 'Profile',
            subtitle: isSignedIn ? 'Signed in natively' : 'Signed out natively',
            onTap: () => onOpenPage('profile'),
          ),
          const SizedBox(height: 10),
          MoreRow(
            icon: Icons.credit_card,
            label: 'Cards',
            subtitle: 'Active card: Card ${activeCard + 1}',
            onTap: () => onOpenPage('cards'),
          ),
          const SizedBox(height: 10),
          MoreRow(
            icon: Icons.language,
            label: 'Language',
            subtitle: _currentLanguageName(),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => LanguageScreen(
                  currentLocale: currentLocale,
                  onSelect: onChangeLocale,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          MoreRow(
            icon: Icons.cookie_outlined,
            label: 'Clear WebView cookies',
            subtitle: 'Reset the concierge session',
            onTap: () => _clearWebViewData(context),
          ),
        ],
      ],
    );
  }
}

class LanguageScreen extends StatelessWidget {
  final String currentLocale;
  final ValueChanged<String> onSelect;

  const LanguageScreen({
    super.key,
    required this.currentLocale,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBgColor,
      appBar: AppBar(
        backgroundColor: kBgColor,
        foregroundColor: Colors.white,
        title: const Text('Language', style: TextStyle(fontFamily: 'Georgia')),
      ),
      body: ListView.separated(
        padding: const EdgeInsets.all(20),
        itemCount: kLanguageOptions.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, i) {
          final option = kLanguageOptions[i];
          final selected = option.code == currentLocale;
          return InkWell(
            onTap: () {
              onSelect(option.code);
              Navigator.of(context).pop();
            },
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: kCardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: selected ? kAccentColor : const Color(0xFF24242A),
                ),
              ),
              child: Row(
                children: [
                  Expanded(child: Text(option.name, style: kRowTitleStyle)),
                  Text(option.code, style: kRowSubtitleStyle),
                  if (selected) ...[
                    const SizedBox(width: 10),
                    const Icon(Icons.check_circle, color: kAccentColor),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
