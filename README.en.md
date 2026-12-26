<p align="center"><img src="Assets/AppIcon-512.png" width="96" alt="CapSnap" /></p>
<h1 align="center">CapSnap</h1>

<div align="center">

**Instant Korean–English switching on Caps Lock key-down.**

Caps Lock을 누르는 순간, 한영이 바뀝니다.

<img src="https://img.shields.io/badge/macOS-14%2B-303136?style=flat-square&labelColor=55575C" alt="macOS 14+" />
<img src="https://img.shields.io/badge/Permissions-0%20by%20default-385E50?style=flat-square&labelColor=55575C" alt="Permissions: 0 by default" />
<img src="https://img.shields.io/badge/Apple-Notarized-303136?style=flat-square&labelColor=55575C" alt="Apple Notarized" />
<img src="https://img.shields.io/badge/DMG-1.4%20MB-303136?style=flat-square&labelColor=55575C" alt="DMG 1.4 MB" />
<img src="https://img.shields.io/badge/License-GPLv3-303136?style=flat-square&labelColor=55575C" alt="License GPLv3" />

[한국어](README.md) · English

<p align="center">
  <a href="https://github.com/sobamemil/capsnap/releases/latest">
    <img src="https://img.shields.io/badge/Download_DMG-v1.0.0-1D1D1F?style=for-the-badge&logo=apple&logoColor=white&labelColor=303136" alt="Download DMG" />
  </a>
</p>

<a href="docs/media/demo-hero.gif"><img src="docs/media/demo-hero.gif" width="640" alt="CapSnap HUD Demo" /></a>

</div>

macOS menu bar app that switches between Korean and English on Caps Lock key-down. Requires no extra permissions with two input sources (Korean and English). Enabling a third input source or the 400ms hold option switches to Extended mode and requests Event Posting permission (`CGPreflightPostEventAccess`).

## Installation

### Direct download

<a href="https://github.com/sobamemil/capsnap/releases/latest"><img src="https://img.shields.io/badge/Download_DMG-v1.0.0-1D1D1F?style=for-the-badge&logo=apple&logoColor=white&labelColor=303136" alt="Download DMG" /></a>

Notarized DMG (1.4 MB). Open it, drag CapSnap into `Applications`, and launch.

### Homebrew

```bash
brew install --cask sobamemil/tap/capsnap
```

On first launch, click **Apply** in Settings to activate the key mapping.

## Themes

<p align="center"><a href="docs/media/themes-gallery.png"><img src="docs/media/themes-gallery.png" width="800" alt="CapSnap seven switch indicators" /></a></p>

Seven indicator styles, from minimal defaults to a notch-attached cat, selectable with live preview in Settings.

## Comparison

macOS delays Caps Lock to distinguish a quick tap from holding it down for uppercase lock. CapSnap switches on key-down and moves uppercase lock to `Shift + Caps Lock`.

| | macOS default | CapSnap defaults |
| :--- | :--- | :--- |
| Switch timing | Waits for long-press check | On key-down |
| Uppercase lock | Long Caps Lock press | `Shift + Caps Lock` |
| Switch indicator | System default | Seven styles |
| Extra permissions | None | None |

Default mode (two Korean/English input sources) requires no extra permissions. Extended mode (three or more sources, or 400ms hold) requires Event Posting (`CGPreflightPostEventAccess`). Input Monitoring is never used.

## Settings

<p align="center"><a href="docs/media/settings-preview.png"><img src="docs/media/settings-preview.png" width="520" alt="CapSnap Settings" /></a></p>

- Uppercase lock mode (`Shift + Caps Lock`, Off, or 400ms hold)
- Menu bar icon (`⇪`, `한/A`, or hidden)
- Switch sound and trackpad haptics
- Hide switch indicator in full-screen apps
- Reapply mapping on external keyboard attach and wake from sleep

## Technical Details

<details><summary>How it works</summary>

**Default mode**

- Maps `Caps Lock -> F19` (`0x700000039 -> 0x70000006E`) at the kernel HID level via `IOHIDEventSystemClient`, bound directly to macOS input source shortcut `61`.
- Does not install a global `CGEventTap`, so neither Accessibility nor Input Monitoring is required.
- Switches on key-down through the OS and WindowServer path instead of waiting for key-up.
- Under Secure Event Input (password fields, system prompts, terminal `sudo`), plain Caps Lock presses are handled directly by the OS via the kernel mapping and shortcut `61`. `Shift` overlap correction and Extended mode fall back to `@MainActor` `TISSelectInputSource` instead of `CGEvent` pulses.

**Default mode vs Extended mode**

| | Default mode | Extended mode |
| :--- | :--- | :--- |
| Active when | Two sources with `Shift + Caps Lock` or Off (slot `61` free) | Three or more sources, `400ms` hold, or slot `61` occupied (slot `60` free and Event Posting allowed) |
| Switching path | Kernel HID (`Caps Lock -> F19` or another free function key) bound to shortcut `61`. Carbon handles `Shift` overlap only, sending a pulse or `@MainActor` `TIS` call. | Kernel HID trigger plus Carbon `RegisterEventHotKey`. Two sources send `CGEvent` pulses for slot `60`. Three or more use `InputSourceSelectionTracker` (Korean/Latin pair or top two MRU) with `@MainActor` `TISSelectInputSource`. |
| Permissions | None | Event Posting (`CGPreflightPostEventAccess`). Input Monitoring is not used. |
| Under Secure Input | Plain taps go through slot `61` (`Shift` overlap uses `@MainActor` `TIS`) | Uses `@MainActor` `TISSelectInputSource` instead of `CGEvent` when `IsSecureEventInputEnabled()` is true (subject to OS policy) |

**Swift 6 `@MainActor` isolation**

- All `HIToolbox` calls (`TISCopyCurrentKeyboardInputSource`, `TISSelectInputSource`) are isolated to `@MainActor`.
- Prevents main-queue assertion crashes on macOS 26 and 27 caused by off-main `TIS*` calls at compile time.

</details>

<details><summary>Conflict detection and recovery</summary>

**Preventing accidental uppercase lock**

- Plain Caps Lock taps never engage uppercase lock during typing.
- Three policies: `Shift + Caps Lock` (default, Default mode), Off (Default mode), or `400ms` hold (Extended mode, requires Event Posting).
- Handles `Shift` overlap when Caps Lock is pressed before `Shift` is fully released after typing a capital letter.

**Event-driven recovery (no polling)**

- Runs no periodic `hidutil` polling loop.
- Listens only to `IORegistry` HID attach/detach events, `NSWorkspace` wake, and screen unlock notifications.
- Reapplies mapping in two passes (`0.3s` and `2.0s`) and clears stale uppercase lock state on USB/Bluetooth keyboard attach or wake.

**Four checked conflicts**

On double-switching or unresponsive input, CapSnap checks four common causes:

1. Remapped Modifier Keys in System Settings or a leftover `hidutil` LaunchAgent (`UserKeyMapping`)
2. Active `Karabiner-Elements` virtual HID daemons (`karabiner_grabber`, `Karabiner-VirtualHIDDevice`)
3. Another Korean/English switcher bound to the same key
4. macOS built-in `Use Caps Lock to switch to and from ABC` option enabled

</details>

<details><summary>Known limits</summary>

Because CapSnap depends on system frameworks and undocumented macOS interfaces, the following OS and hardware limits apply.

- **Three or more sources and 400ms hold**: requires Extended mode and Event Posting permission (`CGPreflightPostEventAccess`). Input Monitoring is not used. With three or more sources, `InputSourceSelectionTracker` tracks the Korean/Latin pair (or top two recent sources) and calls `@MainActor` `TISSelectInputSource`. Confirmed `400ms` holds restore the previous input source ID. Behavior may vary by input source combination and focused app.
- **Bluetooth keyboard LEDs**: built-in MacBook keyboards and most wired keyboards keep the Caps Lock LED off under `F19` mapping. Some Bluetooth keyboards control their LED in firmware regardless of OS state, which can cause LED mismatch.
- **Apps caching input state**: with `Automatically switch to a document's input source` enabled, or in some cross-platform apps, games, and remote desktop clients, the menu bar indicator and actual input state can briefly desync after window switches.
- **Hotkey slots 61/60 and function keys**: Default mode uses slot `61` (next input source). Extended mode uses slot `60` (previous) and the first free key among `F19`, `F18`, `F17`, `F16`, `F13`. If all are occupied, CapSnap leaves existing shortcuts intact and reports the conflict.
- **Private macOS interfaces**: `IOHIDEventSystemClientCreate` lacks a public header in `IOKit.framework` and is declared via a small C bridge. `CGSGetSymbolicHotKeyValue` and `CGSIsSymbolicHotKeyEnabled` are resolved with `dlsym`. Shortcut changes invoke `/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings`. Future macOS releases may alter these names, paths, or behavior.
- **Failure handling**
  - If `IOHIDEventSystemClientCreate` or HID keyboard enumeration fails, CapSnap preserves backups, rolls back Carbon and shortcut changes, and keeps the menu bar app running.
  - If `CGSessionCopyCurrentDictionary` returns `nil` or cannot confirm session state, CapSnap assumes locked state and defers remapping and hardware Caps Lock writes until unlock is confirmed.
  - If `CGSGetSymbolicHotKeyValue` is unavailable or fails, CapSnap verifies state against `com.apple.symbolichotkeys` preferences.
  - If `activateSettings` is missing, fails, or exceeds `1.5s`, CapSnap stops waiting to avoid blocking the main thread. Shortcut changes may not apply immediately.
  - If Event Posting permission is denied, fewer than two function keys are free, or slot `60` is occupied, Extended mode stays disabled. CapSnap falls back to Default mode if slot `61` is free, or leaves shortcuts unchanged.
  - If Secure Input is active, or `CGPreflightPostEventAccess` or `CGEvent` creation fails during `Shift` overlap correction or an Extended mode pulse, CapSnap falls back to `@MainActor` `InputSourceSelectionTracker` and `TISSelectInputSource`.

</details>

<details><summary>Build from source</summary>

**Requirements**

- macOS 14.0 or later
- Xcode 16.3 / Swift 6.2 or later (`swift-tools-version: 6.2` in `Package.swift`)

**Test and run**

```bash
swift test
./Scripts/bundle.sh
open dist/CapSnap.app
```

`./Scripts/bundle.sh` builds `dist/CapSnap.app`, bundles `Assets/AppIcon.icns` when present, and signs ad-hoc. Runs as a menu bar app with no Dock icon.

Debug build and release ZIP:

```bash
./Scripts/bundle.sh --debug
VERSION=1.0.0 ./Scripts/bundle.sh --zip
```

Versioned build with Developer ID signing:

```bash
VERSION=1.0.0 BUILD_NUMBER=1 SIGN_IDENTITY="Developer ID Application: ..." ./Scripts/bundle.sh --zip
```

Full DMG release with Developer ID signing, notarization, stapling, and Gatekeeper verification:

```bash
VERSION=1.0.0 ./Scripts/release.sh
```

Outputs `dist/CapSnap.app` and `dist/CapSnap-1.0.0.dmg`.

</details>

## Contributing & Support

- Bug reports, conflict reports, new HUD theme ideas, and PRs are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for details.

<div align="center">
  <br />
  <p><b>If CapSnap helps your workflow, consider starring ⭐ the repo or buying me a coffee!</b></p>
  <p>
    <a href="https://buymeacoffee.com/sobamemil" target="_blank">
      <img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="44" />
    </a>
    &nbsp;&nbsp;
    <a href="https://github.com/sponsors/sobamemil" target="_blank">
      <img src="docs/media/btn-github-sponsors.svg" alt="GitHub Sponsors" height="44" />
    </a>
    &nbsp;&nbsp;
    <a href="https://qr.kakaopay.com/Ej7plTuEi" target="_blank">
      <img src="docs/media/btn-kakaopay.svg" alt="KakaoPay" height="44" />
    </a>
  </p>
</div>

## License

GNU General Public License v3.0 (`GPL-3.0`). Copyright (c) 2026 sobamemil (SobaLabs). See [LICENSE](LICENSE).
