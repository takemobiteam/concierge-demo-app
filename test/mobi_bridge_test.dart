import 'dart:async';

import 'package:concierge_demo_app/mobi_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Mobi main frame', () {
    final configured = Uri.parse('https://example.com:8443/old?authcode=mock');
    final page = MobiPage(base: configured);

    test(
      'normal entry strips the old path and credentials; legacy opts in',
      () {
        expect(
          page.entry('es-LA').toString(),
          'https://example.com:8443/es-LA/request-auth',
        );
        expect(page.entry('en-US', legacy: true), configured);
      },
    );

    test('only trusts the exact scheme, host and port', () {
      expect(page.trusts(page.entry('en-US')), isTrue);
      for (final url in [
        'http://example.com:8443/en-US/request-auth',
        'https://example.com/en-US/request-auth',
        'https://sub.example.com:8443/en-US/request-auth',
        'https://example.com.evil:8443/en-US/request-auth',
        'file:///assets/concierge_demo.html',
      ]) {
        expect(page.trusts(Uri.parse(url)), isFalse, reason: url);
      }
    });

    test('auth and chat accept opposite classes of message', () {
      final request = page.entry('en-US').replace(query: 'retry=1');
      final chat = request.resolve('new');
      expect(page.accepts(request, credential: true), isTrue);
      expect(page.accepts(request, credential: false), isFalse);
      expect(page.accepts(chat, credential: true), isFalse);
      expect(page.accepts(chat, credential: false), isTrue);
    });

    test('the bundled asset has a separate local-only policy', () {
      final local = MobiPage(
        base: configured,
        localAsset: 'assets/concierge_demo.html',
      );
      final asset = Uri.parse(
        'file:///android_asset/flutter_assets/assets/concierge_demo.html',
      );
      expect(local.accepts(asset, credential: true), isTrue);
      expect(
        local.accepts(asset.replace(fragment: 'chat'), credential: false),
        isTrue,
      );
      expect(local.trusts(page.entry('en-US')), isFalse);
    });
  });

  group('Mobi outbox', () {
    late bool signedIn;
    late List<BridgePayload> posted;
    late MobiBridgeOutbox outbox;

    setUp(() {
      signedIn = true;
      posted = [];
      outbox = MobiBridgeOutbox(
        isSignedIn: () => signedIn,
        post: (payload) async {
          posted.add(payload);
          return true;
        },
      );
    });

    test(
      'holds prompt, locale and connectivity until a chat page is ready',
      () async {
        await outbox.observeConnectivity(true);
        await outbox.openPrompt('ask Mobi');
        await outbox.changeLocale('es-LA');
        await outbox.observeConnectivity(false);
        expect(posted, isEmpty);

        await outbox.pageReady();
        expect(posted, [
          {'type': 'CONNECTIVITY_CHANGE', 'isOnline': false},
          {'type': 'OPEN_PROMPT', 'prompt': 'ask Mobi'},
          {'type': 'CHANGE_LOCALE', 'locale': 'es-LA'},
        ]);
      },
    );

    test(
      'connectivity sends only changes, coalescing while chatter is paused',
      () async {
        await outbox.pageReady();
        await outbox.observeConnectivity(true);
        await outbox.observeConnectivity(true);
        expect(posted, [
          {'type': 'CONNECTIVITY_CHANGE', 'isOnline': true},
        ]);
        posted.clear();

        outbox.pageLoading();
        await outbox.observeConnectivity(false);
        await outbox.observeConnectivity(true);
        await outbox.pageReady();
        expect(posted, [
          {'type': 'CONNECTIVITY_CHANGE', 'isOnline': true},
        ]);
        posted.clear();

        await outbox.observeConnectivity(false);
        await outbox.observeConnectivity(false);
        await outbox.observeConnectivity(true);
        expect(posted, [
          {'type': 'CONNECTIVITY_CHANGE', 'isOnline': false},
          {'type': 'CONNECTIVITY_CHANGE', 'isOnline': true},
        ]);
      },
    );

    test('initial offline state is sent to each new chat document', () async {
      await outbox.observeConnectivity(false);
      expect(posted, isEmpty);
      await outbox.pageReady();
      await outbox.pageReady(); // Repeated ready events do not duplicate.
      outbox.pageLoading();
      await outbox.pageReady();
      expect(posted, [
        {'type': 'CONNECTIVITY_CHANGE', 'isOnline': false},
        {'type': 'CONNECTIVITY_CHANGE', 'isOnline': false},
      ]);
    });

    test(
      'waits for initial connectivity before sending queued chat messages',
      () async {
        await outbox.openPrompt('wait for connectivity');
        await outbox.changeLocale('es-LA');
        await outbox.pageReady();
        expect(posted, isEmpty);

        await outbox.observeConnectivity(false);
        expect(posted, [
          {'type': 'CONNECTIVITY_CHANGE', 'isOnline': false},
          {'type': 'OPEN_PROMPT', 'prompt': 'wait for connectivity'},
          {'type': 'CHANGE_LOCALE', 'locale': 'es-LA'},
        ]);
      },
    );

    test(
      'a failed initial connectivity check lets the queue proceed offline',
      () async {
        await outbox.pageReady();
        await outbox.openPrompt('proceed offline');
        await outbox.assumeOfflineIfUnknown();
        await outbox.observeConnectivity(true);
        await outbox.assumeOfflineIfUnknown();
        expect(posted, [
          {'type': 'CONNECTIVITY_CHANGE', 'isOnline': false},
          {'type': 'OPEN_PROMPT', 'prompt': 'proceed offline'},
          {'type': 'CONNECTIVITY_CHANGE', 'isOnline': true},
        ]);
      },
    );

    test(
      'a failed connectivity send does not stall a newer observation',
      () async {
        final offlineSend = Completer<bool>();
        final racing = MobiBridgeOutbox(
          isSignedIn: () => signedIn,
          post: (payload) async {
            posted.add(payload);
            return payload['isOnline'] == false ? offlineSend.future : true;
          },
        );
        await racing.openPrompt('latest connection');
        await racing.observeConnectivity(false);
        final ready = racing.pageReady();
        await racing.observeConnectivity(true);
        offlineSend.complete(false);
        await ready;
        expect(posted, [
          {'type': 'CONNECTIVITY_CHANGE', 'isOnline': false},
          {'type': 'CONNECTIVITY_CHANGE', 'isOnline': true},
          {'type': 'OPEN_PROMPT', 'prompt': 'latest connection'},
        ]);
      },
    );

    test('does not spin on an unchanged failed connectivity send', () async {
      final failing = MobiBridgeOutbox(
        isSignedIn: () => signedIn,
        post: (payload) async {
          posted.add(payload);
          expect(posted, hasLength(1));
          return false;
        },
      );
      await failing.openPrompt('keep this queued');
      await failing.observeConnectivity(false);
      await failing.pageReady();
      expect(posted.single, {'type': 'CONNECTIVITY_CHANGE', 'isOnline': false});
    });

    test('an in-flight update does not initialize the next document', () async {
      final firstSend = Completer<bool>();
      final racing = MobiBridgeOutbox(
        isSignedIn: () => signedIn,
        post: (payload) async {
          posted.add(payload);
          return posted.length == 1 ? firstSend.future : true;
        },
      );
      await racing.observeConnectivity(false);
      final oldReady = racing.pageReady();
      racing.pageLoading();
      await racing.pageReady();
      firstSend.complete(true);
      await oldReady;
      expect(posted, [
        {'type': 'CONNECTIVITY_CHANGE', 'isOnline': false},
        {'type': 'CONNECTIVITY_CHANGE', 'isOnline': false},
      ]);
    });

    test(
      'logout waits during auth, takes priority and discards stale prompts',
      () async {
        await outbox.openPrompt('previous user');
        signedIn = false;
        await outbox.signOut();
        expect(posted, isEmpty);
        await outbox.pageReady();
        await outbox.openPrompt('signed out');
        expect(posted, [
          {'type': 'LOGOUT'},
        ]);

        signedIn = true;
        outbox.signIn();
        await outbox.openPrompt('new user');
        expect(posted, hasLength(1));
        await outbox.pageReady();
        await outbox.observeConnectivity(true);
        expect(posted, [
          {'type': 'LOGOUT'},
          {'type': 'CONNECTIVITY_CHANGE', 'isOnline': true},
          {'type': 'OPEN_PROMPT', 'prompt': 'new user'},
        ]);
      },
    );

    test(
      'puts an unsent message back behind the next readiness gate',
      () async {
        final firstStarted = Completer<void>();
        final firstSend = Completer<bool>();
        var attempts = 0;
        final racing = MobiBridgeOutbox(
          isSignedIn: () => signedIn,
          post: (payload) async {
            if (payload['type'] == 'OPEN_PROMPT' && ++attempts == 1) {
              firstStarted.complete();
              return firstSend.future;
            }
            posted.add(payload);
            return true;
          },
        );
        await racing.observeConnectivity(true);
        await racing.openPrompt('keep me');
        final firstReady = racing.pageReady();
        await firstStarted.future;
        racing.pageLoading();
        firstSend.complete(false);
        await firstReady;
        expect(posted, [
          {'type': 'CONNECTIVITY_CHANGE', 'isOnline': true},
        ]);

        await racing.pageReady();
        expect(posted, [
          {'type': 'CONNECTIVITY_CHANGE', 'isOnline': true},
          {'type': 'CONNECTIVITY_CHANGE', 'isOnline': true},
          {'type': 'OPEN_PROMPT', 'prompt': 'keep me'},
        ]);
      },
    );

    test('a failed in-flight prompt does not block logout', () async {
      final promptSend = Completer<bool>();
      final racing = MobiBridgeOutbox(
        isSignedIn: () => signedIn,
        post: (payload) async {
          posted.add(payload);
          return payload['type'] == 'OPEN_PROMPT' ? promptSend.future : true;
        },
      );
      await racing.observeConnectivity(true);
      await racing.pageReady();
      final send = racing.openPrompt('previous user');
      signedIn = false;
      await racing.signOut();
      promptSend.complete(false);
      await send;
      expect(posted, [
        {'type': 'CONNECTIVITY_CHANGE', 'isOnline': true},
        {'type': 'OPEN_PROMPT', 'prompt': 'previous user'},
        {'type': 'LOGOUT'},
      ]);
    });

    for (final firstSent in [true, false]) {
      test(
        'stale LOGOUT result ($firstSent) cannot cancel a newer logout',
        () async {
          final firstLogout = Completer<bool>();
          final racing = MobiBridgeOutbox(
            isSignedIn: () => signedIn,
            post: (payload) async {
              posted.add(payload);
              return posted.length == 1 ? firstLogout.future : true;
            },
          );
          await racing.pageReady();
          signedIn = false;
          final oldSignOut = racing.signOut();

          signedIn = true;
          racing.signIn();
          racing.pageLoading();
          await racing.pageReady();
          signedIn = false;
          await racing.signOut();

          firstLogout.complete(firstSent);
          await oldSignOut;
          expect(posted, [
            {'type': 'LOGOUT'},
            {'type': 'LOGOUT'},
          ]);
        },
      );
    }
  });
}
