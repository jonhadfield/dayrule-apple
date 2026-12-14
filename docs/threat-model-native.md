# Dayrule native (iOS + macOS) — threat model deltas

Reviewed with M0; broadened for macOS with the multiplatform target. The
web threat model in the companion Dayrule web repo (`docs/threat-model.md`)
still applies. This file only records **device-specific** differences.

## Trust boundary

The unlocked app process is trusted for content (same role as the unlocked
browser). The Go API and Neon remain untrusted for plaintext. App Store /
Mac App Store binaries are signed by Apple under our team certificate;
unlike the web app there is no per-build hash verification published for
users to check.

## At rest on device

| Asset | Where |
|---|---|
| Record ciphertext | Application Support SQLite (GRDB) — ciphertext only (from M4); iOS file protection `completeUntilFirstUserAuthentication` |
| Account key | `sodium_malloc` inside `CryptoActor` while unlocked; wiped on lock |
| Device wrap key | Keychain, `WhenUnlockedThisDeviceOnly`, random 256-bit — **never** iCloud Keychain. `DAYRULE_MEMORY_KEYCHAIN` is Debug-only; Release always uses SecItem. |
| Biometric wrap key | Keychain, `WhenPasscodeSetThisDeviceOnly` + `.biometryCurrentSet` |
| Session token | Keychain (from M2), `WhenUnlockedThisDeviceOnly` — never logged |
| Recovery phrase / password | Never persisted; SecureField copies are best-effort only |

## Backups (iCloud / Finder / iTunes)

Device backups may include the SQLite file (ciphertext only). They do **not**
include the device or biometric wrap keys (`ThisDeviceOnly` Keychain). Restoring
a backup onto another device therefore yields ciphertext the new device cannot
unwrap until the user signs in with password (or recovery) and re-derives keys.
Explicit Export (Settings → Your data) is plaintext by design — warn in UI.
Stay-unlocked / biometric / passkey wraps are per-device and not part of the
synced vault.

## Shared residual risks (iOS + macOS)

- **Unlocked device / malware** with the OS account — out of scope (same as
  an unlocked browser profile).
- **Scene snapshots** — privacy cover on `.inactive` (iOS) / app resign-active
  (macOS) so app-switcher / Mission Control snapshots never show content
  (PLAN §8.7). Cover only when the phase holds vault or recovery UI.
- **Stay-unlocked BG silent unlock** — when stay-unlocked and reminders are
  on, BGAppRefresh may device-wrap-unlock → reschedule → re-lock while the
  UI stays locked (PLAN §11). That briefly expands AK/plaintext residency
  in the process by design; it is not a silent regression.
- **Local notification titles** — when the user opts in, the OS stores the
  title in its notification store as device-local plaintext (no server
  `PUT /reminders`). Default bodies stay content-free (PLAN §11).
- **No Secure Enclave wrap** — SE is P-256 only; wrapping the AK under it
  would be classical public-key crypto (decision 10). Device wrap stays
  symmetric in the Keychain.
- **Swift `String` / `Data`** cannot be reliably zeroed after use; only
  `sodium_malloc` key buffers are wiped. Encrypt/decrypt/wrap paths borrow
  the AK via `SecureBuffer.withUnsafeBytes` and must not copy it into a
  long-lived `[UInt8]` heap buffer (decision 60). Transient arrays still
  appear at unlock (unwrap → `hold`) and in SwiftUI `SecureField` copies.
- **TLS pinning** — not used yet. System TLS to `dayrule.app` only.
  Pinning waits until Cloudflare (or equivalent) terminates client TLS
  with a key we control (PLAN decision 27); pinning Vercel-rotated
  leafs is intentionally avoided.
- **Crash reports** — uncaught Objective-C exceptions may `POST /api/v1/errors`
  with a clipped message, optional stack, build id and user-agent (web
  decision 10 / native decision 77). No Bearer on that path; never to-do
  bodies. Fail open. Swift `fatalError` / signals are not captured (same
  class of residual as web window handlers vs process crashes). No
  MetricKit and no third-party crash SDK.
- **Plaintext export** — Settings → Your data export is plaintext by design;
  the UI warns. Not an at-rest store bypass.

## iOS-specific

- Third-party keyboards are refused app-wide
  (`shouldAllowExtensionPointIdentifier` → `.keyboard`; UIKit has no
  per-field hook). Password fields also use `SecureField`.
- Recovery-phrase copy uses an expiring `UIPasteboard` item (60s) so the
  phrase can be pasted into a password manager; it is not local-only.
- **Home Screen count widget** (decision 76) — App Group `UserDefaults`
  holds Inbox/Today **open counts only** (never titles). Cleared on lock,
  sign-out, and account deletion so a locked device does not advertise
  membership.
- **Apple Calendar overlay** (Settings → Calendar) — optional EventKit
  read of calendars the user selects. Event titles/times and account
  source labels live in process memory for Today / Scheduled only;
  UserDefaults remembers calendar identifiers only (never titles or
  source names). Nothing is synced, written into the vault, or sent to
  Dayrule’s servers. Cleared when the user taps Clear.

## macOS-specific

- Sandboxed Mac builds use network-client entitlement only; Keychain items
  stay in the app's sandbox.
- Launch reads one combined session SecItem (Bearer + cached account) plus
  device wrap only when stay-unlocked silent unlock runs (biometric wrap only
  on that unlock path). They are silent when the login keychain is unlocked
  **and** the binary’s code signature matches the one that created the items.
  Switching Debug ↔ App Store / Developer ID can produce one “wants to use
  your confidential information” dialog **per item**; choose Always Allow for
  that exact binary, or stick to one signed build. Older builds stored token
  and cached account as two items (two prompts); current builds migrate to
  one item on first successful read.
- Recovery-phrase copy writes to `NSPasteboard` and clears after 60s when
  the content is unchanged (no iOS-style local-only / expiration API).
- An unlocked Mac login session is a larger physical-access surface than a
  locked phone; stay-unlocked must explain that trade-off in Settings.
- `DAYRULE_API` is ignored in Release, so launching the Mac binary with a
  custom URL cannot send credentials off `dayrule.app`.

## Input hygiene

Password and recovery fields refuse autocorrect. iOS refuses third-party
keyboards app-wide. Recovery-phrase copy is allowed for paste into a
password manager and never stays on the pasteboard indefinitely (60s).
