<p align="center"><img src="Assets/AppIcon-512.png" width="96" alt="CapSnap" /></p>
<h1 align="center">CapSnap</h1>

<div align="center">

**Instant Korean–English switching on Caps Lock key-down.**

Caps Lock을 누르는 순간, 한영이 바뀝니다.

<img src="https://img.shields.io/badge/macOS-14%2B-303136?style=flat-square&labelColor=55575C" alt="macOS 14+" />
<img src="https://img.shields.io/badge/Permissions-0%20by%20default-385E50?style=flat-square&labelColor=55575C" alt="Permissions: 0 by default" />
<img src="https://img.shields.io/badge/Apple-Notarized-303136?style=flat-square&labelColor=55575C" alt="Apple Notarized" />
<img src="https://img.shields.io/badge/DMG-1.4%20MB-303136?style=flat-square&labelColor=55575C" alt="DMG 1.4 MB" />
<img src="https://img.shields.io/badge/License-MIT-303136?style=flat-square&labelColor=55575C" alt="License MIT" />

[한국어](README.md) · English

<a href="docs/media/demo-hero.gif"><img src="docs/media/demo-hero.gif" width="640" alt="CapSnap HUD Demo" /></a>

</div>

CapSnap is a lightweight open source macOS menu bar utility that switches between Korean and English input sources on Caps Lock key-down. The default two-source Korean and English setup needs no additional permissions. If you enable Japanese, Chinese, or any third input source, or turn on the 400ms hold option, CapSnap runs in Extended mode, which requires Event Posting permission (`CGPreflightPostEventAccess`).

## Installation

```bash
brew install --cask sobamemil/tap/capsnap
```

[Download the notarized DMG · 1.4 MB](https://github.com/sobamemil/capsnap/releases/latest)

> On first launch, click Apply to finish setup.

## Seven switch indicators

<p align="center"><a href="docs/media/themes-gallery.png"><img src="docs/media/themes-gallery.png" width="800" alt="CapSnap seven switch indicators" /></a></p>

> From the quiet default indicator to the cat hanging from the notch, preview and pick in Settings.

## Why CapSnap?

The macOS default waits to tell a long Caps Lock press apart from a switch. CapSnap switches on key-down and moves uppercase lock to `Shift + Caps Lock`.

| | macOS default | CapSnap defaults |
| :--- | :--- | :--- |
| Switch timing | Wait to distinguish a long press | On key-down |
| Uppercase lock | Long Caps Lock press | `Shift + Caps Lock` |
| Switch indicator | System default | Seven styles |
| Extra permissions | None | None |

> The default setup with two Korean and English input sources needs no additional permissions. Extended mode, such as three or more input sources or the 400ms hold option, requires Event Posting permission (`CGPreflightPostEventAccess`). Input Monitoring is not used.

## Settings and key features

<p align="center"><a href="docs/media/settings-preview.png"><img src="docs/media/settings-preview.png" width="520" alt="CapSnap Settings" /></a></p>

- Choose the uppercase lock policy (`Shift + Caps Lock`, Off, 400ms hold)
- Show or hide the menu bar icon (`⇪`, `한/A`, or hidden)
- Switch sound and trackpad haptics
- Hide the switch indicator in full-screen apps
- Reapply automatically when an external keyboard connects or after sleep

## Technical notes

<details><summary>How does it switch without permissions?</summary>

**Default mode**

- Applies a kernel HID level `Caps Lock -> F19` (`0x700000039 -> 0x70000006E`) mapping in-process through `IOHIDEventSystemClient` and wires it directly to the macOS system input source switch shortcut (Symbolic HotKey `61`).
- No global `CGEventTap` is installed. The default setup requires neither Accessibility nor Input Monitoring permission.
- Switches when the key goes down instead of waiting for key-up, through the OS kernel and WindowServer path with no extra delay.
- In Secure Event Input contexts such as password fields, system authentication dialogs, and terminal `sudo` prompts, a plain Caps Lock press in Default mode is handled directly by the OS through the kernel HID mapping and system shortcut `61`, so it is not blocked by an event tap. `Shift` overlap correction and Extended mode fall back to the `@MainActor` `TISSelectInputSource` path instead of `CGEvent` pulses during secure input.
- CapSnap does not intercept keyboard input through a global event tap.

**Default mode and Extended mode compared**

| | Default mode | Extended mode |
| :--- | :--- | :--- |
| Conditions | Two Korean and English input sources with `Shift + Caps Lock` or uppercase lock off (slot `61` unoccupied) | Three or more input sources, `400ms hold`, or slot `61` occupied externally (slot `60` unoccupied and Event Posting permission approved) |
| Switching path | Kernel HID (`Caps Lock -> F19` or another unoccupied function key) wired directly to macOS shortcut `61`. Only `Shift` overlap correction receives Carbon events for a pulse or falls back to the `@MainActor` `TIS` path. | Kernel HID trigger key mapping plus Carbon `RegisterEventHotKey`. With two input sources, `CGEvent` pulses trigger shortcut `60`. With three or more sources, `InputSourceSelectionTracker` (tracks the Korean and Latin pair or the top two MRU sources) switches directly through `@MainActor` `TISSelectInputSource`. |
| Permissions | None | Event Posting permission (`CGPreflightPostEventAccess`). Input Monitoring is not used. |
| Secure Input behavior | Plain presses are handled directly by the OS through the kernel HID mapping and shortcut `61` (`Shift` overlap fallback uses the `@MainActor` `TIS` path) | When `IsSecureEventInputEnabled()` is true, falls back from `CGEvent` pulses to the `@MainActor` `TISSelectInputSource` (`InputSourceSelectionTracker`) path. The OS secure input session policy may still limit switching. |

**Swift 6 `@MainActor` isolation**

- In Swift 6 language mode, the entire `HIToolbox` call path (`TISCopyCurrentKeyboardInputSource`, `TISSelectInputSource`, and others) is isolated to `@MainActor`.
- Swift 6 `@MainActor` isolation prevents calls to `TIS*` from non-main threads at compile time. This guards against main queue assertion crashes that can occur on macOS 26 and 27 when `HIToolbox` APIs are called from a background thread.

</details>

<details><summary>Keyboard conflicts and automatic recovery</summary>

**Preventing stuck uppercase and defending against Shift overlap**

- Caps Lock pressed alone during normal typing does not turn on uppercase lock.
- Three uppercase lock policies are available. `Shift + Caps Lock` (default, Default mode), uppercase lock off (Default mode), and `400ms hold` (uppercase lock only on a long press, which needs Event Posting permission in Extended mode).
- CapSnap distinguishes the Shift overlap window, where Caps Lock is pressed right after typing an uppercase letter before the finger fully leaves Shift. In that window it prevents uppercase lock from misfiring instead of switching input sources.

**Recovery without polling**

- There is no polling loop that calls `hidutil` or another process every second.
- Only event-driven notifications are observed. `IORegistry` notifications for HID device attach and detach, `NSWorkspace` wake from sleep, and screen unlock.
- When a USB or Bluetooth external keyboard connects or the Mac wakes from sleep, mappings reapply through a two-stage debounce at 0.3 seconds and 2.0 seconds (first pass at 0.3 seconds, second pass at 2.0 seconds). Uppercase lock left on abnormally is cleared automatically.

**Four automatic conflict checks**

CapSnap diagnoses the four common causes of double switches or ignored mappings.

1. **Modifier keys and persistent mapping conflicts:** changed Modifier Keys values in macOS System Settings and leftover `hidutil` LaunchAgent (`UserKeyMapping`) entries such as FOCD.
2. **Virtual keyboard daemon conflicts:** active `Karabiner-Elements` virtual HID daemons (`karabiner_grabber`, `Karabiner-VirtualHIDDevice`).
3. **Duplicate Korean and English switchers:** another input switching utility intercepting the same key at the same time.
4. **macOS default option conflict:** the system `Use Caps Lock to switch to and from ABC` option being enabled.

</details>

<details><summary>Known limits and compatibility</summary>

CapSnap relies on system frameworks and some private interfaces, so OS, hardware, and system policy limits apply.

- **Three or more input sources and 400ms hold:** activating Japanese, Chinese, or any third input source alongside Korean and English, or choosing the `400ms hold` uppercase lock policy, cannot be handled by hotkey cycling in Default mode alone. CapSnap uses Extended mode, which requires Event Posting permission (`CGPreflightPostEventAccess`). With three or more sources active, `InputSourceSelectionTracker` tracks the recently used Korean and Latin pair (or the top two most recently used input sources) so switching does not drift into a third language, then switches directly to the intended source through `@MainActor` `TISSelectInputSource`. When `400ms hold` is confirmed, CapSnap restores the previous original input source ID directly. Input Monitoring is not used. Behavior with each language can still vary with the system input source setup and how an app handles text input.
- **Bluetooth keyboard physical LEDs:** mapping Caps Lock to `F19` at the kernel HID level suppresses the unnecessary Caps Lock LED on built-in MacBook keyboards and most wired keyboards. Some Bluetooth keyboards toggle their physical LED in firmware when the key switch is pressed, independent of the OS HID LED report, so the physical LED may not match the actual uppercase state.
- **Per-app input caches:** if macOS `Automatically switch to a document's input source` is enabled, or some cross-platform apps, games, and remote desktop clients cache their own input context, the menu bar state and the app's internal input state can lag by one beat right after focus changes.
- **Hotkey slots 61 and 60 and function key protection:** Default mode uses system shortcut `61` (select the next source from the input menu). Extended mode uses `60` (select the previous input source) and an automatically selected candidate function key in priority order (`F19`, `F18`, `F17`, `F16`, `F13`). If external shortcuts occupy both slots `61` and `60`, or every candidate function key is taken, CapSnap does not overwrite existing user shortcuts. It holds the mapping and explains the conflict in diagnostics.
- **Private and nonstandard interfaces:** CapSnap uses interfaces that are not declared in public SDK headers or live in private paths. `IOHIDEventSystemClientCreate` exists in IOKit.framework but is not declared in public headers, so it is declared in a separate C bridge. `CGSGetSymbolicHotKeyValue` and `CGSIsSymbolicHotKeyEnabled` are resolved dynamically through `dlsym`, and `/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings` is run to apply shortcut changes. If a macOS update or policy change alters these names, paths, or behavior, the related features may be limited.
- **Fallback behavior when interfaces fail:** if `IOHIDEventSystemClientCreate` fails or local HID keyboard enumeration fails, CapSnap keeps existing backup records, rolls back Carbon and symbolic hotkey changes, holds the mapping, and keeps the menu bar app running. If `CGSessionCopyCurrentDictionary` returns `nil` or the session key cannot be determined, CapSnap treats the state as locked and blocks mapping reapplication and hardware Caps Lock writes until an actual unlock is confirmed. If the `CGSGetSymbolicHotKeyValue` symbol is missing or returns an error, CapSnap verifies shortcut state against the saved `com.apple.symbolichotkeys` preferences. If `activateSettings` is missing, fails to run, or does not finish within 1.5 seconds, CapSnap exits that step without blocking the main thread, and shortcut changes may not take effect immediately. If Event Posting permission is missing, fewer than two unoccupied function keys remain, or slot `60` is occupied by an external shortcut, Extended mode is unavailable. CapSnap falls back to the Default mode kernel path only when slot `61` is free. If slot `61` is also occupied, it leaves existing shortcuts untouched and holds the mapping. If `Secure Input` is active or `CGPreflightPostEventAccess` check or `CGEvent` creation fails during `Shift` overlap correction or an Extended mode pulse switch, CapSnap falls back to preferred input source toggling through `@MainActor` `InputSourceSelectionTracker` and `TISSelectInputSource`.

</details>

<details><summary>Build from source</summary>

**Requirements**

- macOS 14.0 or later
- Xcode 16.3 or later with Swift 6.2 or later (`swift-tools-version: 6.2` in `Package.swift`)

**Tests and bundling**

```bash
swift test
```

```bash
./Scripts/bundle.sh
open dist/CapSnap.app
```

`./Scripts/bundle.sh` assembles `dist/CapSnap.app`, includes `Assets/AppIcon.icns` when present, and applies a local ad-hoc signature. The app runs in the menu bar without a Dock icon.

Debug bundling and release ZIP packaging:

```bash
./Scripts/bundle.sh --debug
VERSION=1.0.0 ./Scripts/bundle.sh --zip
```

This produces `dist/CapSnap-1.0.0.zip`. Version and Developer ID signing:

```bash
VERSION=1.0.0 BUILD_NUMBER=1 SIGN_IDENTITY="Developer ID Application: ..." ./Scripts/bundle.sh --zip
```

DMG release with Developer ID signing, notarization, stapling, and Gatekeeper verification:

```bash
VERSION=1.0.0 ./Scripts/release.sh
```

This produces `dist/CapSnap.app` and `dist/CapSnap-1.0.0.dmg`.

</details>

## Acknowledgments and license

CapSnap's architecture and macOS edge case verification reference the open source projects below. Thanks to their authors and contributors.

- **gksdud**: macOS Korean and English switching utility structure and usability
- **keystone**: lightweight key remapping and input switching design
- **FOCD**: `hidutil` based `Caps Lock -> F19` mapping idea and immediate switching path verification
- **hankey**: real world edge cases in Korean input source switching
- **HangulKeyChanger**: macOS Korean and English switching shortcut integration
- **macism**: `HIToolbox` input source selection behavior and per-app switching characteristics
- **kawa**: macOS input source shortcut management structure

MIT License. Copyright (c) 2026 sobamemil (SobaLabs). See [LICENSE](LICENSE) for details.
