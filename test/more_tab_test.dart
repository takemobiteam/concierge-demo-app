import 'package:concierge_demo_app/more_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final reloaded in [true, false]) {
    testWidgets('cookie reset reports whether the page reloaded ($reloaded)', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MoreTab(
              onClearCookies: () async => reloaded,
              currentLocale: 'en-US',
              onChangeLocale: (_) {},
              page: null,
              isSignedIn: true,
              activeCard: 0,
              onOpenPage: (_) {},
              onBack: () {},
              onLogout: () {},
              onSignIn: () {},
              onSwitchCard: () {},
            ),
          ),
        ),
      );
      final clear = find.text('Clear WebView cookies');
      await tester.ensureVisible(clear);
      await tester.tap(clear);
      await tester.pumpAndSettle();

      expect(
        find.text(
          reloaded
              ? 'WebView cookies cleared & reloaded'
              : 'WebView cookies cleared, but the page was not reloaded',
        ),
        findsOneWidget,
      );
    });
  }
}
