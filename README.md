# Localhost web-view wrapper (iOS)

A tiny iOS app that loads a site through a loopback HTTP proxy, so the page's
origin is `http://localhost`. Some sites only enable features (for example
Google / X sign-in through Firebase) on an allow-listed set of origins that
includes `localhost` but not arbitrary custom domains; serving the site via
`localhost` lets those work inside a home-screen app.

The target site is **entered on first launch and stored on the device** — it
is not compiled into the app or committed here. Shake the device to change it.

## What works

- Any site, full screen, with its own home-screen icon.
- **Email / password sign-in** — works normally.
- **Google / X sign-in** — *best effort, not guaranteed.* The proxy puts the
  page on `localhost` (so Firebase's domain check passes) and the app sends a
  Safari user-agent to try to pass Google's block on OAuth inside embedded web
  views (`disallowed_useragent`). Google can still refuse — it's their policy.
  If it does, use email sign-in instead.

## How it is built

No Mac required. GitHub Actions builds it on a macOS runner
(`.github/workflows/ios-ipa.yml`, free for public repos). Every push to
`Sources/**`, `Resources/**` or `project.yml` — or a manual **Run workflow** —
produces an **unsigned** `PAC-unsigned.ipa` as a build artifact. XcodeGen
generates the Xcode project from `project.yml`; the only dependency is
[Swifter](https://github.com/httpswift/swifter).

## Install with Sideloadly (Windows + an Apple Developer account)

1. **Actions → Build iOS IPA → latest run → Artifacts → `PAC-unsigned-ipa`**,
   download and unzip to get `PAC-unsigned.ipa`.
2. Install [Sideloadly](https://sideloadly.io/) and plug in the iPhone.
3. Drag the `.ipa` in, enter your Apple ID, start. Sideloadly re-signs with
   your account and installs.
4. iPhone: **Settings → General → VPN & Device Management**, trust your
   developer profile.
5. Launch the app and enter your site URL when prompted.

With a paid Apple Developer account the signing lasts a year; on a free Apple
ID it expires after 7 days.

## Notes

- The app loads `http://localhost:8793`. If the screen stays blank, the likely
  cause is `localhost` resolving to IPv6 `::1` first while the proxy listens on
  IPv4 `127.0.0.1`; open an issue and it can bind both.
- Only HTTP is proxied. A site's own WebSocket and third-party sign-in popups
  connect directly.
- Untested on a physical device by the author.
