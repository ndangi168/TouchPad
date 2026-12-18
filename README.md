# TouchPad for macOS

**Turn your MacBook trackpad edges into smooth sliders and corners into double-tap shortcuts.**

🌐 **Website**: https://ndangi168.github.io/TouchPad/  
⬇️ **Download DMG**: [**Download TouchPad-macOS.dmg**](https://github.com/ndangi168/TouchPad/releases/latest/download/TouchPad-macOS.dmg)

---

## Download & Install (`.dmg`)

1. **Download [`TouchPad-macOS.dmg`](https://github.com/ndangi168/TouchPad/releases/latest/download/TouchPad-macOS.dmg)** from the [Latest Release](https://github.com/ndangi168/TouchPad/releases/latest).
2. Double-click `TouchPad-macOS.dmg` and drag **TouchPad.app** into your **Applications** folder.
3. Open **TouchPad** from **Applications** *(if macOS shows an unverified developer prompt on first launch, right-click **TouchPad.app → Open**, then click **Open**)*.
4. **Grant Permission Access**:
   - In the TouchPad window, click **Grant Access** in the top banner (or open **System Settings → Privacy & Security → Accessibility** and enable **TouchPad**).
   - If macOS asks for **Automation / Apple Events** permission when using Media or App Switcher controls, click **Allow**.
   - Once permissions are granted, TouchPad automatically activates cursor isolation during edge slides, `0.4 s` typing protection, custom keyboard shortcuts, and all system controls.

---

## Features

### 4 Complete Edge Sliders
Each edge spans the full side (`0% – 100%`) of your trackpad and adjusts smoothly relative to the current system level (never jumping on touchdown):

- **Screen Brightness** — Adjust display brightness with the native MacBook HUD.
- **Keyboard Brightness** — Adjust MacBook keyboard backlight with HUD.
- **Volume** — Adjust system output volume (automatically unmutes when raised above zero).
- **Track Slider** — Move forward and backward through the playing track proportionally to slide speed (or switch to Next/Previous Track mode).
- **App Switcher** — Slide to cycle through open apps in most-recently-used order and release to switch.

### 4 Double-Tap-Only Corners
Corners activate only on a clean double-tap (single taps and drags stay normal clicks):

- **Play / Pause**
- **Mute Audio**
- **Screenshot** (Interactive Selection, Selection to Clipboard, Full Screen, or Screenshot Toolbar)
- **Custom Keyboard Shortcut** (built-in shortcut recorder for any `⌘`, `⇧`, `⌥`, `⌃` combination)
- **Mission Control**, **Show Desktop**, **Lock Screen**, or **Off**

### Settings & Controls
- **Enable / Disable Toggle**: Native macOS switch at the top of the window and in the Menu Bar.
- **Interactive Touchpad Visual**: Click any edge or corner to assign a feature, and see live finger touches in real time.
- **Adjustable Edge & Corner Sizes**: Resize edge strips (`6%–25%`) and corner targets (`10%–28%`) with live preview.
- **Sensitivity**: Fine-tune slider speed (`0.3×–2.5×`) and optionally invert any edge's direction.
- **Force Touch Haptics**: Toggle tactile feedback on/off with **Small**, **Medium**, or **High** intensity.
- **Show / Hide MacBook HUD**: Toggle native MacBook on-screen HUD overlays.
- **Launch at Login & Updates**: Start automatically with macOS and check for new `.dmg` releases from inside the app.

---

## Smart Gesture Rules

| Touchpad Interaction | Behavior |
|---|---|
| Tap or click in an edge or corner | **Normal click** |
| Press and drag in the region | **Normal drag** |
| Land in an edge and move sideways toward the center | **Normal cursor move** |
| Land in the center and move into an edge | **Normal cursor move** |
| Two-finger scroll, even inside a region | **Normal scroll** |
| Palm resting, `⌘` / `⇧` / `⌥` / `⌃` held, or within `0.4 s` of typing | **Ignored** |
| Once a slide begins | **Follows that finger until lift** (even if it drifts out or another finger lands), with zero value jump |
