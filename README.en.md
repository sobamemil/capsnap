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

<p align="center">
  <a href="https://github.com/sobamemil/capsnap/releases/latest">
    <img src="https://img.shields.io/badge/Download_DMG-v1.0.0-1D1D1F?style=for-the-badge&logo=apple&logoColor=white&labelColor=303136" alt="Download DMG" />
  </a>
</p>

<a href="docs/media/demo-hero.gif"><img src="docs/media/demo-hero.gif" width="640" alt="CapSnap HUD Demo" /></a>

</div>

I got tired of macOS pausing on Caps Lock before switching between Korean and English, so I wrote a small menu bar app that switches the moment the key goes down. With just Korean and English enabled, it needs no extra permissions. If you enable Japanese, Chinese, or any third input source, or turn on the 400ms hold option, it runs in Extended mode and asks for Event Posting permission (`CGPreflightPostEventAccess`).

## Install

### Direct download

<a href="https://github.com/sobamemil/capsnap/releases/latest"><img src="https://img.shields.io/badge/Download_DMG-v1.0.0-1D1D1F?style=for-the-badge&logo=apple&logoColor=white&labelColor=303136" alt="Download DMG" /></a>

Notarized DMG (1.4 MB). Drag CapSnap into `Applications` and open it.

### Homebrew

```bash
brew install --cask sobamemil/tap/capsnap
```

On first launch, click **Apply** in Settings to turn the key mapping on.

## Seven switch indicators

<p align="center"><a href="docs/media/themes-gallery.png"><img src="docs/media/themes-gallery.png" width="800" alt="CapSnap seven switch indicators" /></a></p>

Pick anything from a quiet default badge to a cat hanging off the notch, right in Settings.

## Why CapSnap?

macOS holds back on Caps Lock to tell a quick tap apart from holding it down for uppercase lock. CapSnap switches on key-down and moves uppercase lock to `Shift + Caps Lock`.

| | macOS default | CapSnap defaults |
| :--- | :--- | :--- |
| Switch timing | Waits to check for a long press | On key-down |
| Uppercase lock | Long Caps Lock press | `Shift + Caps Lock` |
| Switch indicator | System default | Seven styles |
| Extra permissions | None | None |

With the default two-source Korean and English setup, no extra permissions are needed. Extended mode (three or more input sources or the 400ms hold option) needs Event Posting (`CGPreflightPostEventAccess`). Input Monitoring is never used.

## Settings

<p align="center"><a href="docs/media/settings-preview.png"><img src="docs/media/settings-preview.png" width="520" alt="CapSnap Settings" /></a></p>

- Choose how uppercase lock works (`Shift + Caps Lock`, Off, or 400ms hold)
- Menu bar icon style (`⇪`, `한/A`, or hidden)
- Switch sound and trackpad haptics
- Hide the switch indicator in full-screen apps
- Reapply mapping when you plug in an external keyboard or wake from sleep

## Technical notes

<details><summary>How it switches without permissions</summary>

**Default mode**

- Uses `IOHIDEventSystemClient` inside the app to map `Caps Lock -> F19` (`0x700000039 -> 0x70000006E`) at the kernel HID level, wired directly to macOS input source shortcut `61`.
- Never installs a global `CGEventTap`, so neither Accessibility nor Input Monitoring is needed in Default mode.
- Switches on key-down rather than waiting for key-up, going straight through the OS and WindowServer path.
- In Secure Event Input contexts like password fields, system dialogs, and `sudo` prompts, a plain Caps Lock press in Default mode is handled directly by the OS via the kernel mapping and shortcut `61`. `Shift` overlap handling and Extended mode fall back to `@MainActor` `TISSelectInputSource` instead of `CGEvent` pulses during secure input.

**Default mode vs Extended mode**

| | Default mode | Extended mode |
| :--- | :--- | :--- |
| When it runs | Two sources with `Shift + Caps Lock` or Off (slot `61` free) | Three or more sources, `400ms` hold, or slot `61` already taken (slot `60` free and Event Posting allowed) |
| Switching path | Kernel HID (`Caps Lock -> F19` or another free function key) wired to shortcut `61`. Carbon only steps in for `Shift` overlap correction, sending a pulse or falling back to `@MainActor` `TIS`. | Kernel HID trigger plus Carbon `RegisterEventHotKey`. With two sources, `CGEvent` pulses fire shortcut `60`. With three or more, `InputSourceSelectionTracker` (Korean and Latin pair, or top two MRU sources) switches directly via `@MainActor` `TISSelectInputSource`. |
| Permissions | None | Event Posting (`CGPreflightPostEventAccess`). Input Monitoring is not used. |
| Under Secure Input | Plain taps go straight through shortcut `61` (`Shift` overlap falls back to `@MainActor` `TIS`) | Switches from `CGEvent` pulses to `@MainActor` `TISSelectInputSource` when `IsSecureEventInputEnabled()` is true (OS policy can still restrict it) |

**Swift 6 `@MainActor` isolation**

- Every `HIToolbox` call (`TISCopyCurrentKeyboardInputSource`, `TISSelectInputSource`, and friends) lives on `@MainActor`.
- Calling `TIS*` off the main thread can hit main-queue assertion crashes on macOS 26 and 27. Swift 6 catches that at compile time.

</details>

<details><summary>Conflict checks and auto-recovery</summary>

**Keeping uppercase lock out of the way**

- Tapping Caps Lock on its own never locks uppercase during normal typing.
- Pick from three policies: `Shift + Caps Lock` (default, Default mode), Off (Default mode), or `400ms` hold (Extended mode, needs Event Posting permission).
- Catches `Shift` overlap too, when you hit Caps Lock a split second after typing a capital letter before fully letting go of `Shift`.

**Event-driven recovery (no polling)**

- There is no 1-second `hidutil` polling loop running in the background.
- CapSnap only listens for `IORegistry` HID attach/detach events, `NSWorkspace` wake, and screen unlock notifications.
- When you connect a USB or Bluetooth keyboard or wake the Mac, it reapplies the mapping in two passes (`0.3s` and `2.0s`) and clears any stuck uppercase lock state.

**Four common conflicts**

When switching fires twice or stops responding, CapSnap checks for the four usual suspects automatically.

1. Remapped Modifier Keys in System Settings, or a leftover `hidutil` LaunchAgent (`UserKeyMapping`, like FOCD)
2. Active `Karabiner-Elements` virtual HID daemons (`karabiner_grabber`, `Karabiner-VirtualHIDDevice`)
3. Another Korean and English switcher grabbing the same key
4. macOS's built-in `Use Caps Lock to switch to and from ABC` option left turned on

</details>

<details><summary>Known limits</summary>

Because CapSnap leans on system frameworks and a few undocumented macOS interfaces, there are real OS and hardware limits worth knowing upfront.

- **Three or more sources and 400ms hold**: adding Japanese, Chinese, or a third input source, or picking `400ms` hold, needs Extended mode and Event Posting permission (`CGPreflightPostEventAccess`). Input Monitoring is not used. With three or more sources active, `InputSourceSelectionTracker` remembers your Korean and Latin pair (or top two recent sources) so switching does not wander into a third language, then calls `@MainActor` `TISSelectInputSource` directly. Triggering `400ms` hold restores your previous input source ID. Behavior can still vary depending on your input source setup and the app in focus.
- **Bluetooth keyboard LEDs**: mapping Caps Lock to `F19` keeps the Caps Lock LED off on built-in MacBook keyboards and most wired boards. Some Bluetooth keyboards toggle their LED in firmware on press, ignoring the OS report, so the light can drift out of sync with the real uppercase state.
- **Apps that cache their own input state**: if `Automatically switch to a document's input source` is turned on, or in some cross-platform apps, games, and remote desktop clients, the menu bar indicator and the app's input state can briefly go out of sync after switching windows.
- **Hotkey slots 61 and 60 and function keys**: Default mode uses slot `61` (next input source). Extended mode uses slot `60` (previous source) and picks the first free key from `F19`, `F18`, `F17`, `F16`, `F13`. If both slots or all candidate keys are already taken, CapSnap leaves your shortcuts alone and shows the conflict instead of overwriting them.
- **Private macOS interfaces**: `IOHIDEventSystemClientCreate` lives in `IOKit.framework` without a public header, so it is declared through a small C bridge. `CGSGetSymbolicHotKeyValue` and `CGSIsSymbolicHotKeyEnabled` are looked up with `dlsym`. Shortcut updates run `/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings`. A future macOS release could change any of these names, paths, or behaviors.
- **When something fails**
  - If `IOHIDEventSystemClientCreate` or HID keyboard enumeration fails, CapSnap keeps your backup, rolls back Carbon and symbolic hotkey changes, skips applying, and keeps the menu bar app alive.
  - If `CGSessionCopyCurrentDictionary` returns `nil` or cannot confirm session state, CapSnap treats the Mac as locked and skips reapplying or writing hardware Caps Lock state until unlock is confirmed.
  - If `CGSGetSymbolicHotKeyValue` is missing or returns an error, CapSnap checks saved `com.apple.symbolichotkeys` preferences instead.
  - If `activateSettings` is missing, fails, or runs past `1.5s`, CapSnap stops waiting so the main thread never hangs. Shortcut changes may not take effect right away in that case.
  - If Event Posting permission is missing, fewer than two free function keys remain, or slot `60` is taken, Extended mode stays off. CapSnap falls back to Default mode if slot `61` is free, or leaves existing shortcuts untouched if both are taken.
  - If Secure Input is active, or `CGPreflightPostEventAccess` or `CGEvent` creation fails during `Shift` overlap correction or an Extended mode pulse, CapSnap falls back to `@MainActor` `InputSourceSelectionTracker` and `TISSelectInputSource`.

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

`./Scripts/bundle.sh` builds `dist/CapSnap.app`, bundles `Assets/AppIcon.icns` when present, and signs it ad-hoc. The app runs in the menu bar with no Dock icon.

Debug bundle and release ZIP:

```bash
./Scripts/bundle.sh --debug
VERSION=1.0.0 ./Scripts/bundle.sh --zip
```

That writes `dist/CapSnap-1.0.0.zip`. To set a version and sign with Developer ID:

```bash
VERSION=1.0.0 BUILD_NUMBER=1 SIGN_IDENTITY="Developer ID Application: ..." ./Scripts/bundle.sh --zip
```

Full DMG release with Developer ID signing, notarization, stapling, and Gatekeeper checks:

```bash
VERSION=1.0.0 ./Scripts/release.sh
```

That outputs `dist/CapSnap.app` and `dist/CapSnap-1.0.0.dmg`.

</details>

## Credits and license

I learned a lot from `gksdud`, `keystone`, `FOCD`, `hankey`, `HangulKeyChanger`, `macism`, and `kawa` while putting this together. Thanks to everyone behind those projects.

MIT License. Copyright (c) 2026 sobamemil (SobaLabs). See [LICENSE](LICENSE).
