<p align="center">
  <img src="assets/logo.svg" alt="EKOLOCO logo" width="120" height="120" />
</p>

<h1 align="center">EKOLOCO</h1>

<p align="center">
  <strong>Lightweight native macOS audiophile music player</strong><br/>
  Unifying Local Files, Navidrome, and YouTube Music on the Rust <strong>EKO</strong> bit-perfect audio engine.
</p>

<p align="center">
  <code>v0.1.0</code> · <code>macOS 13.0+</code> · <code>SwiftUI + Rust</code> · <code>0 external SwiftPM deps</code> · <code>15 MB app / 5.9 MB DMG</code>
</p>

<p align="center">
  <a href="#install-from-dmg"><strong>⬇ Download v0.1.0 (.dmg)</strong></a>
  &nbsp;·&nbsp;
  <a href="#features">Features</a>
  &nbsp;·&nbsp;
  <a href="#screenshots">Screenshots</a>
  &nbsp;·&nbsp;
  <a href="#build-from-source">Build from Source</a>
  &nbsp;·&nbsp;
  <a href="#credits">Credits</a>
</p>

## Why EKOLOCO?

EKOLOCO is built in **pure native SwiftUI & AppKit** linked to a thin Rust FFI bridge around `eko-core` — **zero external SwiftPM dependencies**, a **15 MB app bundle**, and a **5.9 MB compressed DMG**. No Electron, no Chromium, no bloat.

## Features

| Feature | Details |
| :--- | :--- |
| **Unified Library** | Browse Local Files, Navidrome (Subsonic API), and YouTube Music (`WEB_REMIX`) in one place with relevance-ranked search across Artists, Albums, and Tracks. |
| **Bit-Perfect Signal Path** | Real-time Signal Path badge and popover powered directly by `eko-core::signal_path::derive` via FFI, flagging resampling, EQ, ReplayGain, volume attenuation, and lossy streams. |
| **Synced Lyrics** | Word-by-word syllable-weighted timing, duet alignment, animated instrumental dots, Hebrew/RTL bidi support, click-to-seek, local `.lrc` sidecars, auto-pruned SHA-1 cache, and optional LRCLIB lookup. |
| **Offline Downloads** | Download songs and albums from both YouTube Music and Navidrome with sidecar artwork and **separate quality settings** per source. Downloaded tracks play seamlessly offline. |
| **Artist Pages & Song Info** | Artist biographies and similar artists via Navidrome `getArtistInfo2` with automatic YouTube Music Innertube fallback. Right-click **Song Info** shows source, codec, quality, duration, offline status, and file path. |
| **Queue & Persistence** | Drag-to-reorder queue, mixed-source playlists, Favorites tab with one-click heart buttons, and exact song + playback position restore across restarts. |
| **Audio & Visuals** | 10-band graphic EQ with Flat (bit-perfect) reset and a real-time 32-band FFT spectrum visualizer. |
| **Languages & Themes** | English and Hebrew (`עברית`) with full RTL layout, customizable sidebar, and multiple accent themes (`Apple Music`, `Eco`, `Violet`, `Catppuccin`). |

## Screenshots

Drop your macOS screenshots into `assets/screenshots/` and uncomment the block below to display them right on the repo page:

<!--
<p align="center">
  <img src="assets/screenshots/now-playing.png" alt="Now Playing with synced lyrics" width="820" />
</p>
<p align="center">
  <img src="assets/screenshots/artist-page.png" alt="Artist detail view" width="405" />
  &nbsp;
  <img src="assets/screenshots/library.png" alt="Unified library and search" width="405" />
</p>
-->

## Architecture

```mermaid
flowchart LR
    A["SwiftUI / AppKit UI"] --> B["AppState & Unified Queue"]
    B --> C["Local Files"]
    B --> D["Navidrome (Subsonic API)"]
    B --> E["YouTube Music (Innertube + Local Range Proxy)"]
    B --> F["eko-ffi (Rust C-FFI)"]
    F --> G["eko-core Bit-Perfect Engine"]
    G --> H["CoreAudio Output"]
```

## Install from DMG

1. Open the **Releases** tab on the right side of this GitHub repository and download **`EKOLOCO-0.1.0.dmg`** (5.9 MB).
2. Open the DMG and drag **EKOLOCO** into **Applications**.
3. Because the `v0.1.0` build is ad-hoc signed, right-click **EKOLOCO** on first launch and choose **Open** (or allow it under **System Settings → Privacy & Security**).

## Build from Source

### Requirements
- macOS 13.0 or later
- Swift 5.9+ (Xcode Command Line Tools)
- Rust / `cargo` (only needed to rebuild `libeko_ffi.a`)
- The `eko-main` repository at `../eko-main` relative to `EKOLOCO`

```bash
cd EKOLOCO

# 1. Build the Rust FFI static library
bash scripts/build-eko-ffi.sh

# 2. Run in debug mode
swift run EKOLOCO

# 3. Package release EKOLOCO.app & EKOLOCO-0.1.0.dmg
bash scripts/package-dmg.sh 0.1.0
```

## Credits

EKOLOCO stands on the shoulders of two awesome projects:

- **EKO Project (`ekologic` / `eko-main`)** — Provides the Rust bit-perfect audio engine (`eko-core`), Signal Path derivation, local library scanning/tagging, Navidrome Subsonic API conventions, and the YouTube Music Innertube playback and CDN fallback architecture.
- **Apollo Cuttlefish (`apolo-cutefish`)** — Inspired the UX ergonomics, local `127.0.0.1` HTTP Range audio proxy design, syllable-weighted word-timing lyrics engine, atomic SHA-1 lyrics cache, and overall player polish.
