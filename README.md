# Mova

<img src="Resources/icon.png" width="128" alt="Mova app icon">

A small macOS menu-bar app that switches keyboard layouts with a single key.

Tap 🌐 / fn, and Mova moves to the next layout in a fixed order, for example
EN → UK → RU → EN. A translucent strip shows all your languages and slides the
highlight to the active one.

*Mova* (мова) is Ukrainian for "language".

## Why

The built-in switcher gets awkward once you use three or more layouts:

- ⌃Space goes back to the *previous* layout instead of on to the next one.
- A quick press is sometimes ignored or applied late.
- The language badge at the text caret can show the wrong language.

Mova always cycles forward, checks that each switch really happened, and can
hide the caret badge.

## Features

- **One-key switching.** Mova acts when you release the key, and only after a
  short tap on its own. Holding the key or using it in a shortcut does nothing.
- **Choice of key.** 🌐 / fn, Right ⌘, Right ⌥, Left ⌥ or Caps Lock.
- **On-screen strip.** Place it in the center, in a corner or next to the
  menu-bar indicator, and set how long it stays visible.
- **Menu-bar indicator.** Shows the current language; click it to pick another.

Optional, in Settings:

- Direct hotkeys: ⌃1, ⌃2, ⌃3… select a specific layout
- A separate remembered layout for each app
- A sound on every switch
- A compact indicator at the text caret, in apps that expose its position
- Hiding the native macOS caret badge (on by default)
- Launch at login

## Requirements

- macOS 14 or later
- Two or more keyboard layouts enabled in System Settings
- The download: a Mac with Apple silicon (M1 or later)
- To build from source: a recent Xcode or Command Line Tools with the macOS 26 SDK or later

## Install

**[Download Mova.zip](https://github.com/Proph7000/Mova/releases/latest/download/Mova.zip)**

1. Unzip it and move `Mova.app` to the Applications folder.
2. Open Mova. macOS blocks it the first time; see below.

### Allow the app to open

Mova isn't signed with a paid Apple Developer ID or notarized by Apple, so macOS
can't check who made it and blocks the first launch. If you trust this
repository, allow it once:

1. Try to open Mova, then close the warning. Don't choose **Move to Trash**.
2. Open System Settings → **Privacy & Security** and scroll down to the message
   about Mova.
3. Click **Open Anyway** and confirm.

If the button isn't there, try to open Mova again and go back to that page. You
can also remove the download mark in Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/Mova.app
```

If you'd rather not run a downloaded app, build it yourself.

### Build from source

```bash
git clone https://github.com/Proph7000/Mova.git
cd Mova
scripts/bundle.sh
mv build/Mova.app /Applications/
open /Applications/Mova.app
```

The script calls `swiftc` directly, so the full Xcode isn't needed. Add `--zip`
to also create `build/Mova.zip`.

## Set up

1. **Allow Accessibility access** in System Settings → Privacy & Security →
   Accessibility. Mova needs it to notice the switch key and to trigger the
   switch.
2. **If you use 🌐 / fn**, set System Settings → Keyboard → "Press 🌐 key to" to
   **Do Nothing**. If it is set to change the input source, macOS does the
   switching by its own rules and Mova only shows the strip.
3. **Keep the system shortcut on.** "Select next source in Input menu" must be
   enabled as ⌃⌥Space (the default) in System Settings → Keyboard → Keyboard
   Shortcuts → Input Sources.
4. **Reopen your apps, or log out and back in,** to hide the native caret badge.
   Each app reads this setting only when it starts.

### Keep the indicator visible

When the menu bar runs out of room, macOS 27 hides the leftmost icons behind a
double arrow. Click the arrow to show them, then hold ⌘ and drag the Mova
indicator to the right.

### Keep the permission across rebuilds

macOS ties the Accessibility permission to the app's signature. The script signs
with a keychain code-signing identity named `Mova Self-Signed` if there is one.
Otherwise it uses an ad-hoc signature, and you may have to grant access again
after every rebuild. To use another identity:

```bash
MOVA_SIGN_ID="Your Identity" scripts/bundle.sh
```

## Privacy

Mova watches key presses only to detect the switch key and the direct hotkeys.
It doesn't record what you type, and it contains no networking code.

## How it works

A `CGEventTap` detects a clean tap of the switch key. Mova then sends macOS its
own "next input source" shortcut, so the switch is a native one. If the target
layout isn't active after 250 ms, Mova selects it directly through the Text
Input Sources API.

| Path | Role |
| --- | --- |
| `App/SwitchCoordinator.swift` | Connects key taps, switching, the strip and the sound |
| `App/Preferences.swift` | Saved settings |
| `Input/EventTapController.swift` | Tells a tap from a hold or a shortcut |
| `Input/SystemShortcut.swift` | Sends the system shortcut |
| `Input/InputSourceManager.swift` | Lists and selects layouts |
| `UI/SwitchHUD.swift` | The on-screen strip and caret indicator |
| `UI/SettingsView.swift` | Settings window |

All paths are inside `Sources/Mova`.

## Known limitations

- The forward order has been tested with three layouts only.
- The caret indicator doesn't appear in apps that hide the caret position, such
  as Chrome.
- Re-typing a word typed in the wrong layout appears in Settings but isn't
  implemented yet.
