#!/usr/bin/env python3
"""Mac ASC screenshots for the agent test account only.

Uses System Events + HID clicks + screencapture. Project rows are not in the
AX tree — gate is selecting Kitchen via coordinates under Trash (seeded
agent vault). Never uses App Review creds.

Env:
  SEED=1 — force dense re-seed. Default is skip seed when the agent vault
    already has Kitchen / sample titles (recapture used to stack duplicates).
  SKIP_SEED=1 — explicit skip. Never seeds, even if Today looks sparse
    or the sparsity probe fails.
  KEEP_SHOTS=1 — do not delete existing PNGs at start (retry Kitchen etc.).
  ONLY_SHOTS=05,06 — comma list of shot stems to capture (implies KEEP_SHOTS).
  DAYRULE_APP — path to Debug Dayrule.app (else newest DerivedData Debug).
  SCREENSHOT_DIR — output directory (default docs/app-store-screenshots/macos).
  Capture launches Debug Dayrule with DAYRULE_ASC_CAPTURE=1 so the editor
  shot does not autofocus or select the title.
  A stay-unlocked restore is reused only when Settings shows the agent email.
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CREDS = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "agent-creds.txt"
OUT = Path(
    __import__("os").environ.get(
        "SCREENSHOT_DIR", str(ROOT / "docs/app-store-screenshots/macos")
    )
)
WINID = Path("/tmp/dayrule-winid")
CLICK = Path("/tmp/dayrule-click")
RCLICK = Path("/tmp/dayrule-rclick")
AXFOCUS = Path("/tmp/dayrule-axfocus")
AXPRESS = Path("/tmp/dayrule-axpress")
AXHAS = Path("/tmp/dayrule-axhas")
AXFRAME = Path("/tmp/dayrule-axidframe")
AXTITLES = Path("/tmp/dayrule-axtitles")
API = "https://dayrule.app"


def run_as(script: str, timeout: float = 20) -> str:
    try:
        r = subprocess.run(
            ["osascript", "-e", script],
            capture_output=True,
            text=True,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired as e:
        raise RuntimeError("osascript timed out") from e
    if r.returncode:
        raise RuntimeError(r.stderr.strip() or r.stdout.strip() or "osascript failed")
    return r.stdout.strip()


def mac_dayrule_commands() -> list[tuple[int, str]]:
    """Mac Dayrule PIDs only. Simulator processes are left alone."""
    r = subprocess.run(
        ["ps", "-axo", "pid=,command="], capture_output=True, text=True
    )
    rows: list[tuple[int, str]] = []
    for line in r.stdout.splitlines():
        s = line.strip()
        if not s:
            continue
        pid_s, _, cmd = s.partition(" ")
        if "CoreSimulator" in cmd:
            continue
        if "/Dayrule.app/Contents/MacOS/Dayrule" in cmd and "DayruleWidget" not in cmd:
            rows.append((int(pid_s), cmd))
    return rows


def prepare_mac_dayrule(app: Path) -> None:
    """Quit a leftover capture Debug build. Never kill another Mac Dayrule."""
    needle = str((app / "Contents/MacOS/Dayrule").resolve())
    foreign: list[str] = []
    ours: list[int] = []
    for pid, cmd in mac_dayrule_commands():
        if needle in cmd or str(app.resolve()) in cmd:
            ours.append(pid)
        else:
            foreign.append(cmd.split(" ", 1)[0])
    if foreign:
        raise SystemExit(
            "another Mac Dayrule is running; quit it yourself before capture"
        )
    for pid in ours:
        subprocess.run(["kill", "-TERM", str(pid)], check=False)
    if ours:
        time.sleep(1)


def sh(*args: str) -> None:
    subprocess.run(args, check=True)


def load_creds() -> tuple[str, str]:
    lines = [
        ln.strip()
        for ln in CREDS.read_text().splitlines()
        if ln.strip() and not ln.strip().startswith("#")
    ]
    if len(lines) < 2:
        raise SystemExit(f"need email+password in {CREDS}")
    email, password = lines[0], lines[1]
    if "appreview" in email.lower():
        raise SystemExit("refusing App Review mailbox")
    return email, password


def find_app() -> Path:
    import glob
    import os

    override = os.environ.get("DAYRULE_APP")
    if override:
        p = Path(override)
        if not p.is_dir():
            raise SystemExit(f"DAYRULE_APP not found: {p}")
        return p

    matches = sorted(
        glob.glob(
            str(
                Path.home()
                / "Library/Developer/Xcode/DerivedData/Dayrule-*/Build/Products/Debug/Dayrule.app"
            )
        )
    )
    if not matches:
        raise SystemExit("Dayrule.app Debug not found")
    # Prefer newest mtime — multiple DerivedData folders may exist.
    return Path(max(matches, key=lambda m: Path(m).stat().st_mtime))


_HELPERS_READY = False


def ensure_helpers() -> None:
    """CGWindowID + HID click + AX focus-by-identifier."""
    global _HELPERS_READY
    if _HELPERS_READY:
        return
    if not (WINID.exists() and WINID.stat().st_mode & 0o111):
        src = Path("/tmp/dayrule-winid.swift")
        src.write_text(
            """
import Cocoa
let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
guard let info = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else { exit(1) }
var bestID = 0
var bestArea = 0.0
for w in info {
  let owner = w[kCGWindowOwnerName as String] as? String ?? ""
  let layer = w[kCGWindowLayer as String] as? Int ?? -1
  guard owner == "Dayrule", layer == 0 else { continue }
  let bounds = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
  let width = bounds["Width"] as? Double ?? 0
  let height = bounds["Height"] as? Double ?? 0
  let area = width * height
  if area > bestArea {
    bestArea = area
    bestID = w[kCGWindowNumber as String] as? Int ?? 0
  }
}
if bestID == 0 { exit(2) }
print(bestID)
exit(0)
"""
        )
        sh("swiftc", str(src), "-o", str(WINID), "-framework", "Cocoa")
    if not (CLICK.exists() and CLICK.stat().st_mode & 0o111):
        src = Path("/tmp/dayrule-click.swift")
        src.write_text(
            """
import Cocoa
let args = CommandLine.arguments
guard args.count >= 3, let x = Double(args[1]), let y = Double(args[2]) else {
  fputs("usage: click x y\\n", stderr); exit(1)
}
let pt = CGPoint(x: x, y: y)
let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: pt, mouseButton: .left)
let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: pt, mouseButton: .left)
down?.post(tap: .cghidEventTap)
usleep(40000)
up?.post(tap: .cghidEventTap)
"""
        )
        sh("swiftc", str(src), "-o", str(CLICK), "-framework", "Cocoa")
    if not (RCLICK.exists() and RCLICK.stat().st_mode & 0o111):
        src = Path("/tmp/dayrule-rclick.swift")
        src.write_text(
            """
import Cocoa
let args = CommandLine.arguments
guard args.count >= 3, let x = Double(args[1]), let y = Double(args[2]) else {
  fputs("usage: rclick x y\\n", stderr); exit(1)
}
let pt = CGPoint(x: x, y: y)
let down = CGEvent(mouseEventSource: nil, mouseType: .rightMouseDown, mouseCursorPosition: pt, mouseButton: .right)
let up = CGEvent(mouseEventSource: nil, mouseType: .rightMouseUp, mouseCursorPosition: pt, mouseButton: .right)
down?.post(tap: .cghidEventTap)
usleep(40000)
up?.post(tap: .cghidEventTap)
"""
        )
        sh("swiftc", str(src), "-o", str(RCLICK), "-framework", "Cocoa")
    if not (AXFOCUS.exists() and AXFOCUS.stat().st_mode & 0o111):
        src = Path("/tmp/dayrule-axfocus.swift")
        src.write_text(
            r"""
import ApplicationServices
import Cocoa
import Foundation

let args = CommandLine.arguments
guard args.count >= 2 else {
  fputs("usage: axfocus <AXIdentifier>\n", stderr); exit(1)
}
let want = args[1]
let trust = AXIsProcessTrustedWithOptions(
  [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
)
guard trust else { fputs("accessibility not trusted\n", stderr); exit(2) }

func children(_ el: AXUIElement) -> [AXUIElement] {
  var raw: CFTypeRef?
  guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &raw) == .success,
        let arr = raw as? [AXUIElement] else { return [] }
  return arr
}

func identifier(of el: AXUIElement) -> String? {
  var raw: CFTypeRef?
  // SwiftUI maps accessibilityIdentifier → AXIdentifier.
  if AXUIElementCopyAttributeValue(el, "AXIdentifier" as CFString, &raw) == .success,
     let s = raw as? String { return s }
  return nil
}

func find(_ root: AXUIElement, id: String, depth: Int = 0) -> AXUIElement? {
  if depth > 40 { return nil }
  if identifier(of: root) == id { return root }
  for c in children(root) {
    if let hit = find(c, id: id, depth: depth + 1) { return hit }
  }
  return nil
}

func macDayrule() -> NSRunningApplication? {
  for app in NSRunningApplication.runningApplications(
    withBundleIdentifier: "uk.co.lessknown.dayrule"
  ) {
    let path = app.executableURL?.path ?? ""
    if path.contains("/Dayrule.app/Contents/MacOS/Dayrule"),
       !path.contains("/CoreSimulator/") {
      return app
    }
  }
  return nil
}

guard let app = macDayrule() else { fputs("Dayrule not running\n", stderr); exit(3) }
let appEl = AXUIElementCreateApplication(app.processIdentifier)
guard let target = find(appEl, id: want) else {
  fputs("missing \(want)\n", stderr); exit(4)
}
AXUIElementSetAttributeValue(target, kAXFocusedAttribute as CFString, kCFBooleanTrue)
// Also raise + press if it's a button-like control.
AXUIElementPerformAction(target, kAXPressAction as CFString)
exit(0)
"""
        )
        sh(
            "swiftc",
            str(src),
            "-o",
            str(AXFOCUS),
            "-framework",
            "Cocoa",
            "-framework",
            "ApplicationServices",
        )
    if not (AXPRESS.exists() and AXPRESS.stat().st_mode & 0o111):
        src = Path("/tmp/dayrule-axpress.swift")
        src.write_text(
            r"""
import ApplicationServices
import Cocoa
import Foundation

let args = CommandLine.arguments
guard args.count >= 2 else {
  fputs("usage: axpress <titlePrefix>\n", stderr); exit(1)
}
let want = args[1]
let trust = AXIsProcessTrustedWithOptions(
  [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
)
guard trust else { fputs("accessibility not trusted\n", stderr); exit(2) }

func children(_ el: AXUIElement) -> [AXUIElement] {
  var raw: CFTypeRef?
  guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &raw) == .success,
        let arr = raw as? [AXUIElement] else { return [] }
  return arr
}

func str(_ el: AXUIElement, _ attr: String) -> String? {
  var raw: CFTypeRef?
  guard AXUIElementCopyAttributeValue(el, attr as CFString, &raw) == .success else { return nil }
  return raw as? String
}

func find(_ root: AXUIElement, depth: Int = 0) -> AXUIElement? {
  if depth > 50 { return nil }
  let desc = str(root, kAXDescriptionAttribute as String) ?? ""
  let title = str(root, kAXTitleAttribute as String) ?? ""
  let id = str(root, "AXIdentifier") ?? ""
  if desc.hasPrefix(want) || title.hasPrefix(want)
      || (id.contains(".todo.") && desc.hasPrefix(want)) {
    return root
  }
  for c in children(root) {
    if let hit = find(c, depth: depth + 1) { return hit }
  }
  return nil
}

func macDayrule() -> NSRunningApplication? {
  for app in NSRunningApplication.runningApplications(
    withBundleIdentifier: "uk.co.lessknown.dayrule"
  ) {
    let path = app.executableURL?.path ?? ""
    if path.contains("/Dayrule.app/Contents/MacOS/Dayrule"),
       !path.contains("/CoreSimulator/") {
      return app
    }
  }
  return nil
}

guard let app = macDayrule() else { fputs("Dayrule not running\n", stderr); exit(3) }
_ = app.activate()
usleep(80_000)
let appEl = AXUIElementCreateApplication(app.processIdentifier)
guard let target = find(appEl) else {
  fputs("missing desc \(want)\n", stderr); exit(4)
}
// Default / press opens the editor (OpenAccessibility on DayruleTodoRow).
AXUIElementPerformAction(target, kAXPressAction as CFString)
exit(0)
"""
        )
        sh(
            "swiftc",
            str(src),
            "-o",
            str(AXPRESS),
            "-framework",
            "Cocoa",
            "-framework",
            "ApplicationServices",
        )
    if not (AXHAS.exists() and AXHAS.stat().st_mode & 0o111):
        src = Path("/tmp/dayrule-axhas.swift")
        src.write_text(
            r"""
import ApplicationServices
import Cocoa
import Foundation

let args = CommandLine.arguments
guard args.count >= 2 else {
  fputs("usage: axhas <AXIdentifier>\n", stderr); exit(1)
}
let want = args[1]
let trust = AXIsProcessTrustedWithOptions(
  [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
)
guard trust else { fputs("accessibility not trusted\n", stderr); exit(2) }

func children(_ el: AXUIElement) -> [AXUIElement] {
  var raw: CFTypeRef?
  guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &raw) == .success,
        let arr = raw as? [AXUIElement] else { return [] }
  return arr
}

func identifier(of el: AXUIElement) -> String? {
  var raw: CFTypeRef?
  guard AXUIElementCopyAttributeValue(el, "AXIdentifier" as CFString, &raw) == .success else {
    return nil
  }
  return raw as? String
}

func find(_ root: AXUIElement, depth: Int = 0) -> Bool {
  if depth > 50 { return false }
  if identifier(of: root) == want { return true }
  return children(root).contains { find($0, depth: depth + 1) }
}

func macDayrule() -> NSRunningApplication? {
  for app in NSRunningApplication.runningApplications(
    withBundleIdentifier: "uk.co.lessknown.dayrule"
  ) {
    let path = app.executableURL?.path ?? ""
    if path.contains("/Dayrule.app/Contents/MacOS/Dayrule"),
       !path.contains("/CoreSimulator/") {
      return app
    }
  }
  return nil
}

guard let app = macDayrule() else {
  fputs("Dayrule not running\n", stderr); exit(3)
}
exit(find(AXUIElementCreateApplication(app.processIdentifier)) ? 0 : 4)
"""
        )
        sh(
            "swiftc",
            str(src),
            "-o",
            str(AXHAS),
            "-framework",
            "Cocoa",
            "-framework",
            "ApplicationServices",
        )
    axframe_src = Path("/tmp/dayrule-axidframe.swift")
    src = axframe_src
    src.write_text(
        r"""
import ApplicationServices
import Cocoa
import Foundation

let args = CommandLine.arguments
guard args.count >= 3 else {
  fputs("usage: axidframe center|ids|value <value>\n", stderr); exit(1)
}
let mode = args[1]
let want = args[2]
let trust = AXIsProcessTrustedWithOptions(
  [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
)
guard trust else { fputs("accessibility not trusted\n", stderr); exit(2) }

func children(_ el: AXUIElement) -> [AXUIElement] {
  var raw: CFTypeRef?
  guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &raw) == .success,
        let arr = raw as? [AXUIElement] else { return [] }
  return arr
}

func identifier(of el: AXUIElement) -> String? {
  var raw: CFTypeRef?
  guard AXUIElementCopyAttributeValue(el, "AXIdentifier" as CFString, &raw) == .success else {
    return nil
  }
  return raw as? String
}

func find(_ root: AXUIElement, id: String, depth: Int = 0) -> AXUIElement? {
  if depth > 60 { return nil }
  AXUIElementSetMessagingTimeout(root, 0.6)
  if identifier(of: root) == id { return root }
  for c in children(root) {
    if let hit = find(c, id: id, depth: depth + 1) { return hit }
  }
  return nil
}

func collect(_ root: AXUIElement, prefix: String, depth: Int, into ids: inout [String]) {
  if depth > 60 { return }
  if let ident = identifier(of: root), ident.hasPrefix(prefix) {
    ids.append(ident)
  }
  for c in children(root) {
    collect(c, prefix: prefix, depth: depth + 1, into: &ids)
  }
}

func frame(of el: AXUIElement) -> (CGPoint, CGSize)? {
  var raw: CFTypeRef?
  var p = CGPoint.zero
  var s = CGSize.zero
  guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &raw) == .success,
        let pv = raw else { return nil }
  AXValueGetValue(pv as! AXValue, .cgPoint, &p)
  raw = nil
  guard AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &raw) == .success,
        let sv = raw else { return nil }
  AXValueGetValue(sv as! AXValue, .cgSize, &s)
  return (p, s)
}

func macDayrule() -> NSRunningApplication? {
  for app in NSRunningApplication.runningApplications(
    withBundleIdentifier: "uk.co.lessknown.dayrule"
  ) {
    let path = app.executableURL?.path ?? ""
    if path.contains("/Dayrule.app/Contents/MacOS/Dayrule"),
       !path.contains("/CoreSimulator/") {
      return app
    }
  }
  return nil
}

guard let app = macDayrule() else {
  fputs("Dayrule not running\n", stderr); exit(3)
}
let root = AXUIElementCreateApplication(app.processIdentifier)

if mode == "center" {
  guard let el = find(root, id: want), let (p, s) = frame(of: el) else {
    fputs("missing \(want)\n", stderr); exit(4)
  }
  print("\(Int(p.x + s.width / 2)),\(Int(p.y + s.height / 2))")
  exit(0)
}
if mode == "ids" {
  var ids: [String] = []
  collect(root, prefix: want, depth: 0, into: &ids)
  for id in ids { print(id) }
  exit(0)
}
if mode == "value" {
  guard let el = find(root, id: want) else {
    fputs("missing \(want)\n", stderr); exit(4)
  }
  func axString(_ attr: CFString) -> String? {
    var raw: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, attr, &raw) == .success else { return nil }
    if let s = raw as? String, !s.isEmpty { return s }
    if let n = raw as? NSNumber { return n.stringValue }
    return nil
  }
  if let s = axString(kAXValueAttribute as CFString)
      ?? axString("AXValueDescription" as CFString)
      ?? axString(kAXTitleAttribute as CFString)
      ?? axString(kAXDescriptionAttribute as CFString) {
    print(s)
    exit(0)
  }
  print("")
  exit(0)
}
fputs("unknown mode \(mode)\n", stderr)
exit(1)
"""
    )
    sh(
        "swiftc",
        str(src),
        "-o",
        str(AXFRAME),
        "-framework",
        "Cocoa",
        "-framework",
        "ApplicationServices",
    )
    titles_src = Path("/tmp/dayrule-axtitles.swift")
    titles_src.write_text(
        r"""
import ApplicationServices
import Cocoa
import Foundation

func macDayrule() -> NSRunningApplication? {
  for app in NSRunningApplication.runningApplications(withBundleIdentifier: "uk.co.lessknown.dayrule") {
    let path = app.executableURL?.path ?? ""
    if path.contains("/Dayrule.app/Contents/MacOS/Dayrule"), !path.contains("/CoreSimulator/") {
      return app
    }
  }
  return nil
}
func children(_ el: AXUIElement) -> [AXUIElement] {
  var raw: CFTypeRef?
  guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &raw) == .success,
        let arr = raw as? [AXUIElement] else { return [] }
  return arr
}
func str(_ el: AXUIElement, _ attr: String) -> String? {
  var raw: CFTypeRef?
  guard AXUIElementCopyAttributeValue(el, attr as CFString, &raw) == .success else { return nil }
  return raw as? String
}
func windows(_ app: AXUIElement) -> [AXUIElement] {
  var raw: CFTypeRef?
  guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &raw) == .success,
        let arr = raw as? [AXUIElement] else { return [] }
  return arr
}
func findOutline(_ root: AXUIElement, depth: Int) -> AXUIElement? {
  if depth > 16 { return nil }
  AXUIElementSetMessagingTimeout(root, 2.0)
  if str(root, kAXRoleAttribute as String) == "AXOutline" {
    let desc = str(root, kAXDescriptionAttribute as String) ?? ""
    if desc != "Sidebar" { return root }
  }
  for c in children(root) {
    if let hit = findOutline(c, depth: depth + 1) { return hit }
  }
  return nil
}
func bareTitle(_ desc: String) -> String {
  if let r = desc.range(of: ", ") { return String(desc[..<r.lowerBound]) }
  return desc
}
func todoTitle(_ row: AXUIElement) -> String? {
  AXUIElementSetMessagingTimeout(row, 2.0)
  for c in children(row) {
    AXUIElementSetMessagingTimeout(c, 2.0)
    let id = str(c, "AXIdentifier") ?? ""
    if id.hasPrefix("list.todo.") || id.hasPrefix("project.todo.") || id.hasPrefix("area.todo.") {
      let desc = str(c, kAXDescriptionAttribute as String) ?? str(c, kAXTitleAttribute as String) ?? ""
      return bareTitle(desc)
    }
    for g in children(c) {
      let id = str(g, "AXIdentifier") ?? ""
      if id.hasPrefix("list.todo.") || id.hasPrefix("project.todo.") || id.hasPrefix("area.todo.") {
        let desc = str(g, kAXDescriptionAttribute as String) ?? str(g, kAXTitleAttribute as String) ?? ""
        return bareTitle(desc)
      }
    }
  }
  return nil
}
guard let app = macDayrule() else { exit(3) }
_ = app.activate()
let appEl = AXUIElementCreateApplication(app.processIdentifier)
AXUIElementSetMessagingTimeout(appEl, 2.0)
guard let win = windows(appEl).first, let outline = findOutline(win, depth: 0) else {
  fputs("no list outline\n", stderr)
  exit(4)
}
for row in children(outline) {
  if let title = todoTitle(row), !title.isEmpty { print(title) }
}
"""
    )
    sh(
        "swiftc",
        str(titles_src),
        "-o",
        str(AXTITLES),
        "-framework",
        "Cocoa",
        "-framework",
        "ApplicationServices",
    )
    _HELPERS_READY = True


def ax_press_title(title: str, timeout: float = 4.0) -> bool:
    """AXPress a todo row whose description/title starts with `title`."""
    ensure_helpers()
    run_as('tell application "System Events" to set frontmost of process "Dayrule" to true\ndelay 0.05')
    try:
        r = subprocess.run(
            [str(AXPRESS), title],
            capture_output=True,
            text=True,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return False
    if r.returncode != 0:
        err = (r.stderr or r.stdout or "").strip()
        if err:
            print(f"  axpress failed: {err}", flush=True)
        return False
    time.sleep(0.45)
    return True


def hid_click(x: float, y: float, settle: float = 0.35) -> None:
    run_as('tell application "System Events" to set frontmost of process "Dayrule" to true\ndelay 0.08')
    sh(str(CLICK), str(int(x)), str(int(y)))
    time.sleep(settle)


def hid_right_click(x: float, y: float, settle: float = 0.35) -> None:
    run_as('tell application "System Events" to set frontmost of process "Dayrule" to true\ndelay 0.08')
    sh(str(RCLICK), str(int(x)), str(int(y)))
    time.sleep(settle)


def window_probe(*, count_fields: bool = False) -> tuple[int, str, int]:
    """Return (window_count, front_name, field_count).

    Field counting walks the AX tree — only enable on the gate (empty vault).
    """
    if count_fields:
        out = run_as(
            """
tell application "System Events"
  if not (exists process "Dayrule") then return "0|none|0"
  tell process "Dayrule"
    set wc to count of windows
    if wc < 1 then return "0|none|0"
    set mainWin to window 1
    repeat with w in windows
      try
        if (subrole of w as string) is "AXStandardWindow" then
          set mainWin to contents of w
          exit repeat
        end if
      end try
    end repeat
    set nm to name of mainWin as string
    set n to 0
    set ui to entire contents of mainWin
    repeat with e in ui
      try
        set cls to class of e as string
        if cls is "text field" or cls is "secure text field" then set n to n + 1
      end try
    end repeat
    return (wc as string) & "|" & nm & "|" & (n as string)
  end tell
end tell
"""
        )
    else:
        out = run_as(
            """
tell application "System Events"
  if not (exists process "Dayrule") then return "0|none|0"
  tell process "Dayrule"
    set wc to count of windows
    if wc < 1 then return "0|none|0"
    set mainWin to window 1
    repeat with w in windows
      try
        if (subrole of w as string) is "AXStandardWindow" then
          set mainWin to contents of w
          exit repeat
        end if
      end try
    end repeat
    set nm to name of mainWin as string
    return (wc as string) & "|" & nm & "|0"
  end tell
end tell
"""
        )
    parts = out.split("|", 2)
    return int(parts[0]), parts[1], int(parts[2])


def window_frame() -> tuple[int, int, int, int]:
    """Return (x, y, w, h) of window 1."""
    out = run_as(
        """
tell application "System Events"
  tell process "Dayrule"
    set p to position of window 1
    set s to size of window 1
    return ((item 1 of p) as integer as text) & "," & ((item 2 of p) as integer as text) & "," & ((item 1 of s) as integer as text) & "," & ((item 2 of s) as integer as text)
  end tell
end tell
"""
    )
    x, y, w, h = out.split(",")
    return int(x), int(y), int(w), int(h)


def dismiss_overlays() -> None:
    """Escape password autofill / other sheets that steal the AX tree."""
    try:
        run_as(
            """
tell application "System Events" to set frontmost of process "Dayrule" to true
delay 0.15
tell application "System Events"
  tell process "Dayrule"
    set frontmost to true
    key code 53
    delay 0.2
    key code 53
  end tell
end tell
"""
        )
    except RuntimeError:
        pass


def expand_advanced() -> None:
    """Optional: DEBUG gate hides Server under Advanced.

    Skipped by default — production dayrule.app is already the unresolved
    default, and the Advanced control often has no AX name on macOS.
    """
    return


def has_static(label: str) -> bool:
    lit = json.dumps(label)
    try:
        return (
            run_as(
                f"""
tell application "System Events"
  tell process "Dayrule"
    if (count of windows) < 1 then return "no"
    tell window 1
      if (count of (static texts whose name is {lit})) > 0 then return "yes"
    end tell
    return "no"
  end tell
end tell
"""
            )
            == "yes"
        )
    except RuntimeError:
        return False


def gate_error() -> str | None:
    """Light check — never walk entire contents (hangs on large vaults)."""
    try:
        out = run_as(
            """
tell application "System Events"
  tell process "Dayrule"
    tell window 1
      set names to name of every static text
      repeat with nm in names
        set s to nm as string
        if s contains "wrong" or s contains "Could" or s contains "Invalid" or s contains "network" or s contains "try again" then return s
      end repeat
    end tell
    return ""
  end tell
end tell
"""
        )
        return out or None
    except RuntimeError:
        return None


def set_field(index: int, value: str) -> None:
    """Set the Nth text/secure field (1-based), in AX tree order."""
    lit = json.dumps(value)
    run_as(
        f"""
tell application "System Events"
  tell process "Dayrule"
    set frontmost to true
    set mainWin to window 1
    repeat with w in windows
      try
        if (subrole of w as string) is "AXStandardWindow" then
          set mainWin to contents of w
          exit repeat
        end if
      end try
    end repeat
    set ui to entire contents of mainWin
    set fields to {{}}
    repeat with e in ui
      try
        set cls to class of e as string
        if cls is "text field" or cls is "secure text field" then set end of fields to e
      end try
    end repeat
    if (count of fields) < {index} then error "expected field {index}, have " & (count of fields)
    set f to item {index} of fields
    set focused of f to true
    delay 0.1
    set value of f to {lit}
    delay 0.15
    -- Email Auto-Complete becomes window 1 and hides the gate fields.
    key code 53
    delay 0.15
  end tell
end tell
"""
    )


def set_gate_field(identifier: str, value: str) -> None:
    """Fill a Gate field by accessibility identifier, then dismiss Auto-Complete."""
    lit = json.dumps(value)
    ident = json.dumps(identifier)
    run_as(
        f"""
tell application "System Events"
  tell process "Dayrule"
    set frontmost to true
    set mainWin to window 1
    repeat with w in windows
      try
        if (subrole of w as string) is "AXStandardWindow" then
          set mainWin to contents of w
          exit repeat
        end if
      end try
    end repeat
    set ui to entire contents of mainWin
    set target to missing value
    repeat with e in ui
      try
        if (value of attribute "AXIdentifier" of e as string) is {ident} then
          set target to e
          exit repeat
        end if
      end try
    end repeat
    if target is missing value then error "missing " & {ident}
    set focused of target to true
    delay 0.1
    set value of target to {lit}
    delay 0.15
    key code 53
    delay 0.15
  end tell
end tell
"""
    )


def static_center(label: str) -> tuple[int, int]:
    """Prefer direct `static texts whose name` — falls back to deep walk once."""
    lit = json.dumps(label)
    try:
        out = run_as(
            f"""
tell application "System Events"
  tell process "Dayrule"
    tell window 1
      set matches to static texts whose name is {lit}
      if (count of matches) < 1 then error "missing"
      set e to item 1 of matches
      set p to position of e
      set s to size of e
      return ((item 1 of p) + (item 1 of s) / 2 as integer as text) & "," & ((item 2 of p) + (item 2 of s) / 2 as integer as text)
    end tell
  end tell
end tell
"""
        )
    except RuntimeError:
        # Nested SwiftUI labels sometimes aren't direct static texts of the window.
        raise RuntimeError(f"missing {label}")
    x, y = out.split(",", 1)
    return int(x), int(y)


def click_static(label: str, *, icon_column: bool = True) -> None:
    """Click a labelled control. Sidebar rows need the icon column (x-40);
    content rows (todos) should hit the label center so the checkbox is spared."""
    x, y = static_center(label)
    hid_click(x - 40 if icon_column else x, y)


SIDEBAR_LIST_IDS = {
    "Inbox": "list.sidebar.inbox",
    "Today": "list.sidebar.today",
    "Scheduled": "list.sidebar.scheduled",
    "Backlog": "list.sidebar.backlog",
    "Done": "list.sidebar.done",
    "Trash": "list.sidebar.trash",
}


def ax_center(identifier: str) -> tuple[int, int]:
    """Screen centre of the first control with this accessibility identifier."""
    ensure_helpers()
    try:
        r = subprocess.run(
            [str(AXFRAME), "center", identifier],
            capture_output=True,
            text=True,
            timeout=8,
        )
    except subprocess.TimeoutExpired as e:
        raise RuntimeError(f"missing {identifier}") from e
    if r.returncode != 0:
        raise RuntimeError((r.stderr or r.stdout or f"missing {identifier}").strip())
    out = r.stdout.strip()
    x, y = out.split(",", 1)
    return int(x), int(y)


def click_ax_id(identifier: str) -> None:
    x, y = ax_center(identifier)
    hid_click(x, y)


def ax_has(identifier: str) -> bool:
    """True when a control with this accessibility identifier is in the tree."""
    ensure_helpers()
    try:
        r = subprocess.run(
            [str(AXHAS), identifier],
            capture_output=True,
            text=True,
            timeout=3,
        )
    except (subprocess.TimeoutExpired, OSError):
        return False
    return r.returncode == 0


def ax_value(identifier: str) -> str | None:
    """AX value/title for a control. Never use this for secrets."""
    ensure_helpers()
    try:
        r = subprocess.run(
            [str(AXFRAME), "value", identifier],
            capture_output=True,
            text=True,
            timeout=8,
        )
    except subprocess.TimeoutExpired:
        return None
    if r.returncode != 0:
        return None
    value = r.stdout.strip()
    return value or None


def emails_match(left: str, right: str) -> bool:
    return left.strip().casefold() == right.strip().casefold()


def sidebar_ids(prefix: str) -> list[str]:
    """Accessibility identifiers under `prefix`, in tree order. Never logged."""
    ensure_helpers()
    try:
        r = subprocess.run(
            [str(AXFRAME), "ids", prefix],
            capture_output=True,
            text=True,
            timeout=8,
        )
    except subprocess.TimeoutExpired:
        return []
    if r.returncode != 0:
        return []
    return [ln for ln in r.stdout.splitlines() if ln]


def ax_todo_frame(title: str) -> tuple[int, int, int, int] | None:
    """Screen frame of a todo row whose AXDescription starts with `title`."""
    ensure_helpers()
    src = Path("/tmp/dayrule-axframe.swift")
    bin_path = Path("/tmp/dayrule-axframe")
    if not (bin_path.exists() and bin_path.stat().st_mode & 0o111):
        src.write_text(
            r"""
import ApplicationServices
import Cocoa
import Foundation
let want = CommandLine.arguments[1]
func kids(_ el: AXUIElement) -> [AXUIElement] {
  var raw: CFTypeRef?
  guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &raw) == .success,
        let a = raw as? [AXUIElement] else { return [] }
  return a
}
func str(_ el: AXUIElement, _ attr: String) -> String? {
  var raw: CFTypeRef?
  guard AXUIElementCopyAttributeValue(el, attr as CFString, &raw) == .success else { return nil }
  return raw as? String
}
func find(_ el: AXUIElement, depth: Int = 0) -> AXUIElement? {
  if depth > 50 { return nil }
  let desc = str(el, kAXDescriptionAttribute as String) ?? ""
  if desc.hasPrefix(want) { return el }
  for c in kids(el) { if let h = find(c, depth: depth + 1) { return h } }
  return nil
}
func macDayrule() -> NSRunningApplication? {
  for app in NSRunningApplication.runningApplications(
    withBundleIdentifier: "uk.co.lessknown.dayrule"
  ) {
    let path = app.executableURL?.path ?? ""
    if path.contains("/Dayrule.app/Contents/MacOS/Dayrule"),
       !path.contains("/CoreSimulator/") { return app }
  }
  return nil
}
guard let app = macDayrule() else { exit(3) }
guard let el = find(AXUIElementCreateApplication(app.processIdentifier)) else { exit(4) }
var raw: CFTypeRef?; var p = CGPoint.zero; var s = CGSize.zero
if AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &raw) == .success,
   let v = raw { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
raw = nil
if AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &raw) == .success,
   let v = raw { AXValueGetValue(v as! AXValue, .cgSize, &s) }
print("\(Int(p.x)),\(Int(p.y)),\(Int(s.width)),\(Int(s.height))")
"""
        )
        sh(
            "swiftc",
            str(src),
            "-o",
            str(bin_path),
            "-framework",
            "Cocoa",
            "-framework",
            "ApplicationServices",
        )
    try:
        out = subprocess.check_output(
            [str(bin_path), title], text=True, timeout=5
        ).strip()
        x, y, w, h = (int(p) for p in out.split(","))
        return x, y, w, h
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, ValueError):
        return None


def ensure_paint_open_on_kitchen() -> None:
    """Paint may sit in Done after a mistaken checkbox hit during capture."""
    title = "Paint the cupboards"
    if ax_press_title(title) and editor_sheet_open():
        # Already visible on Kitchen — dismiss so the shot path re-opens cleanly.
        key_code(53)
        time.sleep(0.25)
        return
    print("  Paint missing on Kitchen — checking Done…", flush=True)
    try:
        click_ax_id("list.sidebar.done")
    except RuntimeError as e:
        raise SystemExit(f"cannot open Done to reopen {title}: {e}") from e
    time.sleep(0.6)
    frame = ax_todo_frame(title)
    if frame is None:
        raise SystemExit(f"{title} not in Done either — re-seed the agent vault")
    x, y, w, h = frame
    # Leading checkbox reopens a completed to-do.
    hid_click(x + 18, y + h // 2, settle=0.5)
    time.sleep(0.4)
    print("  reopened from Done; returning to Kitchen…", flush=True)
    # Project rows are AXButtons (description), not static texts.
    if not ax_press_title("Kitchen"):
        raise SystemExit("could not AXPress Kitchen in the sidebar")
    time.sleep(0.55)
    try:
        if window_probe()[1] != "Kitchen":
            raise RuntimeError(f"landed on {window_probe()[1]!r}")
    except RuntimeError as e:
        raise SystemExit(f"Kitchen not open after reopen: {e}") from e


def open_todo_editor(title: str) -> bool:
    """Open the to-do sheet for `title` (AXPress on the row; geometry fallback)."""
    # SwiftUI rows expose AXDescription = accessibility label; AXPress runs onOpen.
    print(f"  AXPress {title!r}…", flush=True)
    if ax_press_title(title):
        for _ in range(8):
            if editor_sheet_open():
                return True
            time.sleep(0.25)
    frame = ax_todo_frame(title)
    if frame is not None:
        x, y, w, h = frame
        cx, cy = x + min(120, w // 3), y + h // 2
        print(f"  context-click todo @{(cx, cy)}", flush=True)
        hid_right_click(cx, cy, settle=0.35)
        if click_popup_menu_item("Edit"):
            time.sleep(0.55)
            if editor_sheet_open():
                return True
        key_code(53)
        time.sleep(0.1)
        hid_click(cx, cy, settle=0.45)
        if editor_sheet_open():
            return True
    return False


def editor_sheet_open() -> bool:
    """True when the ItemEditorSheet is up (AX id; no press — Save would dismiss)."""
    ensure_helpers()
    for ident in ("editor.title", "editor.save"):
        try:
            r = subprocess.run(
                [str(AXHAS), ident],
                capture_output=True,
                text=True,
                timeout=3,
            )
            if r.returncode == 0:
                return True
        except (subprocess.TimeoutExpired, OSError):
            continue
    return has_static("To-do") and (has_static("Notes") or has_static("Checklist"))


def count_static(label: str) -> int:
    """How many window static texts share this exact name (sidebar dupes)."""
    lit = json.dumps(label)
    try:
        out = run_as(
            f"""
tell application "System Events"
  tell process "Dayrule"
    tell window 1
      return (count of (static texts whose name is {lit})) as text
    end tell
  end tell
end tell
"""
        )
        return int(out)
    except (RuntimeError, ValueError):
        return 0


def click_signin() -> None:
    """Click Stay unlocked (if needed) then Sign in.

    Fill from Passwords is also a full-width button and sits above Sign in,
    so a width heuristic opens the Passwords sheet and asks for Touch ID.
    """
    run_as(
        """
tell application "System Events" to set frontmost of process "Dayrule" to true
delay 0.2
tell application "System Events"
  tell process "Dayrule"
    set frontmost to true
    set mainWin to window 1
    repeat with w in windows
      try
        if (subrole of w as string) is "AXStandardWindow" then
          set mainWin to contents of w
          exit repeat
        end if
      end try
    end repeat
    set ui to entire contents of mainWin
    repeat with e in ui
      try
        if (value of attribute "AXIdentifier" of e as string) is "gate.stayUnlocked" then
          if (value of e as integer) is 0 then click e
          exit repeat
        end if
      end try
    end repeat
    delay 0.3
    set ui to entire contents of mainWin
    repeat with e in ui
      try
        if (value of attribute "AXIdentifier" of e as string) is "gate.signIn" then
          click e
          return
        end if
      end try
    end repeat
    error "Sign in button not found"
  end tell
end tell
"""
    )


def shot(name: str) -> None:
    time.sleep(0.6)
    wid = subprocess.check_output([str(WINID)], text=True).strip()
    path = OUT / f"{name}.png"
    sh("screencapture", "-l", wid, str(path))
    if path.stat().st_size < 50_000:
        raise SystemExit(f"screenshot too small: {path}")
    print(f"wrote {path.name} ({path.stat().st_size} bytes)")


def keystroke(text: str, **mods: bool) -> None:
    """Type via System Events. Short chords only (e.g. ⌘N) — not free text."""
    parts = []
    if mods.get("command"):
        parts.append("command down")
    if mods.get("option"):
        parts.append("option down")
    if mods.get("shift"):
        parts.append("shift down")
    if mods.get("control"):
        parts.append("control down")
    using = f" using {{{', '.join(parts)}}}" if parts else ""
    lit = json.dumps(text)
    run_as(
        f"""
tell application "System Events" to set frontmost of process "Dayrule" to true
delay 0.1
tell application "System Events" to keystroke {lit}{using}
"""
    )
    time.sleep(0.25)


def paste_text(text: str) -> None:
    """Paste unicode titles (apostrophes / em dashes break raw keystroke)."""
    subprocess.run(
        ["pbcopy"],
        input=text.encode("utf-8"),
        check=True,
    )
    time.sleep(0.05)
    keystroke("v", command=True)
    time.sleep(0.2)


def key_code(code: int, **mods: bool) -> None:
    parts = []
    if mods.get("command"):
        parts.append("command down")
    if mods.get("option"):
        parts.append("option down")
    if mods.get("shift"):
        parts.append("shift down")
    using = f" using {{{', '.join(parts)}}}" if parts else ""
    run_as(
        f"""
tell application "System Events" to set frontmost of process "Dayrule" to true
delay 0.05
tell application "System Events" to key code {code}{using}
"""
    )
    time.sleep(0.2)


def focus_ax(identifier: str, timeout: float = 3.0) -> bool:
    """Focus a control by accessibilityIdentifier (compiled AX helper)."""
    ensure_helpers()
    run_as('tell application "System Events" to set frontmost of process "Dayrule" to true\ndelay 0.05')
    try:
        r = subprocess.run(
            [str(AXFOCUS), identifier],
            capture_output=True,
            text=True,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return False
    return r.returncode == 0


def click_popup_menu_item(label: str) -> bool:
    """Click a label in the frontmost contextual/popup menu."""
    lit = json.dumps(label)
    try:
        run_as(
            f"""
tell application "System Events"
  tell process "Dayrule"
    set frontmost to true
    delay 0.12
    if not (exists menu 1) then error "no popup menu"
    click menu item {lit} of menu 1
  end tell
end tell
"""
        )
        return True
    except RuntimeError:
        return False


def click_add_field() -> None:
    """Focus the on-screen list Add field (placement follows the open list)."""
    # Prefer AX id; ⌘N focuses Add for the current list; geometry is last resort.
    if focus_ax("list.addField"):
        time.sleep(0.15)
        return
    keystroke("n", command=True)
    time.sleep(0.4)
    if focus_ax("list.addField"):
        time.sleep(0.1)
        return
    x, y, w, h = window_frame()
    ax = x + 220 + max(w - 220, 100) // 2
    ay = y + h - 36
    hid_click(ax, ay, settle=0.25)


def outline_titles() -> set[str]:
    """Titles currently in the detail list outline, including off-screen rows."""
    ensure_helpers()
    try:
        out = subprocess.check_output([str(AXTITLES)], text=True, timeout=20)
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, FileNotFoundError):
        return set()
    return {ln.strip() for ln in out.splitlines() if ln.strip()}


def add_todo(title: str) -> None:
    """Focus Add, paste title, Return — uses the on-screen list's placement."""
    # Skip when the title is already in this list (visible-only checks re-seeded dupes).
    if title in outline_titles():
        return
    try:
        static_center(title)
        return
    except RuntimeError:
        pass
    click_add_field()
    paste_text(title)
    time.sleep(0.12)
    key_code(36)  # Return
    time.sleep(0.35)


def focus_title_field() -> None:
    """Click the large title area then select-all (no entire-contents walk)."""
    x, y, w, h = window_frame()
    # Detail title sits just under the toolbar, right of the sidebar.
    hid_click(x + 280, y + 72)
    time.sleep(0.15)
    keystroke("a", command=True)
    time.sleep(0.1)

def create_project(name: str) -> None:
    """⌘⌥N new project and name it."""
    keystroke("n", command=True, option=True)
    time.sleep(0.55)
    try:
        focus_title_field()
    except RuntimeError:
        keystroke("a", command=True)
        time.sleep(0.08)
    paste_text(name)
    time.sleep(0.15)
    key_code(36)
    time.sleep(0.4)


def create_area(name: str) -> None:
    keystroke("a", command=True, option=True)
    time.sleep(0.55)
    try:
        focus_title_field()
    except RuntimeError:
        keystroke("a", command=True)
        time.sleep(0.08)
    paste_text(name)
    time.sleep(0.15)
    key_code(36)
    time.sleep(0.4)


def rename_front(name: str) -> None:
    """Rename the open project/area title field."""
    try:
        focus_title_field()
    except RuntimeError:
        return
    paste_text(name)
    time.sleep(0.15)
    key_code(36)
    time.sleep(0.35)


def sidebar_project_spots() -> list[tuple[int, int]]:
    """Sidebar slots under Trash (projects/areas sit there on Mac)."""
    try:
        tx, ty = ax_center("list.sidebar.trash")
        # More slots than before — short lists missed Garden/Holidays and the
        # seeder created duplicates.
        return [
            (tx - 20, ty + dy)
            for dy in range(40, 40 + 28 * 22, 28)
        ]
    except RuntimeError:
        x, y, _, _ = window_frame()
        return [(x + 36, y + 220 + i * 28) for i in range(22)]


def open_project(name: str) -> bool:
    """Open a sidebar project/area by name.

    Project rows expose `list.sidebar.project.*` identifiers. Click those
    first, then fall back to slots under Trash.
    """
    def landed() -> bool:
        for _ in range(8):
            try:
                if window_probe()[1] == name:
                    return True
            except RuntimeError:
                pass
            time.sleep(0.15)
        return False

    idents = sidebar_ids("list.sidebar.project.") + sidebar_ids("list.sidebar.area.")
    if not idents:
        time.sleep(0.4)
        idents = sidebar_ids("list.sidebar.project.") + sidebar_ids(
            "list.sidebar.area."
        )
    for ident in idents:
        try:
            click_ax_id(ident)
            if landed():
                return True
        except RuntimeError:
            pass
    for sx, sy in sidebar_project_spots():
        hid_click(sx, sy, settle=0.2)
        if landed():
            return True
    return False


def dedupe_named(name: str) -> None:
    """Keep one sidebar row named `name`; trash any later duplicates."""
    spots = sidebar_project_spots()
    keeper_y: float | None = None
    for sx, sy in spots:
        hid_click(sx, sy, settle=0.18)
        try:
            title = window_probe()[1]
        except RuntimeError:
            continue
        if title != name:
            continue
        if keeper_y is None:
            keeper_y = sy
            continue
        # Same title, different slot — trash this copy.
        hid_right_click(sx, sy, settle=0.3)
        if click_popup_menu_item("Move to Trash"):
            time.sleep(0.35)
            print(f"    trashed duplicate {name!r}", flush=True)
            continue
        key_code(53)
        time.sleep(0.12)
        if trash_open_untitled(title):
            print(f"    trashed duplicate {name!r} (detail)", flush=True)


def trash_open_untitled(title: str) -> bool:
    """Trash the open New Project / New Area detail (toolbar or ··· menu)."""
    if title == "New Area" and focus_ax("area.trash", timeout=2.0):
        time.sleep(0.3)
        return True
    # Project ··· menu — prefer description click over deep AX walks.
    try:
        run_as(
            """
tell application "System Events"
  tell process "Dayrule"
    set frontmost to true
    delay 0.1
    set clicked to false
    repeat with b in (buttons of window 1)
      try
        set d to description of b as string
        if d is "Project actions" then
          click b
          set clicked to true
          exit repeat
        end if
      end try
    end repeat
    if not clicked then
      repeat with b in (entire contents of window 1)
        try
          if (class of b as string) is "button" then
            set d to ""
            try
              set d to description of b as string
            end try
            if d is "Project actions" then
              click b
              set clicked to true
              exit repeat
            end if
          end if
        end try
      end repeat
    end if
    if not clicked then error "no Project actions"
    delay 0.25
    if not (exists menu 1) then error "no actions menu"
    click menu item "Move to Trash" of menu 1
  end tell
end tell
"""
        )
        time.sleep(0.35)
        return True
    except RuntimeError:
        key_code(53)
        time.sleep(0.1)
        return False


def trash_untitled_rows() -> None:
    """Delete leftover New Project / New Area.

    Prefer sidebar context menu; fall back to the open detail's Trash / ··· menu.
    """
    print("  trash untitled…", flush=True)
    spots = sidebar_project_spots()
    for _ in range(6):
        found = False
        for sx, sy in spots:
            hid_click(sx, sy, settle=0.18)
            try:
                title = window_probe()[1]
            except RuntimeError:
                continue
            if title not in ("New Project", "New Area"):
                continue
            found = True
            hid_right_click(sx, sy, settle=0.3)
            if click_popup_menu_item("Move to Trash"):
                time.sleep(0.35)
                print(f"    trashed {title!r} (context menu)", flush=True)
                break
            key_code(53)
            time.sleep(0.12)
            if trash_open_untitled(title):
                print(f"    trashed {title!r} (detail)", flush=True)
                break
            print(f"    skip trash {title!r}", flush=True)
            # Keep scanning other sidebar slots instead of aborting the pass.
            continue
        if not found:
            break


def ensure_named(name: str, *, area: bool = False) -> None:
    """Open name if present; else rename an untitled row; else create.

    Never creates when any sidebar/static label already matches — that is how
    Garden/Holidays multiplied across ASC re-seeds (lookup miss → create).
    """
    if open_project(name):
        return
    if count_static(name) >= 1:
        # Present but click/open failed (scroll, hit target). Do not create another.
        print(f"    skip create {name!r} — already on screen ({count_static(name)})", flush=True)
        return
    spots = sidebar_project_spots()
    for sx, sy in spots:
        hid_click(sx, sy, settle=0.18)
        try:
            title = window_probe()[1]
        except RuntimeError:
            continue
        if title in ("New Project", "New Area"):
            rename_front(name)
            time.sleep(0.2)
            if open_project(name) or window_probe()[1] == name:
                print(f"    renamed untitled → {name!r}", flush=True)
                return
    if area:
        create_area(name)
    else:
        create_project(name)


def seed_dense(go) -> None:
    """Fatten sparse agent vault so ASC shots look lived-in (matches UITest seed)."""
    print("seeding dense demo content…", flush=True)

    def fill(list_name: str, titles: tuple[str, ...], when: bool = False) -> None:
        print(f"  {list_name} ({len(titles)})", flush=True)
        go(list_name)
        try:
            if window_probe()[1] != list_name:
                raise SystemExit(f"expected window {list_name!r} before seed")
        except RuntimeError as e:
            raise SystemExit(f"window probe failed on {list_name}: {e}") from e
        for t in titles:
            add_todo(t)
            if when:
                # List Add already sets When=tomorrow; Escape dismisses the sheet.
                time.sleep(0.25)
                key_code(53)
                time.sleep(0.15)

    # Inbox is already dense from earlier mis-seeds — don't pile more.
    fill(
        "Today",
        (
            "Walk for twenty minutes",
            "Reply to the school email",
            "Pick up dry cleaning",
            "Book dentist check-up",
            "Water the plants",
            "Prep tomorrow's lunch",
            "Call the plumber back",
            "Put the bins out",
            "Pack the swimming bag",
            "Confirm Friday babysitter",
        ),
    )
    fill(
        "Scheduled",
        (
            "Museum with the kids",
            "MOT appointment",
            "Garden centre run",
            "Softball practice",
            "Parents evening",
            "Roofers quote visit",
            "Blood test at the GP",
        ),
        when=True,
    )
    fill(
        "Backlog",
        (
            "Plan spring planting",
            "Replace hallway bulbs",
            "Catalogue the vinyl",
            "Research heat pump quotes",
            "Frame the beach photos",
            "Service the bike",
            "Clear the loft hatch",
            "Sort the tool drawer",
            "Wash the spare duvet",
        ),
    )

    print("  org House/Kitchen/Garden/Holidays", flush=True)
    trash_untitled_rows()
    # Clean vault leftovers from earlier non-idempotent seeds before creating.
    print("  dedupe org names (before ensure)…", flush=True)
    for n in ("Kitchen", "House", "Garden", "Holidays"):
        dedupe_named(n)

    ensure_named("Kitchen")
    for t in (
        "Paint the cupboards",
        "Replace the tap washer",
        "Reorganise the pantry",
        "Buy new tea towels",
        "Descale the kettle",
        "Oil the chopping boards",
    ):
        add_todo(t)

    ensure_named("House", area=True)

    ensure_named("Garden")
    for t in (
        "Sow the sweet peas",
        "Mend the fence panel",
        "Order compost",
        "Sharpen the shears",
        "Plant the spring bulbs",
    ):
        add_todo(t)

    ensure_named("Holidays")
    for t in (
        "Book the cottage",
        "Pack the walking boots",
        "Check passport dates",
        "Arrange pet sitting",
    ):
        add_todo(t)

    print("  dedupe org names…", flush=True)
    for n in ("Kitchen", "House", "Garden", "Holidays"):
        dedupe_named(n)

    trash_untitled_rows()

    print("  sync…", flush=True)
    keystroke(",", command=True)
    time.sleep(0.6)
    if focus_ax("settings.syncNow"):
        time.sleep(3)
    else:
        try:
            click_static("Sync now")
            time.sleep(3)
        except RuntimeError:
            pass
    key_code(53)
    time.sleep(0.3)
    print("seed done", flush=True)

def main() -> None:
    email, password = load_creds()
    print(f"Mac agent capture as {email}")
    ensure_helpers()
    OUT.mkdir(parents=True, exist_ok=True)
    only_raw = os.environ.get("ONLY_SHOTS", "").strip()
    only_shots = (
        {s.strip() for s in only_raw.split(",") if s.strip()} if only_raw else None
    )
    keep_shots = os.environ.get("KEEP_SHOTS", "").strip().lower() in (
        "1",
        "true",
        "yes",
    ) or bool(only_shots)
    if keep_shots:
        print(
            f"KEEP_SHOTS — leaving existing PNGs"
            + (f" (ONLY_SHOTS={sorted(only_shots)})" if only_shots else ""),
            flush=True,
        )
    else:
        for p in OUT.glob("*.png"):
            p.unlink()

    def want(stem: str) -> bool:
        return only_shots is None or stem in only_shots

    app = find_app()
    prepare_mac_dayrule(app)
    # DEBUG ItemEditorSheet skips title autofocus when this is set.
    sh("open", "--env", "DAYRULE_ASC_CAPTURE=1", str(app))

    print("waiting for window…")
    for i in range(50):
        time.sleep(0.3)
        try:
            wc, name, _ = window_probe()
        except RuntimeError:
            wc, name = 0, "none"
        # AX window count is 0 when Accessibility isn’t granted to the
        # driver; CGWindowList still sees the layer-0 Dayrule window.
        if wc < 1:
            try:
                wid = subprocess.run(
                    [str(WINID)], capture_output=True, text=True, check=True
                ).stdout.strip()
                if wid.isdigit() and int(wid) > 0:
                    wc, name = 1, f"cg:{wid}"
            except (subprocess.CalledProcessError, FileNotFoundError):
                pass
        if wc >= 1:
            print(f"window ready ({name})")
            break
    else:
        raise SystemExit(
            "no Dayrule window (grant Accessibility to Terminal/Cursor "
            "if System Events never sees windows)"
        )

    def vault_open() -> bool:
        try:
            _, name, _ = window_probe()
        except RuntimeError:
            return False
        if name in (
            "Today",
            "Inbox",
            "Scheduled",
            "Backlog",
            "Done",
            "Trash",
            "Kitchen",
            "Garden",
            "Holidays",
            "House",
        ):
            return True
        try:
            ax_center("list.sidebar.inbox")
            return True
        except RuntimeError:
            return False

    def settings_open() -> bool:
        return ax_has("settings.syncNow") or ax_has("settings.appearance")

    def close_settings() -> None:
        if not settings_open():
            return
        key_code(53)
        time.sleep(0.3)

    def open_settings() -> None:
        if settings_open():
            return
        keystroke(",", command=True)
        for _ in range(12):
            time.sleep(0.2)
            if settings_open():
                return
        raise SystemExit("Settings never opened — refusing to capture or seed")

    def read_account_email() -> str | None:
        """Open Settings and read the signed-in address. Kitchen is not identity."""
        open_settings()
        # Account sits below the fold; focus the sheet so page-down scrolls it.
        if not focus_ax("settings.appearance"):
            focus_ax("settings.syncNow")
        for _ in range(16):
            email_v = ax_value("settings.accountEmail")
            if email_v and "@" in email_v:
                return email_v
            key_code(121)  # page down toward Account
            time.sleep(0.2)
        email_v = ax_value("settings.accountEmail")
        if email_v and "@" in email_v:
            return email_v
        return None

    def require_agent_account(expected: str) -> None:
        found = read_account_email()
        close_settings()
        if not found:
            raise SystemExit(
                "could not read the signed-in account from Settings — "
                "refusing to capture or seed"
            )
        if not emails_match(found, expected):
            raise SystemExit(
                "restored session is not the agent account — "
                "sign out or quit that Dayrule, then re-run capture"
            )
        print("agent account verified", flush=True)

    already_open = False
    for _ in range(20):
        if vault_open():
            already_open = True
            break
        time.sleep(0.25)

    if already_open:
        print("stay-unlocked session — verifying agent account", flush=True)
        require_agent_account(email)
    else:
        print("waiting for gate…")
        for i in range(40):
            time.sleep(0.4)
            dismiss_overlays()
            if vault_open():
                already_open = True
                print("vault opened during restore — verifying agent account", flush=True)
                require_agent_account(email)
                break
            try:
                _, name, fields = window_probe(count_fields=True)
            except RuntimeError:
                continue
            gate_label = has_static("Sign in to open your lists.")
            print(f"  gate t={i+1} win={name!r} fields={fields} label={gate_label}")
            if fields >= 2 and (gate_label or name in ("Dayrule", "")):
                break
        else:
            if not already_open:
                raise SystemExit("sign-in gate never appeared")

        if not already_open:
            print("filling gate…")
            dismiss_overlays()
            expand_advanced()
            time.sleep(0.2)
            _, _, fields = window_probe(count_fields=True)
            if fields >= 3:
                set_field(1, API)
            set_gate_field("gate.email", email)
            dismiss_overlays()
            set_gate_field("gate.password", password)
            email_idx, pass_idx = (2, 3) if fields >= 3 else (1, 2)
            dismiss_overlays()
            verify = run_as(
                f"""
tell application "System Events"
  tell process "Dayrule"
    set mainWin to window 1
    repeat with w in windows
      try
        if (subrole of w as string) is "AXStandardWindow" then
          set mainWin to contents of w
          exit repeat
        end if
      end try
    end repeat
    set ui to entire contents of mainWin
    set fields to {{}}
    repeat with e in ui
      try
        set cls to class of e as string
        if cls is "text field" or cls is "secure text field" then set end of fields to e
      end try
    end repeat
    set em to value of item {email_idx} of fields as string
    set plen to length of (value of item {pass_idx} of fields as string)
    return em & "|" & (plen as string)
  end tell
end tell
"""
            )
            email_v, pass_len = verify.split("|", 1)
            if email_v != email or int(pass_len) < 12:
                raise SystemExit(f"gate fill failed: email={email_v!r} pass_len={pass_len}")
            print(f"gate ok email={email_v} pass_len={pass_len} fields={fields}")
            click_signin()

    print("waiting for lists + Kitchen (AX omits project labels)…")
    list_titles = {
        "Today",
        "Inbox",
        "Scheduled",
        "Backlog",
        "Done",
        "Trash",
        "Kitchen",
        "Garden",
        "Holidays",
        "House",
    }
    kitchen_ok = False
    for i in range(90):
        time.sleep(0.4)
        try:
            _, name, _ = window_probe()
        except RuntimeError:
            name = "?"
        # Still on gate — light error check only then.
        if name in ("Dayrule", "", "none"):
            err = gate_error()
            if err:
                raise SystemExit(f"sign-in error: {err}")
        unlocked = name in list_titles
        if not unlocked:
            # Fallback: sidebar Trash label (may be nested — try once every few loops).
            if i % 3 == 0:
                try:
                    ax_center("list.sidebar.trash")
                    unlocked = True
                except RuntimeError:
                    pass
            if unlocked:
                unlocked = True
        if unlocked:
            # Kitchen is sample-data, not identity. Identity was checked in Settings.
            if name == "Kitchen" or open_project("Kitchen"):
                print("agent sample lists visible (Kitchen)")
                kitchen_ok = True
                break
            if name in list_titles and name != "Dayrule":
                print(f"lists visible ({name}); still waiting for Kitchen")
                continue
        if (i + 1) % 5 == 0:
            print(f"  …{i+1} win={name!r}")
    if not kitchen_ok:
        raise SystemExit(
            "Kitchen never appeared — seed the agent account before capturing"
        )
    require_agent_account(email)
    def go(list_name: str) -> None:
        """Sidebar select. After a project row, Today sometimes misses once — retry
        via Inbox, then icon + label centers."""
        for attempt in range(20):
            try:
                if window_probe()[1] == list_name:
                    return
            except RuntimeError:
                pass
            if attempt == 4 and list_name != "Inbox":
                # Project rows can leave the next Today click dead; bounce via Inbox.
                try:
                    click_ax_id("list.sidebar.inbox")
                    time.sleep(0.4)
                except RuntimeError:
                    pass
            ident = SIDEBAR_LIST_IDS.get(list_name)
            try:
                if ident:
                    x, y = ax_center(ident)
                else:
                    x, y = static_center(list_name)
            except RuntimeError:
                time.sleep(0.3)
                continue
            hid_click(x, y)
            time.sleep(0.35)
        raise SystemExit(f"never reached list {list_name!r}")

    force_seed = os.environ.get("SEED", "").strip().lower() in ("1", "true", "yes")
    skip_seed_env = os.environ.get("SKIP_SEED", "").strip().lower() in (
        "1",
        "true",
        "yes",
    )
    if skip_seed_env:
        # Explicit skip wins over SEED and over the sparse-vault probe.
        skip_seed = True
        print("SKIP_SEED — leaving seed skipped", flush=True)
    elif force_seed:
        skip_seed = False
    else:
        skip_seed = True
        try:
            go("Today")
            titles = outline_titles()
            if not titles:
                print("could not read Today titles — leaving seed skipped", flush=True)
            elif not any(
                t == "Walk for twenty minutes"
                or t.startswith("Walk for twenty minutes")
                or t == "Order paint samples"
                or t.startswith("Order paint samples")
                for t in titles
            ):
                print("vault looks sparse — seeding", flush=True)
                skip_seed = False
        except (SystemExit, RuntimeError):
            skip_seed = False
    need_lists = any(
        want(s)
        for s in (
            "01-today",
            "02-inbox",
            "03-scheduled",
            "04-backlog",
        )
    )
    # Leave Kitchen (probe used project coords) via Inbox so Today lands —
    # skip when we only need Kitchen / editor shots (avoids a costly rescan).
    if need_lists or not skip_seed:
        go("Inbox")
    if skip_seed:
        print("skipping dense seed (set SEED=1 to refill a sparse vault)", flush=True)
    else:
        seed_dense(go)

    if want("01-today"):
        go("Today")
        shot("01-today")
    if want("02-inbox"):
        go("Inbox")
        shot("02-inbox")
    if want("03-scheduled"):
        go("Scheduled")
        shot("03-scheduled")
    if want("04-backlog"):
        go("Backlog")
        shot("04-backlog")
    if want("05-project-kitchen") or want("06-editor-checklist"):
        # Prefer staying on Kitchen from the vault probe when list shots were skipped.
        on_kitchen = False
        try:
            on_kitchen = window_probe()[1] == "Kitchen"
        except RuntimeError:
            pass
        if not on_kitchen:
            go("Inbox")
            if not open_project("Kitchen"):
                raise SystemExit("never reached Kitchen for project shot")
        if want("05-project-kitchen"):
            # Escape any focused title field so the shot isn't a rename caret.
            key_code(53)
            time.sleep(0.3)
            shot("05-project-kitchen")
        if want("06-editor-checklist"):
            ensure_paint_open_on_kitchen()
            print("opening Paint the cupboards editor…", flush=True)
            if not open_todo_editor("Paint the cupboards"):
                raise SystemExit(
                    "todo editor sheet did not open for 06-editor-checklist"
                )
            # DEBUG ASC capture clears Mac title select-all after the sheet keys.
            time.sleep(0.7)
            shot("06-editor-checklist")

    try:
        run_as(
            'tell application "System Events" to tell process "Dayrule" to keystroke "l" using {command down, shift down}'
        )
    except RuntimeError:
        pass

    expected = only_shots if only_shots else {
        "01-today",
        "02-inbox",
        "03-scheduled",
        "04-backlog",
        "05-project-kitchen",
        "06-editor-checklist",
    }
    missing = [s for s in sorted(expected) if not (OUT / f"{s}.png").is_file()]
    n = len(list(OUT.glob("*.png")))
    print(f"wrote {n} pngs in {OUT} (agent account only)")
    if missing:
        raise SystemExit(f"missing screenshots: {missing}")


if __name__ == "__main__":
    main()
