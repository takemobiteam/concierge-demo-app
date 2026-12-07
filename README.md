# concierge-demo-app

A Flutter demo app showing how a native app shell can embed a web-based AI
concierge in a WebView and exchange structured messages with it over a JS
bridge (`MobiBridge`) — native sign-in, locale and connectivity changes,
pre-filled prompts, and navigation between native screens. `assets/concierge_demo.html` stands in for
a real concierge site so the whole flow works out of the box with no
backend required.

## Getting started

1. Install dependencies:
   ```sh
   flutter pub get
   ```
2. Open the iOS Simulator:
   ```sh
   open -a Simulator
   ```
3. Confirm the simulator is detected:
   ```sh
   flutter devices
   ```
4. Copy the example env files and fill in your own values:
   ```sh
   cp .env.json.example .env.json
   cp .env.local.json.example .env.local.json
   ```
5. Run the app against the bundled local demo page (`.env.local.json`, exercises
   the MobiBridge message passing without a live concierge deployment):
   ```sh
   flutter run --dart-define-from-file=.env.local.json
   ```
   Or against the remote concierge (`.env.json`) — set `CONCIERGE_URL` in that
   file to the Mobi origin (e.g. `https://<staging-host>`) first:
   ```sh
   flutter run --dart-define-from-file=.env.json
   ```
   Matching VS Code launch configs ("Flutter (dev)" and "Flutter (dev, local
   concierge demo)") are available in `.vscode/launch.json` if you'd rather
   launch from the debugger.

## Sign-in over MobiBridge

Use an AeroBlue Mobi build with [vercel-ai-demo#441](https://github.com/takemobiteam/vercel-ai-demo/pull/441)
and the [Visa ↔ Mobi bridge contract](https://github.com/takemobiteam/vercel-ai-demo/blob/505498c0d30479748be0f511cc68b6143b95be08/tests/contracts/bridge/mobi-bridge.md).
The app loads `/<locale>/request-auth` on the configured Mobi origin. Mobi
requests a code (`AUTH_REQUEST`), then exchanges the app's `AUTH_CODE` for a
session. Without a reply in 10 seconds, Mobi shows a **Try again** screen. A late
reply still works while that request-auth page remains open.

The provided `DemoAuthCodeSource` works only against Mobi with
`MOCK_AUTH=true` (or the bundled stand-in). It sends mock user IDs
`DEMO_AUTH_CODE` (default `usr-002`) and `DEMO_AUTH_CODE_CARD_2`
(default `usr-003`). These represent different mock identities, not actual
Visa cards. Real deployments must implement `AuthCodeSource` in
`lib/native_auth.dart` to mint a fresh, single-use code for the active
card on each request. Do not put real credentials in dart-defines.

**More → Profile** signs the app out before notifying Mobi. While signed out,
the app ignores `AUTH_REQUEST`; signing back in reloads request-auth.
**More → Cards** switches the active card and reloads request-auth.
**More → Language** sends `CHANGE_LOCALE` without reloading the WebView.
**Benefits** opens the Concierge with a prompt once chat is ready. The app
queues chat messages during sign-in and reports changes in network
availability (not whether the Mobi server is reachable).

Set `CONCIERGE_EXTERNAL_HOSTS` to a comma-separated list of exact HTTP(S)
hosts (default `example.com`). Matching links open in-app; all other URLs
are ignored. The companion Mobi build must enable its external-link bridge
flag to send these requests to the native app.

### Local or staging Mobi

Set `CONCIERGE_SOURCE=remote` and point `CONCIERGE_URL` at your staging
origin or an HTTPS tunnel to a local Mobi server. Run Flutter with
`--dart-define-from-file=.env.json`. HTTPS is recommended for Secure
cookies. For an Android emulator with a local server on port 3000,
`adb reverse tcp:3000 tcp:3000` lets you use `http://localhost:3000`
instead of `10.0.2.2` if the target WebView retains cookies over localhost
HTTP.

For temporary compatibility only, set `CONCIERGE_LEGACY_URL_AUTH=true` and
provide the full legacy URL (including `?authcode=…`) as
`CONCIERGE_URL`. This affects only the initial load. Sign-back-in, card
switches, and manual reloads use request-auth. In normal bridge mode any
path or query in `CONCIERGE_URL` is ignored.
