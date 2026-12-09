import 'dart:async';

import 'package:concierge_demo_app/concierge_tab.dart';
import 'package:concierge_demo_app/mobi_bridge.dart';
import 'package:concierge_demo_app/native_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher/url_launcher.dart';

/// Hands out `code-1`, `code-2`, … like a single-use identity provider.
class _SequentialCodeSource implements AuthCodeSource {
  int _count = 0;

  @override
  Future<String> nextCode() async => 'code-${++_count}';
}

class _CompleterCodeSource implements AuthCodeSource {
  final completer = Completer<String>();

  @override
  Future<String> nextCode() => completer.future;
}

class _FailingCodeSource implements AuthCodeSource {
  @override
  Future<String> nextCode() async => throw Exception('provider unavailable');
}

void main() {
  group('AUTH_REQUEST', () {
    late List<Map<String, dynamic>> posted;
    late List<String> logs;

    setUp(() {
      posted = [];
      logs = [];
    });

    Future<void> dispatch(String message, NativeAuth auth) {
      return dispatchMobiBridgeMessage(
        message,
        onAuthRequest: () => answerAuthRequest(
          auth,
          postToPage: (payload) async {
            posted.add(payload);
            return true;
          },
          logger: logs.add,
        ),
        onOpenPage: (_) {},
        logger: logs.add,
      );
    }

    Future<void> sendAuthRequest(NativeAuth auth) =>
        dispatch('{"type":"AUTH_REQUEST"}', auth);

    test('replies immediately with AUTH_CODE, without user input', () async {
      final auth = NativeAuth(codeSource: _SequentialCodeSource());

      await sendAuthRequest(auth);

      expect(posted, [
        {'type': 'AUTH_CODE', 'code': 'code-1'},
      ]);
    });

    test('sends a fresh code with every reply', () async {
      final auth = NativeAuth(codeSource: _SequentialCodeSource());

      await sendAuthRequest(auth);
      await sendAuthRequest(auth);

      expect(posted.map((payload) => payload['code']), ['code-1', 'code-2']);
    });

    test('does not log the code', () async {
      final auth = NativeAuth(codeSource: _SequentialCodeSource());

      await sendAuthRequest(auth);

      expect(logs, contains('[Bridge] sent AUTH_CODE'));
      expect(logs.where((line) => line.contains('code-1')), isEmpty);
    });

    test('sends no AUTH_CODE for other messages', () async {
      final auth = NativeAuth(codeSource: _SequentialCodeSource());

      await dispatch('{"type":"OPEN_PAGE","page":"home"}', auth);
      await dispatch('{"type":"SOMETHING_NEW"}', auth);
      await dispatch('not json', auth);

      expect(posted, isEmpty);
    });

    test('stays quiet while signed out', () async {
      final auth = NativeAuth(codeSource: _SequentialCodeSource())..signOut();

      await sendAuthRequest(auth);

      expect(posted, isEmpty);
      expect(logs, contains('[Bridge] ignored AUTH_REQUEST: signed out'));
    });

    test('replies again after signing back in', () async {
      final auth = NativeAuth(codeSource: _SequentialCodeSource())..signOut();
      await sendAuthRequest(auth);

      auth.signIn();
      await sendAuthRequest(auth);

      expect(posted, [
        {'type': 'AUTH_CODE', 'code': 'code-1'},
      ]);
    });

    test('drops a code minted for a user who signed out meanwhile', () async {
      final source = _CompleterCodeSource();
      final auth = NativeAuth(codeSource: source);

      final reply = sendAuthRequest(auth);
      auth.signOut();
      source.completer.complete('code-1');
      await reply;

      expect(posted, isEmpty);
    });

    test('drops a code started before sign-out even after sign-in', () async {
      final source = _CompleterCodeSource();
      final auth = NativeAuth(codeSource: source);

      final reply = sendAuthRequest(auth);
      auth.signOut();
      auth.signIn();
      source.completer.complete('previous-session');
      await reply;

      expect(posted, isEmpty);
    });

    test(
      'selecting a new card invalidates a pending code and uses its source',
      () async {
        final source = _CompleterCodeSource();
        final auth = NativeAuth(
          codeSource: source,
          cardCodeSources: const {1: DemoAuthCodeSource('card-2')},
        );

        final reply = sendAuthRequest(auth);
        expect(auth.selectCard(1), isTrue);
        expect(auth.selectCard(1), isFalse);
        source.completer.complete('previous-card');
        await reply;
        await sendAuthRequest(auth);

        expect(posted, [
          {'type': 'AUTH_CODE', 'code': 'card-2'},
        ]);
      },
    );

    test(
      'mints and posts only on the trusted current request-auth page',
      () async {
        final page = MobiPage(base: Uri.parse('https://mobi.example'));
        final auth = NativeAuth(codeSource: _SequentialCodeSource());
        var current = Uri.parse('https://untrusted.example/en-US/request-auth');
        Future<void> answer() => answerAuthRequest(
          auth,
          isCurrentRequest: () async => page.accepts(current, credential: true),
          postToPage: (payload) async {
            posted.add(payload);
            return true;
          },
        );

        await answer();
        current = Uri.parse('https://mobi.example/en-US/new');
        await answer();
        current = Uri.parse('https://mobi.example/en-US/request-auth');
        await answer();
        expect(posted, [
          {'type': 'AUTH_CODE', 'code': 'code-1'},
        ]);
      },
    );

    test('rechecks the current WebView page after minting', () async {
      final source = _CompleterCodeSource();
      final page = MobiPage(base: Uri.parse('https://mobi.example'));
      var current = page.entry('en-US');

      final reply = answerAuthRequest(
        NativeAuth(codeSource: source),
        isCurrentRequest: () async => page.accepts(current, credential: true),
        postToPage: (payload) async {
          posted.add(payload);
          return true;
        },
      );
      await Future<void>.delayed(Duration.zero);
      current = Uri.parse('https://mobi.example:8443/en-US/request-auth');
      source.completer.complete('code-1');
      await reply;
      expect(posted, isEmpty);
    });

    test('logs code source failures without replying or throwing', () async {
      final auth = NativeAuth(codeSource: _FailingCodeSource());

      await sendAuthRequest(auth);

      expect(posted, isEmpty);
      expect(logs, contains(contains('[Bridge] failed to get an auth code')));
    });

    test('the demo code source sends the configured mock user id', () async {
      final auth = NativeAuth();

      await sendAuthRequest(auth);

      expect(posted, [
        {'type': 'AUTH_CODE', 'code': kDemoAuthCode},
      ]);
    });

    test('the synthetic backend mock source sends fresh values', () async {
      final auth = NativeAuth(codeSource: SyntheticAuthCodeSource(1));
      await sendAuthRequest(auth);
      await sendAuthRequest(auth);

      final codes = posted.map((payload) => payload['code']).toSet();
      expect(codes, hasLength(2));
      expect(codes, everyElement(startsWith('demo-card-1-')));
    });

    test('staging uses each code once across retries and cards', () async {
      final pools = StagingAuthCodePools(reserved: ['legacy']);
      final auth = NativeAuth(
        codeSource: pools.forCard('legacy, , shared, first-card'),
        cardCodeSources: {1: pools.forCard('shared, second-card, legacy')},
      );

      await Future.wait([sendAuthRequest(auth), sendAuthRequest(auth)]);
      await sendAuthRequest(auth); // First card exhausted.
      expect(auth.selectCard(1), isTrue);
      await sendAuthRequest(auth);
      await sendAuthRequest(auth); // Second card exhausted.
      expect(auth.selectCard(0), isTrue);
      await sendAuthRequest(auth); // Switching back does not refill a pool.

      expect(
        posted.map((payload) => payload['code']),
        unorderedEquals(['shared', 'first-card', 'second-card']),
      );
    });
  });

  group('OPEN_EXTERNAL_URL', () {
    for (final url in <String>[
      'https://example.com/terms',
      'http://example.com/terms',
    ]) {
      test('launches $url in an in-app browser', () async {
        Uri? launchedUri;
        LaunchMode? launchedMode;

        await dispatchMobiBridgeMessage(
          '{"type":"OPEN_EXTERNAL_URL","url":"$url"}',
          onAuthRequest: () async {},
          onOpenPage: (_) {},
          externalUrlLauncher: (uri, {required mode}) async {
            launchedUri = uri;
            launchedMode = mode;
            return true;
          },
        );

        expect(launchedUri, Uri.parse(url));
        expect(launchedMode, LaunchMode.inAppBrowserView);
      });
    }

    for (final url in <String>[
      'javascript:alert(1)',
      'data:text/html,hello',
      'file:///etc/passwd',
      'myapp://account',
      'https://unlisted.example',
      'https://sub.example.com',
      'https://example.com.evil.test',
      'https://example.com@evil.test',
      'https://unexpected@example.com',
      '//example.com/terms',
    ]) {
      test('rejects ${Uri.parse(url).scheme} URLs', () async {
        var launchCount = 0;

        await dispatchMobiBridgeMessage(
          '{"type":"OPEN_EXTERNAL_URL","url":"$url"}',
          onAuthRequest: () async {},
          onOpenPage: (_) {},
          externalUrlLauncher: (uri, {required mode}) async {
            launchCount++;
            return true;
          },
        );

        expect(launchCount, 0);
      });
    }

    test('rejects a malformed URL without throwing', () async {
      var launchCount = 0;

      await dispatchMobiBridgeMessage(
        '{"type":"OPEN_EXTERNAL_URL","url":"not a URL"}',
        onAuthRequest: () async {},
        onOpenPage: (_) {},
        externalUrlLauncher: (uri, {required mode}) async {
          launchCount++;
          return true;
        },
      );

      expect(launchCount, 0);
    });

    test('logs launcher failures without throwing', () async {
      final logs = <String>[];

      await dispatchMobiBridgeMessage(
        '{"type":"OPEN_EXTERNAL_URL","url":"https://example.com"}',
        onAuthRequest: () async {},
        onOpenPage: (_) {},
        externalUrlLauncher: (uri, {required mode}) async {
          throw Exception('launcher unavailable');
        },
        logger: logs.add,
      );

      expect(
        logs,
        contains(
          contains('[Bridge] failed to open external URL: https://example.com'),
        ),
      );
    });

    test('logs when the platform declines to launch', () async {
      final logs = <String>[];

      await dispatchMobiBridgeMessage(
        '{"type":"OPEN_EXTERNAL_URL","url":"https://example.com"}',
        onAuthRequest: () async {},
        onOpenPage: (_) {},
        externalUrlLauncher: (uri, {required mode}) async => false,
        logger: logs.add,
      );

      expect(
        logs,
        contains('[Bridge] failed to open external URL: https://example.com'),
      );
    });
  });

  test('malformed and unknown message types are silently ignored', () async {
    final logs = <String>[];
    for (final message in [
      '{"type":"SOMETHING_NEW"}',
      '{',
      '[]',
      '{"type":12}',
    ]) {
      await dispatchMobiBridgeMessage(
        message,
        onAuthRequest: () async => fail('must not mint a credential'),
        onOpenPage: (_) => fail('must not navigate'),
        logger: logs.add,
      );
    }
    expect(logs, isEmpty);
  });

  test('OPEN_PAGE only accepts the five supported destinations', () async {
    final pages = <String>[];
    const supported = ['home', 'benefits', 'membership', 'profile', 'cards'];
    for (final page in [...supported, 'notifications', 'language', 'unknown']) {
      await dispatchMobiBridgeMessage(
        '{"type":"OPEN_PAGE","page":"$page"}',
        onAuthRequest: () async => fail('must not mint a credential'),
        onOpenPage: pages.add,
      );
    }
    expect(pages, supported);
  });
}
