# Native security checklist (M7)

Sign-off against web PLAN crypto (§10) and this repo’s native threat deltas
(PLAN §13 / `docs/threat-model-native.md`). Check an item only when verified
in code or by a named manual step — not by assumption.

## Crypto (web §10 / ALG = 1)

- [x] 256-bit symmetric keys only; suite ALG = 1
- [x] Shared crypto vectors pass in CI (`DayruleTests` / `docs/shared/`)
- [x] Account key in `sodium_malloc`, zeroed on lock (`CryptoActor`); encrypt/decrypt/wrap borrow via `SecureBuffer.withUnsafeBytes` (decision 60)
- [x] Device wrap: random 256-bit Keychain key, `WhenUnlockedThisDeviceOnly` (no Secure Enclave)
- [x] Biometric wrap: `WhenPasscodeSetThisDeviceOnly` + `.biometryCurrentSet`; gate is Keychain read
- [x] Passkey PRF unlock is device-local wrap only (no server PRF material)
- [x] KDF floor refused for server-supplied params below the web floor
- [x] HIBP range API only (k-anonymity, fails open; never via Dayrule API)
- [x] Unknown `alg` records held opaque; UI shows “Update Dayrule”

## At rest / backups (PLAN §12–§13)

- [x] Local store is ciphertext only (GRDB)
- [x] iOS ciphertext file protection `completeUntilFirstUserAuthentication`
- [x] Session + wrap keys are `ThisDeviceOnly` (not iCloud Keychain)
- [x] Threat model documents backup posture (`docs/threat-model-native.md`)
- [x] Settings warns that exports are plaintext; backups can’t unlock elsewhere

## Network / sync

- [x] Bearer + `X-Dayrule-Client: ios|macos/<build>`
- [x] Production host is `dayrule.app` only (local server in Debug)
- [x] `DAYRULE_API` and `DAYRULE_MEMORY_KEYCHAIN` are `#if DEBUG` (Release always production + SecItem; PLAN §9.6 / decision 16)
- [x] `NSAllowsLocalNetworking` is Debug-only (`DAYRULE_DEBUG_ATS` Info.plist preprocess; PLAN §9.6)
- [x] No APNs; reminders are local notifications only
- [x] `x-vercel-mitigated` → plain-English rate-limit copy
- [x] HTTP `426` / `upgrade_required` → stop sync, keep data, “Update Dayrule”
- [x] Certificate pinning deferred until Cloudflare (or equivalent) terminates TLS (PLAN decision 27 / §18.3); no pin code while Vercel alone issues the leaf

## System surfaces (must stay content-free)

- [x] Privacy cover on scene `.inactive` (iOS) / app resign-active (macOS); `PrivacyCoverPolicy` + idle auto-lock unit tests (`docs/security-audit-2026-11-10.md`)
- [x] iOS privacy cover shows only while the vault is unlocked (or recovery words are on screen), is inserted with **no animation** so the app-switcher snapshot never catches a half-faded frame, and fades only on reveal (`DayruleApp.privacyCoverNeeded` / `setPrivacyCover`)
- [x] Auto-lock after 15 min idle (unless stay-unlocked): the idle timer resets on unlock, on return to the foreground and on real user activity only (edits; on macOS key, click and scroll), throttled to once every 10s; sync, polls and merges never reset it (`AppModel.noteUserActivity` / `bumpIdle`)
- [x] No Spotlight / Siri / Handoff / content widgets donations in code
- [x] Count-only Home Screen / Lock Screen widgets (decision 76): App Group publishes Inbox/Today/overdue/Scheduled open counts only; cleared on lock, sign-out, and account deletion (`WidgetCountsStore`; never titles)
- [x] Notification titles opt-in; default body is time-only
- [x] No third-party analytics / crash / ad SDKs; optional own
  `POST /api/v1/errors` (message/stack/build only; decision 77)
- [x] iOS refuses third-party keyboard extensions (`DayruleAppDelegate` / PLAN §8.7) so recovery words are not delivered to a Full Access keyboard

## Manual / release gates

- [x] Internal TestFlight / ASC upload history: **0.1.2 (30)** iOS+Mac (2026-11-16); prior **(29)** / **(28)** / **0.1.1 (27)** / **(26)**. **0.1.3 (32)** archived + uploaded 2026-11-21 (Mac wake remount + Gate Passwords AutoFill). **0.1.4** store cut: iOS build **37**, Mac build **35** (Today deadline/When chip parity + shared lock + interim polish; list type / PrivacyCover `#32` held for next version). **0.1.5** iOS+Mac build **38** archived + uploaded 2026-12-05 (list type / PrivacyCover `#32`, text size, crash reports, a11y Dynamic Type polish, Add Done pill). **0.1.6** iOS+Mac build **42** archived + uploaded 2026-12-16 (empty Inbox prompt + Add focus; Share/Widget CFBundleVersion aligned). **0.1.6** iOS+Mac build **43** archived + uploaded 2026-12-17 (Add When chips on focused Add). **0.1.6** iOS+Mac build **44** archived + uploaded 2026-12-21 (Mac blank window, list rails, project notes, and the full update sentence). **0.1.6** iOS+Mac build **45** archived + uploaded 2026-12-23 (iPhone compact list alignment, listing-capture identity checks, Mac capture window pick, Gate/Inbox accessibility labels). **0.1.6** iOS+Mac build **46** archived + uploaded 2026-12-24 (iOS About git commit stamp). **0.1.6** iOS+Mac build **47** archived + uploaded 2027-01-01 (iOS list drag crash fix).
- [x] App Store **0.1.1** / **0.1.2** / **0.1.3** approved (trains closed). **0.1.4** iOS build **37** Ready for Distribution (2026-11-27); Mac build **35** in review (expected shortly). **0.1.5** build **38**: iOS and Mac Ready for Sale (Mac cleared review; floors raised 2026-12-17).
- [x] AASA served for `webcredentials:dayrule.app` (passkey QA; live `application/json` on dayrule.app)
- [x] Native passkey second-step sign-in (platform assertion after password; recovery still both factors)
- [x] In-app account deletion (`DELETE /api/v1/account` + wipe local DB / Keychain wraps)
- [x] App Review demo account — runbook `docs/app-review-demo.md` (no second step; credentials only in App Store Connect; maintained for resubmits)
- [x] Privacy nutrition label (App Store Connect) — filled for the shipped iOS + Mac store apps
- [x] French encryption declaration / export-compliance — answered for the shipped store submissions
- [x] Mac App Store packaging — `docs/mac-app-store.md` (**0.1.5** Mac **38** with iOS **38**; TF next cut **0.1.6** build **48+**)
- [x] Server `MIN_IOS_BUILD` / `MIN_MACOS_BUILD` → `426` / `upgrade_required` middleware (web decision 37; client maps to needsUpdate in `AppModel`). **Ops (2026-11-23):** production floors raised to **32** (retire builds below **0.1.3**). **Ops (2026-12-06):** production `MIN_IOS_BUILD` **38** (0.1.5 Ready for Sale); `MIN_MACOS_BUILD` **35** (0.1.4 floor until 0.1.5 Mac clears review → then raise to **38**). **Ops (2026-12-16):** floors unchanged — Mac **0.1.5** still Ready for Review. **Ops (2026-12-17):** Mac **0.1.5** Ready for Sale; production `MIN_MACOS_BUILD` raised to **38** (both platforms floor at 0.1.5 / build 38). **Ops (2026-12-21):** production `MIN_MACOS_BUILD` lowered to **35** so Mac **0.1.4** can sync; `MIN_IOS_BUILD` remains **38**.

**Signed off:** M7 code items and the 0.1.x App Store / Mac App Store release gates above. Revisit nutrition / encryption / demo-account ASC fields only when submitting a new store version.
