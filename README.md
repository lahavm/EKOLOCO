# EKOLOCO

**EKOLOCO** is a native macOS SwiftUI / AppKit audiophile music player that brings together **Local Files**, **Navidrome** (Subsonic API), and **YouTube Music** (Innertube `WEB_REMIX`) on top of the Rust **EKO** bit-perfect audio engine (`eko-core` via `eko-ffi`).

## Features

- **Unified Library & Search**: Browse and search across Local Files, Navidrome, and YouTube Music from one interface. Global search surfaces **Artists**, **Albums**, and **Tracks** ordered **Local Files → Navidrome → YouTube Music**, ranked by relevance.
- **Bit-Perfect Signal Path**: Real-time Signal Path seal and diagnostic popover powered directly by `eko-core::signal_path::derive` over FFI, flagging resampling, EQ, ReplayGain, volume attenuation, and lossy sources.
- **Synced Word-by-Word Lyrics**: Syllable-weighted word timing, duet alignment, animated instrumental dots, Hebrew/RTL bidi support, click-to-seek, local `.lrc` sidecars, atomic SHA-1 cache (auto-pruned at 500 entries), and optional LRCLIB lookup.
- **Offline Downloads**: Download songs and albums from both **YouTube Music** (`~/Music/EKOLOCO/YouTube Downloads`) and **Navidrome** (`~/Music/EKOLOCO/Navidrome Downloads`) with sidecar artwork and **separate quality settings** for each source. Downloaded tracks play automatically even when offline.
- **Rich Queue & Persistence**: Drag-to-reorder queue, mixed-source playlists, Favorites tab with one-click heart buttons, and exact song/position persistence across restarts.
- **Artist Pages & Song Info**: Artist biographies and similar artists via Navidrome `getArtistInfo2` with automatic YouTube Music Innertube fallback, plus a right-click **Song Info** inspector showing source, codec/file type, quality, duration, offline status, and file path.
- **10-Band EQ & Visualizer**: Built-in graphic EQ with Flat (bit-perfect) reset and a real-time 32-band FFT spectrum visualizer.
- **Bilingual UI & Themes**: English and Hebrew (`עברית`) with full RTL layout support, customizable sidebar, and multiple accent themes (`Apple Music`, `Eco`, `Violet`, `Catppuccin`).

## Requirements

- macOS 13.0 or later
- Swift 5.9+ (Xcode Command Line Tools)
- Rust / `cargo` (only needed if rebuilding `libeko_ffi.a`)
- The `eko-main` repository located at `../eko-main` (relative to `EKOLOCO`)

## Build & Run

```bash
cd EKOLOCO

# 1. Build the Rust FFI static library (first time or after eko-core changes)
bash scripts/build-eko-ffi.sh

# 2. Build and run in debug mode
swift run EKOLOCO
```

## Package `.app` & `.dmg`

To compile a release build, generate the monochrome `AppIcon.icns`, assemble `dist/EKOLOCO.app` (ad-hoc signed), and create a drag-to-Applications installer image at `dist/EKOLOCO-0.1.0.dmg`:

```bash
cd EKOLOCO
chmod +x scripts/package-dmg.sh
bash scripts/package-dmg.sh 0.1.0
```

## Credits & Acknowledgments

EKOLOCO stands on the shoulders of two awesome projects:

- **EKO Project (`ekologic` / `eko-main`)** — Provides the Rust bit-perfect audio engine (`eko-core`), Signal Path derivation, local scanning/tagging, Navidrome Subsonic API conventions, and the YouTube Music Innertube playback/CDN fallback architecture (`innertube.rs` / `stream.rs`).
- **Apollo Cuttlefish (`apolo-cutefish`)** — Inspired the UX ergonomics, local `127.0.0.1` HTTP Range audio proxy design, syllable-weighted word-timing lyrics engine, atomic SHA-1 lyrics cache, and overall player polish.
