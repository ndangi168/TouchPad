# TouchPad for macOS

**Turn your MacBook trackpad edges into smooth sliders and corners into double-tap shortcuts.**

TouchPad is a native macOS utility built exclusively with Apple frameworks (**SwiftUI**, **AppKit**, **CoreAudio**, **Carbon**, **MultitouchSupport**, **DisplayServices**, and **OSD**) with an interactive live trackpad visualizer, Force Touch haptic feedback, and authentic MacBook on-screen HUDs.

🌐 **Website**: https://ndangi168.github.io/TouchPad/  
⬇️ **Download Latest Release**: [TouchPad-macOS.zip](https://github.com/ndangi168/TouchPad/releases/latest/download/TouchPad-macOS.zip) · [TouchPad-macOS.dmg](https://github.com/ndangi168/TouchPad/releases/latest/download/TouchPad-macOS.dmg)

---

## Features

### 4 Complete Edge Sliders
Each edge spans the full side (`0% – 100%`) of your trackpad and adjusts smoothly relative to your current system level (never jumping on touchdown):

- **Screen Brightness** — Display brightness with the native MacBook HUD
- **Keyboard Brightness** — MacBook backlit keyboard brightness with HUD
- **System Volume** — CoreAudio main volume slider (automatically unmutes when raised above 0)
- **Track Slider** — Scrub forward/backward through the playing track proportionally to slide speed (or switch to Next/Previous Track mode)
- **App Switcher** — Cycle through open apps in most-recently-used order with a translucent switcher bar and activate on finger lift

### 4 Double-Tap-Only Corners
Corners trigger strictly on a clean double-tap (single taps and drags stay normal clicks):

- **Play / Pause**
- **Mute Audio**
- **Screenshot** (Selection, Selection to Clipboard, Full Screen, or Screenshot Toolbar)
- **Custom Keyboard Shortcut** (built-in key combo recorder for any `⌘`, `⇧`, `⌥`, `⌃` shortcut)
- **Mission Control**, **Show Desktop**, **Lock Screen**, or **Off**

### Customization & Native Controls
- **Interactive Touchpad Visual**: Click any edge or corner on the live trackpad diagram to assign its feature, and see real-time finger contact points on the surface.
- **Top Enable / Disable Switch**: Large native Apple toggle switch to turn TouchPad shortcuts on or off at any time, plus a Menu Bar quick toggle.
- **Adjustable Sizes & Sensitivity**: Live sliders for **Edge Size** (`6%–25%`), **Corner Size** (`10%–28%`), and **Sensitivity** (`0.3×–2.5×`), plus per-edge direction inversion.
- **Force Touch Haptics**: Toggleable tactile feedback with **Small**, **Medium**, and **High** intensity via `MTActuator`.
- **Show / Hide MacBook HUD**: Toggle native macOS `OSDManager` chiclets and translucent `.hudWindow` overlays.
- **Launch at Login & Built-in Updates**: Native `SMAppService` login item and **Check for Updates** via GitHub Releases.

---

## Smart Gesture Rules

TouchPad isolates edge sliders and corner double-taps so normal trackpad usage is never disrupted:

| Interaction | Behavior |
|---|---|
| Tap or click in an edge or corner | **Normal click** |
| Press and drag in the region | **Normal drag** |
| Land in an edge and move sideways toward the center | **Normal cursor move** |
| Land in the center and move into an edge | **Normal cursor move** |
| Two-finger scroll, even inside a region | **Normal scroll** |
| Palm resting, `⌘` / `⇧` / `⌥` / `⌃` held, or within `0.4 s` of typing | **Ignored** |
| Once a slide begins | **Follows that finger until lift** (even if it drifts out of the edge or another finger lands), adjusting relative to the current level with zero jump |

---

## Installation (macOS 14+)

1. Download the latest [`TouchPad-macOS.zip`](https://github.com/ndangi168/TouchPad/releases/latest/download/TouchPad-macOS.zip) or [`TouchPad-macOS.dmg`](https://github.com/ndangi168/TouchPad/releases/latest/download/TouchPad-macOS.dmg).
2. Move **TouchPad.app** into `/Applications`.
3. On first launch, if macOS Gatekeeper warns about an ad-hoc signed open-source app, right-click **TouchPad.app → Open**.
4. Click **Grant Access** in TouchPad to enable **Accessibility** in **System Settings → Privacy & Security → Accessibility** (used to pause cursor movement during active edge slides and enforce the typing cooldown).

---

## Building From Source

Requirements: macOS 14+, Xcode 16+.

```bash
# Run unit tests
xcodebuild -project TouchPad.xcodeproj -scheme TouchPad -configuration Debug -destination "platform=macOS,arch=arm64" test

# Build & package universal Release (.app, .zip, .dmg)
./scripts/package_release.sh
```

---

## Releasing Updates

To publish a new version (for example `1.0.1`), update [`VERSION`](VERSION) and [`CHANGELOG.md`](CHANGELOG.md), then push a `v*` tag:

```bash
echo "1.0.1" > VERSION
git add VERSION CHANGELOG.md
git commit -m "Release v1.0.1"
git tag v1.0.1
git push origin main --tags
```

GitHub Actions ([`release.yml`](.github/workflows/release.yml)) automatically runs tests, builds the universal binary, and attaches `TouchPad-macOS.zip`, `TouchPad-macOS.dmg`, and checksums to the new GitHub Release.
