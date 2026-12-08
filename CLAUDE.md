# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Flutter demo app (`concierge_demo_app`) demonstrating a JS bridge (`MobiBridge`) pattern for message passing between a native app shell and a web-based AI concierge embedded in a WebView. Only iOS/Android/web platform targets exist (macOS/Linux/Windows were removed since this app doesn't target desktop).

## Commands

```sh
flutter pub get              # install dependencies
flutter analyze              # lint/typecheck — run after any change to lib/
flutter test                 # unit tests (MobiBridge dispatch + auth handling)
open -a Simulator            # boot the iOS Simulator (flutter run targets it once running)
flutter run --dart-define-from-file=.env.json        # run against the remote concierge (CONCIERGE_SOURCE=remote)
flutter run --dart-define-from-file=.env.local.json  # run against the bundled local demo page (CONCIERGE_SOURCE=local)
```

`flutter test` covers bridge dispatch, native auth, URL policy and the outbound queue. Two matching VS Code launch configs exist (`.vscode/launch.json`) — "Flutter (dev)" and "Flutter (dev, local concierge mock)" — for the same two `--dart-define-from-file` variants above.

## Architecture

`lib/` is split by concern, not by feature-folder convention — each file is small and single-purpose:

- **`main.dart`** — app entry + `RootShell`, the app's only screen. Owns a 5-tab bottom nav (Home, Benefits, Membership, Concierge, More) via `Offstage`-based tab switching (not `IndexedStack`/`Navigator`), the app-wide `_locale` state, and a `GlobalKey<ConciergeTabState>` used to call into the Concierge tab from sibling tabs (Benefits, More). `_pageToTabIndex` maps bridge `OPEN_PAGE` names to tab indices and must stay in sync with `_tabs`.
- **`concierge_tab.dart`** — the actual point of this demo: wraps a `webview_flutter` `WebViewController` loading either the localized `request-auth` route on the configured Mobi origin (remote) or the bundled demo page (`assets/concierge_demo.html`, local), selected by the `CONCIERGE_SOURCE` dart-define (`local` default, so the app runs with no config; or `remote`). Registers a JS channel named `MobiBridge`; see below.
- **`benefits_tab.dart`**, **`more_tab.dart`** — the tabs that trigger bridge actions (prompt, locale switching, auth, card switching) via callbacks passed down from `RootShell`; `ConciergeTab` never reaches up for these — it takes an `onOpenPage` callback instead of walking the widget tree.
- **`native_auth.dart`** — `NativeAuth`, the app's signed-in state (owned by `RootShell`, toggled by More → Profile), and `AuthCodeSource` for `AUTH_CODE`. Fixed IDs, synthetic backend-mock codes, and per-card staging pools are selected at startup. A real provider must return a fresh single-use code per call.
- **`mobi_bridge.dart`** — main-frame origin/route policy and the queue that holds non-credential messages during sign-in.
- **`MainActivity.kt`** and **`AppDelegate.swift`** — register the WebView's incoming bridge before loading the page and reject subframes using native sender metadata, including calls to the WKWebView fallback.
- **`theme.dart`**, **`widgets.dart`** — shared colors/text styles and small reusable widgets (`MoreRow`, `PlaceholderTab`, `LocaleBadge`) used across tabs.

### The MobiBridge protocol

Two directions, both JSON `{type, ...}` messages:

- **App → Mobi**: `AUTH_CODE` only in reply to `AUTH_REQUEST` on the trusted request-auth page. `OPEN_PROMPT`, `CONNECTIVITY_CHANGE`, `CHANGE_LOCALE`, and `LOGOUT` wait for the WebView to finish loading a trusted non-auth page. Remote posts target Mobi's exact origin.
- **Mobi → app**: `AUTH_REQUEST`, `OPEN_PAGE` (home, benefits, membership, profile, cards), and `OPEN_EXTERNAL_URL` (allowlisted HTTP(S) hosts only, in an in-app browser). The app accepts only the trusted main frame and silently drops unknown or malformed messages.

The [bridge contract](https://github.com/takemobiteam/vercel-ai-demo/blob/505498c0d30479748be0f511cc68b6143b95be08/tests/contracts/bridge/mobi-bridge.md)
specifies a 10-second reply window, a retry screen that still accepts late replies,
and request-auth reloads on sign-back-in or card switch. For remote/legacy
configuration and code source selection, see README.

When changing bridge behavior, update both sides: the Dart handler in `ConciergeTabState` (`concierge_tab.dart`) and the JS in `assets/concierge_demo.html` (which stands in for the real concierge site and should mirror what a real integration would do, so it's useful for manually exercising both message directions).

### Locale

`kLanguageOptions` (in `more_tab.dart`) is the source of truth for supported locales — currently English (`en-US`), French (`fr-CA`), Spanish (`es-LA`), German (`de-DE`), Arabic (`ar-QA`), using hyphenated BCP-47-style codes (not underscore). Locale is switched from the More tab → Language screen, sends `CHANGE_LOCALE` into the WebView, and is mirrored in two separate on-screen indicators that must be kept in sync manually if the format changes: the Flutter-side `LocaleBadge` pill (top-right overlay, all tabs, in `widgets.dart`) and the HTML page's own `#locale-badge` span in its `<h1>`.

### Env / config

Dart-define files (`.env.json`, `.env.local.json`) supply `CONCIERGE_URL`, `CONCIERGE_SOURCE` and test credential settings at build/run time and are gitignored, since values here may be personal (e.g. a dev's own tunnel URL). `.env.json.example` and `.env.local.json.example` are checked in with placeholder values — copy and rename to get started (see README).
