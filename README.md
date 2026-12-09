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
4. Copy the example env files and fill in your own values (each option is
   explained under [Env options](#env-options)):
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
   Matching VS Code launch configs (`Flutter (dev)` and
   `Flutter (dev, local concierge mock)`) are available in `.vscode/launch.json` if you'd rather
   launch from the debugger.

### Env options

JSON has no comments, so the options in `.env.json.example` and
`.env.local.json.example` are explained here. Every option is optional; the
default applies when it is left out.

| Option | Default | What it does |
| --- | --- | --- |
| `CONCIERGE_SOURCE` | `local` | Which page the Concierge tab loads. `local` loads the bundled `assets/concierge_demo.html` and uses only `DEMO_AUTH_CODE*` and `CONCIERGE_EXTERNAL_HOSTS`. `remote` loads `CONCIERGE_URL`. |
| `CONCIERGE_URL` | `https://example.com` | The Mobi origin to load in `remote` mode, such as a staging host or an HTTPS tunnel to a local Mobi server. The app opens `/<locale>/request-auth` on it; any path or query is ignored unless `CONCIERGE_LEGACY_URL_AUTH` is on. |
| `CONCIERGE_MOCK_AUTH_CODES` | `false` | For a Mobi server running `NEXT_PUBLIC_LOGIN_MODE=mock`. Answers every `AUTH_REQUEST` with the fixed mock user IDs below. Wins if both mock flags are on. |
| `CONCIERGE_SYNTHETIC_AUTH_CODES` | `false` | For a local Mobi server using the backend mock login (Mode 3 in Mobi's env example). Sends a fresh made-up code each time; the Mobi server, not the code, decides who signs in. |
| `DEMO_AUTH_CODE` | `usr-002` | Mock user ID sent for card 1. Used in `local` mode and with `CONCIERGE_MOCK_AUTH_CODES`; ignored otherwise. |
| `DEMO_AUTH_CODE_CARD_2` | `usr-003` | Mock user ID sent after **More → Cards** switches to card 2. Same modes as `DEMO_AUTH_CODE`. |
| `CONCIERGE_AUTH_CODES_CARD_1` | empty | Used only when both mock flags are off (hosted staging with a real code exchange). Comma-separated single-use test codes for card 1; each code is handed out once per run. Replace used codes before restarting. |
| `CONCIERGE_AUTH_CODES_CARD_2` | empty | Same as above, for card 2. |
| `CONCIERGE_EXTERNAL_HOSTS` | `example.com` | Comma-separated exact hosts that `OPEN_EXTERNAL_URL` may open in the in-app browser. Links to any other host are ignored. |
| `CONCIERGE_LEGACY_URL_AUTH` | `false` | Temporary compatibility: load `CONCIERGE_URL` as given, including `?authcode=…`, for the first load only. See [Temporary legacy URL mode](#temporary-legacy-url-mode). |

In short, for `remote` pick one way to get codes: `CONCIERGE_MOCK_AUTH_CODES`,
`CONCIERGE_SYNTHETIC_AUTH_CODES`, or neither plus the two `CONCIERGE_AUTH_CODES_CARD_*`
pools. [Local or staging Mobi](#local-or-staging-mobi) says which matches your
Mobi server.

## Sign-in over MobiBridge

Use an AeroBlue Mobi build with [vercel-ai-demo#441](https://github.com/takemobiteam/vercel-ai-demo/pull/441)
and the [Visa ↔ Mobi bridge contract](https://github.com/takemobiteam/vercel-ai-demo/blob/505498c0d30479748be0f511cc68b6143b95be08/tests/contracts/bridge/mobi-bridge.md).
The app loads `/<locale>/request-auth` on the configured Mobi origin. Mobi
requests a code (`AUTH_REQUEST`), then exchanges the app's `AUTH_CODE` for a
session. Without a reply in 10 seconds, Mobi shows a **Try again** screen. A late
reply still works while that request-auth page remains open.

**More → Profile** signs the app out before notifying Mobi. While signed out,
the app ignores `AUTH_REQUEST`; signing back in reloads request-auth. In the
bundled demo, return to Concierge and wait ten seconds after sign-out to see
the retry screen, or use **Simulate expired session** from chat to test reauth.
**More → Cards** switches the active card and reloads request-auth.
**More → Language** sends `CHANGE_LOCALE` without reloading the WebView.
**Benefits** opens the Concierge and, if the native app is signed in, queues a
prompt until chat is ready. Prompts selected while signed out are dropped;
select the prompt again after signing back in. The app sends the current
connectivity to each new chat document before queued chat messages, then
sends changes. Connectivity means a network interface is available, not
that the Mobi server is reachable. A failed or timed-out first check defaults
to offline until the app receives a connectivity result.

Only messages from the trusted main frame reach the app. Android requires a
WebView provider that supports frame-aware web messages; if the bridge is
unavailable, update Android System WebView (or Chrome, depending on device).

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

Choose a code source matching the Mobi server:

| Mobi configuration | Flutter configuration |
| --- | --- |
| Bundled stand-in or Mobi's self-contained mock login | The bundled page uses fixed mock IDs by default. For a server running `NEXT_PUBLIC_LOGIN_MODE=mock`, set `CONCIERGE_MOCK_AUTH_CODES=true`. Set `DEMO_AUTH_CODE` and `DEMO_AUTH_CODE_CARD_2` to IDs from Mobi's `server/auth/mock/users.json` (defaults: `usr-002` and `usr-003`). These are different mock users, not different cards on one account. |
| Local AeroBlue Mobi with a server-side backend mock login (dev or staging backend) | Follow Mode 3 in [Mobi's env example](https://github.com/takemobiteam/vercel-ai-demo/blob/505498c0d30479748be0f511cc68b6143b95be08/.env.example): use embedded login, `NEXT_PUBLIC_VISA_MODE_AUTH=mock` and the test backend's `MOCK_LOGIN_KEY` **only in Mobi's local server config**. Set `CONCIERGE_SYNTHETIC_AUTH_CODES=true` in Flutter. The local Mobi server exchanges fresh codes for its configured mock cardholder. This tests retries and reloads, not card identity changes. Never include the key in Flutter or enable the backend mock on a hosted deployment. |
| Hosted staging with a real code exchange | Leave both mock flags off. Set `CONCIERGE_AUTH_CODES_CARD_1` and `CONCIERGE_AUTH_CODES_CARD_2` to comma-separated single-use test codes issued for those cards. A code is consumed when the app hands it out, even if the exchange is interrupted. Duplicate values are never reused within a run, including across pools, reloads, retries and card switches. If a pool runs out, the host stays quiet. |

**Before every app restart**, remove or replace any code the app already
handed out, even if neither pool ran out. The app only tracks used codes in
memory for the current run.

Use at most one remote mock flag. The fixed-ID mode takes precedence if both
are set. The demo does not issue Visa credentials; real deployments should
inject an `AuthCodeSource` that obtains a fresh code for each request. Do not
put production credentials in build-time configuration.

### Temporary legacy URL mode

For temporary compatibility only, set `CONCIERGE_LEGACY_URL_AUTH=true` and
provide the full legacy URL (including `?authcode=…`) as
`CONCIERGE_URL`. This affects only the initial load. Sign-back-in, card
switches, and manual reloads use request-auth. In normal bridge mode any
path or query in `CONCIERGE_URL` is ignored. Use only test credentials; a
legacy URL code is reserved so the bridge won't repeat it from either pool.
Before restarting, replace the legacy URL code with an unused one or turn off
`CONCIERGE_LEGACY_URL_AUTH`.

### Open spec questions

- The contract distinguishes AeroBlue codes from MyVisa tokens but does not
  settle token reuse for MyVisa. This app implements AeroBlue only.
- The destination for a Visa support link on the sign-in error screen is
  unspecified. The demo shows **Try again** and does not guess a support URL.
- The contract does not specify when to retire the temporary URL mode or
  which external hosts a production app should allow. Legacy mode is off by
  default and the demo allowlist is configurable.

## Checks

```sh
flutter analyze
flutter test
```
