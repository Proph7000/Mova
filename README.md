# Mova

A native macOS menu-bar app for custom keyboard **language switching** — built
to fix the annoyances of the system switcher for people who type in several
languages.

## Why

The macOS input-source switcher has three problems this app removes:

1. **The first press is swallowed.** The system switch is asynchronous and its
   event tap gets disabled by timeout, so the first tap after idle — and the
   first letter you type right after switching — often gets lost.
2. **It goes “back to the previous” layout**, not forward, which is confusing
   with 3+ languages.
3. **The big system HUD** is heavy and always centered.

Mova switches **synchronously on key-up**, always **cycles forward** (like
Windows Alt+Shift), and shows a **compact two-letter HUD** you can place
anywhere.

## Features (all optional)

- **Fire on release, not press.** The trigger key is often the start of a
  shortcut, so Mova acts only on a clean *tap* (key held < ~250 ms, no other
  key in between). Holding it for a shortcut does nothing.
- **Forward-only cycling** over your enabled layouts, wrap-around.
- **Compact HUD** with the 2-letter code (EN / UK / RU). Position: center, any
  corner, near the menu-bar indicator, or **following the cursor** (with a
  fallback position).
- **Menu-bar indicator** showing the current language, with a click-to-pick
  list.
- **Direct language hotkeys** — ⌃1 / ⌃2 / ⌃3 jump straight to a language (no
  cycling; best for 3+ languages).
- **Per-app layout memory** — restores the layout you last used in each app.
- **Sound on switch** (optional).
- *Punto-style re-typing* — scaffolded, not active yet (see Roadmap).

## Trigger key

Default is **🌐 / fn**. Configure others (Right ⌘, Right/Left ⌥, Caps Lock) in
Settings.

> If you use 🌐 / fn, set **System Settings → Keyboard → “Press 🌐 key to” → Do
> Nothing** so macOS doesn’t also switch. Mova then fully owns the key.

## Build & run

```bash
# quick dev build
swift build

# build a proper .app bundle (needed for the Accessibility permission)
scripts/bundle.sh --run
```

On first launch macOS will ask for **Accessibility** permission (required for
the low-level event tap). Grant it in **System Settings → Privacy & Security →
Accessibility**, then click **Re-check** in Mova’s Settings.

You can also open `Package.swift` directly in Xcode to run/debug.

## Architecture

| File | Role |
| --- | --- |
| `Input/InputSourceManager.swift` | Carbon TIS wrapper; ordered layout list + forward cycle |
| `Input/EventTapController.swift` | `CGEventTap`; tap-vs-hold detection; auto re-enable |
| `Input/PerAppMemory.swift` | Per-app remembered layout |
| `App/Preferences.swift` | `@Observable` settings persisted to `UserDefaults` |
| `App/SwitchCoordinator.swift` | Wires tap → switch → HUD → indicator + features |
| `UI/SwitchHUD.swift` | Borderless non-activating HUD panel + placement |
| `UI/SettingsView.swift` | Preferences window |
| `App/MovaApp.swift` | `MenuBarExtra` app entry + agent lifecycle |
| `Permissions/AccessibilityGate.swift` | TCC permission gating |

## Roadmap

- **Punto-style re-typing**: detect wrong-layout gibberish and retype the last
  word in the correct layout (needs key-event synthesis + layout char maps).
- **True caret tracking**: place the cursor-following HUD at the *text caret*
  via the Accessibility API (`AXSelectedTextRange` bounds) instead of the mouse
  location.
- **Custom hotkey recorder** for arbitrary combos and per-language bindings.
- **Launch at login**, per-app exclusions, haptics.
