# Mac App Store packaging

Dayrule is one multiplatform target (`iOS` + `macOS`). Mac chrome follows
PLAN §6.6; this note is the packaging checklist for a Mac App Store /
TestFlight upload (after the iPhone critical path).

## Already in the binary

| Item | Where |
|---|---|
| App Sandbox | `Dayrule/Resources/Dayrule.entitlements` |
| Outgoing network | `com.apple.security.network.client` |
| User-selected files (export / import) | `com.apple.security.files.user-selected.read-write` |
| Passkey Associated Domains | `webcredentials:dayrule.app` |
| Productivity category | `LSApplicationCategoryType` in `Info.plist` |
| Default window | 1280×800 (ASC minimum Mac screenshot size) |
| Menus | Settings ⌘,, Lock ⇧⌘L, Find ⌘F, Undo/Redo ⌘Z/⇧⌘Z, New To-Do ⌘N / Today ⇧⌘N / Tomorrow ⇧⌘Y, New Project ⌥⌘N, New Area ⌥⌘A, Move to Today ⇧⌘T / Tomorrow ⌥⌘T / Backlog ⇧⌘B / Not now ⌥⌘B / Trash ⌘⌫ (multi-select), Help ⌘?, About (version/build/commit). Close dismisses sheets first; last window quits (PLAN §6.6 / decisions 29, 36, 52, 55, 56). |

## Before Add for Review (Mac)

The 0.1.x Mac App Store release already cleared review. Use this list for
the **next** Mac submission (keep iOS and Mac on the same
`MARKETING_VERSION` / a `CURRENT_PROJECT_VERSION` at least as new as the
iPhone build you care about). **0.1.5** Mac+iOS build **38** uploaded
2026-12-05; iOS and Mac Ready for Sale (Mac cleared review by 2026-12-17;
list type / PrivacyCover `#32`, text size, crash reports, a11y Dynamic
Type polish, Add Done pill). (**0.1.4** / earlier trains as noted in
`docs/security-checklist.md`.) Production floors are `MIN_IOS_BUILD` **38**
and `MIN_MACOS_BUILD` **35**.
**0.1.6** iOS+Mac build **44** archived + uploaded 2026-12-21. **0.1.6** iOS+Mac build **45** archived + uploaded 2026-12-23 (iPhone compact list alignment, listing-capture identity checks, Mac capture window pick, Gate/Inbox accessibility labels). **0.1.6** iOS+Mac build **46** archived + uploaded 2026-12-24 (iOS About git commit stamp). **0.1.6** iOS+Mac build **47** archived + uploaded 2027-01-01 (iOS list drag crash fix). Next store/TF cut from **0.1.6** / build **48+**.

1. **Archive + upload** the next Mac build when cutting again. Organizer:
   **Distribute App → App Store Connect**. The local keychain may only have
   Apple Development + Developer ID; Xcode re-signs for the Mac App Store on
   upload if the team can issue **Apple Distribution**.
2. **Screenshots** — prefer the Mac agent driver (not App Review creds):

   ```bash
   # Debug Dayrule.app under DerivedData/Dayrule-*/Build/Products/Debug/
   python3 scripts/capture-mac-agent.py agent-creds.txt
   ```

   Uses System Events + HID clicks against the **agent** vault
   (`agent-creds.txt` — see `docs/agent-test-account.md`). Needs
   **Accessibility** for Terminal/your shell (System Settings → Privacy &
   Security → Accessibility) — Cursor’s integrated shell often lacks it.
   Recapture skips dense seed unless `SEED=1`. A stay-unlocked Debug session
   skips the password gate only after Settings shows the agent email from
   `agent-creds.txt`. Quit any other Mac Dayrule before re-running.
   Handles the DEBUG gate with Advanced collapsed (email + password;
   production API is the default), dismisses password autofill, and waits
   for Kitchen before writing PNGs to `docs/app-store-screenshots/macos/`.
   (Re-capture when the chrome changes enough to matter for ASC; 0.1.3 kept
   the prior shot set.)

   Fallbacks when the Python path is awkward: UITest via
   `CAPTURE=macos scripts/capture-app-store-screenshots.sh agent-creds.txt`
   (Xcode needs Accessibility; stay-unlocked sessions often miss
   `gate.email`), or `scripts/capture-mac-asc-applescript.sh` after a Debug
   build.

   Upload sizes Apple lists for Mac (commonly 1280×800, 1440×900,
   2560×1600 / 2880×1800). Window captures are Retina-scaled (2784×1824);
   resize before ASC (`macos-2560x1600/` is gitignored):

   ```bash
   mkdir -p docs/app-store-screenshots/macos-2560x1600
   for f in docs/app-store-screenshots/macos/*.png; do
     sips -z 1600 2560 "$f" --out "docs/app-store-screenshots/macos-2560x1600/$(basename "$f")"
   done
   ```

3. **App Review Information** — same demo account as iOS is fine. Paste the
   Mac bullet from `docs/app-review-demo.md` (sidebar not tabs; New List;
   ⇧⌘L / ⌘, / ⌘F).
4. **Copyright** — same as iOS (`2026 Jon Hadfield` unless that changes).
5. **Privacy nutrition label / encryption** — same answers as iOS for this
   binary; Mac does not add analytics.

## Intentionally deferred (PLAN)

- Extra ⌘ shortcuts and multi-window (PLAN §6.6)
- Mac-first IA that differs from iPad/desktop web

## Related

- iOS App Review demo: `docs/app-review-demo.md`
- Security checklist: `docs/security-checklist.md`
