# TouchPad for macOS

Turn your MacBook Force Touch trackpad edges into smooth sliders and corners into double-tap shortcuts—built purely with native Apple frameworks (**SwiftUI**, **AppKit**, **CoreAudio**, **Carbon**, **MultitouchSupport**, **DisplayServices**, and **OSD**).

## Features

- **Four Complete Edge Sliders**: Screen Brightness, Keyboard Brightness, System Volume, Proportional Track Slider (Scrub Timeline or Next/Prev Track), and MRU App Switcher.
- **Four Double-Tap-Only Corners**: Play/Pause, Mute Audio, Screenshot (Selection, Clipboard, Full Screen, Toolbar), Custom Keyboard Shortcut Recorder, Mission Control, Show Desktop, and Lock Screen.
- **Force Touch Haptics**: Toggleable haptic feedback with **Small**, **Medium**, and **High** intensities.
- **Native MacBook HUD**: Show or hide the native MacBook on-screen HUD (`OSDManager` + translucent `.hudWindow` panels for App Switcher and Track Scrubbing).
- **Smart Gesture Isolation**:
  - Tap/click or press-and-drag in any region behaves normally.
  - Landing in an edge and moving sideways, or landing in the center and moving into an edge, moves the cursor normally.
  - Two-finger scrolling works anywhere.
  - Palms, modifier keys (`⌘`, `⇧`, `⌥`, `⌃`), and touches within `0.4 s` of typing are ignored.
  - Once a slide begins, it follows that finger until lift—even if it drifts out or another finger lands—with zero value jump.

---

## Deploying to GitHub & Enabling the Website

### 1. Create a GitHub Repository & Push

```bash
git init
git add .
git commit -m "Initial TouchPad v1.0.0 release"
git branch -M main
git remote add origin git@github.com:ndangi168/TouchPad.git
git push -u origin main --tags
```

*(Optional)* Set your GitHub repository in [`docs/config.js`](docs/config.js) and [`TouchPad/Resources/Info.plist`](TouchPad/Resources/Info.plist) (`TouchPadGitHubRepo`). Note: GitHub Pages auto-detects `<username>.github.io/<repo>` automatically, and GitHub Actions automatically stamps `TouchPadGitHubRepo` during release builds.

### 2. Enable the Website (GitHub Pages)

1. Go to your repository on GitHub → **Settings → Pages**.
2. Under **Build and deployment → Source**, choose **GitHub Actions** (the included [`.github/workflows/pages.yml`](.github/workflows/pages.yml) deploys `docs/` automatically).
3. Your site will be live at `https://ndangi168.github.io/TouchPad/`.

---

## Publishing New Versions & Updates

TouchPad uses the [`VERSION`](VERSION) file, [`CHANGELOG.md`](CHANGELOG.md), and Git tags (`v*`) to publish downloadable `.zip` and `.dmg` builds via [`.github/workflows/release.yml`](.github/workflows/release.yml).

To release a new version (e.g., `1.0.1`):

```bash
echo "1.0.1" > VERSION
# Update CHANGELOG.md with what's new, then:
git add VERSION CHANGELOG.md
git commit -m "Release v1.0.1"
git tag v1.0.1
git push origin main --tags
```

GitHub Actions will automatically:
1. Run `TouchPadTests`.
2. Build a universal (`arm64` + `x86_64`) `TouchPad.app` with version `1.0.1`.
3. Create a GitHub Release `v1.0.1` with `TouchPad-macOS.zip`, `TouchPad-macOS.dmg`, `TouchPad-v1.0.1-macOS.zip`, `TouchPad-v1.0.1-macOS.dmg`, and `SHA256SUMS.txt`.
4. Your website's **Download Latest** button and **Versions & Updates** section—plus the in-app **Check for Updates** button—update automatically.

### Local Release Build

```bash
./scripts/package_release.sh
```
