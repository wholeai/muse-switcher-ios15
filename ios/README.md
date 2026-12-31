# Muse Switcher for iOS

A personal native iOS version of Muse Switcher. Not on the App Store — build it
yourself in Xcode, or install the ready-made `.ipa` from Releases with no Mac
at all (see [Install without a Mac](docs/INSTALL-WITHOUT-MAC.md)).

It shows the **real desktop muse.ai UI** (Spaces, Library, checking Muse's work,
everything) inside a native shell. Each account keeps its own cookies so you
can switch accounts without signing in again each time.

## Features

- **Desktop muse.ai in a native shell** — the web view requests the desktop site,
  so you get the full desktop UI, not the mobile relay UI.
- **Per-account cookies** — iOS 17+ uses a persistent WebKit store per
  account. iOS 15/16 saves a separate cookie snapshot per account and reloads
  the page when switching. WebKit localStorage, IndexedDB and other non-cookie
  website data are shared on iOS 15/16; this is not a security boundary.
- **Dashboard home** — account cards with login status and quota bars (free
  plan and additional token, read the same way as the desktop app), plus the
  account with the most quota left up top.
- **Group chats at desktop parity** — persistent groups with as many members
  as you have accounts, `@all` / `@member` mentions with a picker,
  Parallel/Review/A2A modes, roles, shared context, skills, and `@Muse`
  auto-select by remaining quota. iOS 17+ runs up to 3 accounts at once;
  iOS 15/16 runs one at a time. The rest queue visibly and still answer.
- **Add accounts** — log in inside the app, or import cookies (JSON array,
  Netscape cookies.txt, or a raw `Cookie:` header, e.g. from the Cookie Editor
  extension on your Mac).
- **Reorder, rename, delete** accounts, including multi-select delete. The
  cookie import screen has a step-by-step tutorial built in.
- **Plain cookies backup (JSON)** — export all accounts, import a backup.
  The format is identical to the Mac app's, so backups move between the Mac
  and iPhone apps.

## Install without a Mac (Windows + iPhone)

No Mac? Every release also ships an **unsigned `.ipa`**, built by GitHub
Actions. Download it from
[Releases](https://github.com/fallahibagaskara/muse-switcher/releases),
sign and install it from a Windows PC with Sideloadly or AltStore using your
own free Apple ID, and refresh it once a week (Apple's 7-day rule for free
signing — your accounts stay). Full beginner guide, English and Bahasa
Indonesia: **[docs/INSTALL-WITHOUT-MAC.md](docs/INSTALL-WITHOUT-MAC.md)**.

## Requirements (building it yourself)

- A Mac with **Xcode 16** (free from the App Store)
- An iPhone with **iOS 15 or later**
- An Apple ID (free) for personal installation

## Build & install (Xcode, free Apple ID)

1. Clone this repo and open `ios/MuseSwitcher.xcodeproj` in Xcode.
2. Select the **MuseSwitcher** target → **Signing & Capabilities** → check
   **Automatically manage signing** and pick your personal Team (your Apple ID).
   If Xcode complains about the bundle identifier, change it to something
   unique, e.g. `com.<yourname>.muse-switcher`.
3. Connect your iPhone with a cable, select it as the run destination
   (top bar, next to the scheme), then press **Run** (⌘R).
4. On the iPhone, go to **Settings → General → VPN & Device Management**,
   trust your Apple ID as a developer, then open the app.

Apps installed with a free Apple ID expire after **7 days**. Re-run from Xcode
to refresh, or use AltStore (it refreshes automatically over Wi-Fi).

## CI

Pushes to `main` that touch `ios/` build the app for the iOS Simulator on
GitHub Actions (`.github/workflows/build-ios.yml` at the repo root, unsigned).
Green CI means the project compiles.

The **Build unsigned iOS 15 IPA** workflow (`.github/workflows/ios15-build.yml`)
uses `macos-14` to produce `MuseSwitcher-ios15-unsigned.ipa` for arm64 phones.
Download the artifact from the workflow run and extract the IPA. On an iOS 15.8
phone with TrollStore already installed, open the IPA with TrollStore. An
unsigned IPA cannot be installed directly by stock iOS.

Releases are shared with the desktop app: one version, one GitHub Release,
macOS + Windows + iOS assets together (shared version numbers from v1.7.4 on;
this app was v1.3.0 in its old repo). A version tag also runs
`.github/workflows/release-ios.yml`: a Release build for real iPhones with
signing off, packaged as `MuseSwitcher-<version>-unsigned.ipa` and attached
to that same release. The workflow can also be run manually to get the `.ipa`
as an artifact without making a release.

## What it is not (yet)

- No Phone Link relay (this app *is* the phone client) and no desktop
  external-agent API/CLI. Group skills are manual per group — there is no
  skill library on iOS yet. Keep group chats on screen while answers come in,
  because iOS puts hidden web views to sleep.
- On iOS 15/16, dedicated proxies and their connection test are unavailable;
  accounts use the normal system connection. Auto-approve cannot watch multiple
  hidden accounts; it runs on the open account page only.
- No App Store distribution by design.

## License

MIT, same as the rest of this repository — see [`../LICENSE`](../LICENSE).

<!-- iOS 15 build -->

<!-- retrigger 2 -->

<!-- retrigger 3 -->
