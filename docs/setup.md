# Building and shipping Neron

Neron ships through TestFlight only. GitHub Actions in [akireev13/ikai](https://github.com/akireev13/ikai) builds it on a macOS runner and uploads it; nothing is built on the Linux server, and no Mac is needed.

Neron is a separate app from AK.AI: its own bundle ids, URL scheme, keychain, server and icon, so both install side by side on one iPhone and one Mac.

| | |
|---|---|
| App name on devices | Neron (the project, targets, scheme and Swift module keep the code name Akai) |
| Mac app | `Neron.app` (product name `Neron`, module name `Akai`; it was `IKAI.app` before 1.1), so it sits next to AK.AI's `Akai.app` in Applications |
| Bundle ids | `dev.kireyeu.ikai` (iPhone, iPad and Mac, one multiplatform target), `dev.kireyeu.ikai.watchkitapp` (Apple Watch) |
| URL scheme | `ikai://` (`ikai://pair?link=<pairing link>` or `ikai://pair?server=<url>&code=<code>`) |
| Minimum OS | iOS 17, macOS 14, watchOS 10 |
| Server | `https://ikai.kireyeu.dev` by default; another one can be typed on the sign-in screen (“Server: …”) |

## Shipping

1. Push to `main` of `akireev13/ikai`.
2. Run the TestFlight workflow: Actions → TestFlight → Run workflow (or `gh workflow run TestFlight -R akireev13/ikai -f platforms=both`).
3. Once the build has reached TestFlight, tell people what changed: add it to `changelog/ikai-hub.md` in claude-hub, with the version in brackets after the title, and publish with `deploy/changelog.sh` there. The server needs no restart and the app no new build.

## What's New

Settings → What's New lists the changes of the app and the server by date. The app asks the server for them (`GET /x/changelog`), so the text lives in claude-hub only; the row shows when the server's `hub_changelog` capability is on. Claude reads the same list when someone asks why Neron behaves differently.

The app sends its version and build with every request (`X-App-Version: 1.11 (13.1)`). The server adds it to a complaint, and Claude compares it with the versions in the list.

## Builds

- **Build check** (`.github/workflows/build.yml`): every push to `main` and every pull request compiles the iPhone, iPad and Apple Watch apps and the Mac app without signing. One run at a time per branch; a newer push cancels the older run.
- **TestFlight** (`.github/workflows/testflight.yml`): started by hand (Actions → TestFlight → Run workflow, or `gh workflow run TestFlight -f platforms=both`). It archives the iOS app (with the watch app inside) and the Mac app, signs them automatically with the App Store Connect API key and uploads both to TestFlight for internal testing. Both workflows run on the `macos-26` runner with its default Xcode (26.x): App Store Connect accepts iOS apps only when they are built with the iOS 26 SDK or later. The build number is `<run number>.<attempt>`; the version is 1.0.
- **Mac E2E** (`.github/workflows/mac-e2e.yml`): started by hand (`gh workflow run "Mac E2E"`) or by a push to `check/mac-e2e`. It builds the Mac app in Debug with `.github/e2e/Akai-e2e.entitlements` (the app's own entitlements plus `~/AkaiE2E/`), connects it to the server with the test account `ci-mac` (Actions secret `AKAI_E2E_KEY`), shares `~/AkaiE2E` and checks every file tool and `run` in sandbox and then full mode through `POST /x/mac/call` (`.github/e2e/mac_e2e.py`). It ends by forgetting the CI Mac on the server. The report and screenshots are in the run's `mac-e2e` artifact.
- **TestFlight status** (`.github/workflows/testflight-status.yml`, Linux runner): makes sure the internal group “Me” exists with access to all builds and that the account holder is in it, waits for the latest iOS and Mac builds to finish processing and prints their state, then lists every tester group (name, internal or external, number of testers) and whether it has each of those builds. The signing team is `KMW2MBWU83`, one project-wide build setting that both targets inherit.

## One-time setup (no Mac needed)

1. **Bundle id.** [developer.apple.com](https://developer.apple.com/account/resources/identifiers/list) → Certificates, Identifiers & Profiles → Identifiers → “+” → App IDs → App → description `IKAI`, explicit Bundle ID `dev.kireyeu.ikai` → Continue → Register. (The watch id `dev.kireyeu.ikai.watchkitapp` is registered by the first upload run.)
2. **App record.** [App Store Connect](https://appstoreconnect.apple.com) → Apps → “+” → New App:
   - Platforms: **iOS** and **macOS**;
   - Name: `IKAI` at first, renamed for 1.1 with the “TestFlight status” workflow (`app_name`); the name under the icon is “Neron” (“Нерон” in Russian) either way;
   - Primary language: Russian;
   - Bundle ID: `dev.kireyeu.ikai`;
   - SKU: `ikai`;
   - User access: Full access.
3. **API key.** App Store Connect → Users and Access → Integrations → App Store Connect API → Team Keys → “+”: name `GitHub Actions`, access **Admin** (automatic signing creates certificates and profiles, which needs Admin). Download the `.p8` file (it can be downloaded only once) and note the Key ID and the Issuer ID shown above the list. They go into the Actions secrets of `akireev13/ikai`: `ASC_KEY_P8` (the file's text), `ASC_KEY_ID` and `ASC_ISSUER_ID`.
4. **Testers.** App Store Connect → the app → TestFlight → Internal Testing → “+”: a group called “Me”, add yourself, and turn on automatic distribution so every new build reaches you.
5. **Install.** TestFlight on the iPhone and on the Mac shows the app under its App Store Connect name once a build is processed (about 10–30 minutes after the upload). The watch app installs from the iPhone's Watch app → Available Apps, or by itself if automatic app install is on.

Xcode Cloud also works with this project (`ci_scripts/ci_post_clone.sh` is ready for it), but it needs a one-time setup in Xcode on a Mac and is not used.

## Signing in

- On a new device the app shows “Enter a code”, “Scan QR code” (iPhone) or “Paste a link” (Mac), and “Sign in with Google” once Google sign-in is configured.
- A code for the first device comes from the server: `sudo hub add-device <name>` prints a one-time link and an eight-character code.
- Every next device: Settings → Devices → Add a device on a device that is already signed in, then scan the QR code or type the code.
- The Apple Watch gets its own key from the iPhone automatically.

## Google sign-in

The app signs in with Google through the system browser sheet (no Google SDK), with PKCE. It uses the iOS OAuth client `542683373907-7krb7tp4i74hiftf4eda5be1cjv05sc1.apps.googleusercontent.com` (build setting `AKAI_GOOGLE_CLIENT_ID` of the Akai target), the same client AK.AI uses; the native Mac app has the same bundle id and uses the same client. The id token's audience is that client id, which the server accepts, so no web client is needed: `AKAI_GOOGLE_SERVER_CLIENT_ID` stays empty. If it is ever set, the app asks Google for a token for that audience instead. While `AKAI_GOOGLE_CLIENT_ID` is empty the Google button is hidden.

## Package versions

Swift packages are pinned in `Akai.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`. GitHub Actions caches the resolved packages by this file; `ci_scripts/ci_post_clone.sh` lets Xcode Cloud resolve them again if the file falls behind the project.
