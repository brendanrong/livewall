# LiveWall

**Website and download: [brendanrong.github.io/livewall](https://brendanrong.github.io/livewall/)**

A tiny native macOS menu-bar app that turns your desktop into a video wallpaper. Plays a local video, a folder of videos (auto-rotating with cross-fade), or any web URL — including YouTube, which auto-converts to a muted, looping, chrome-free embed.

Built for OLED displays. Keeps pixels moving so they don't burn in.

## Install

Easiest: download the latest `LiveWall.dmg` from the [Releases page](../../releases), open it, drag LiveWall.app to Applications, and double-click. The app is signed with a Developer ID and notarised by Apple, so it opens cleanly without Gatekeeper warnings.

Or build from source — see below.

## Use

LiveWall lives in the menu bar (look for the layered-rectangles + play icon, top right). Click it for the dropdown, or open Settings for the full configuration.

- **Source** — pick a single video file, a folder of videos, or a web URL. YouTube links are auto-converted.
- **Rotation** (folder mode) — rotate every N minutes, with optional shuffle and cross-fade between clips.
- **Multi-display** — paint on every connected display, or pick which ones. Each display can have its own source override.
- **Power saving** — pause when on battery, pause when any app is fullscreen.
- **Global hotkey** — toggle the wallpaper on/off from anywhere (default ⌘⌥P, configurable).
- **Generate** — type a prompt (or drop in a start frame) and get a new wallpaper from one of seven current video models: Hailuo 03 (1440p or 4K), Seedance 2.5, Veo 3.1 (up to 4K), Kling 3.0 Turbo, Wan 3.0, FLUX 3 Video, Seedance 2.0 (1080p or 4K). Generations bill to my API account; the cost shown on the button is an estimate.
- **Featured and Library** — curated wallpapers ready to use, plus everything you've generated or dropped into `~/Movies/LiveWall/Library/`. **Rotate Through Library** (menu bar or Library tab) turns the whole Library into a rotating playlist.
- **Hinge fold** — on MacBooks with a lid angle sensor, the whole desktop folds as you close the lid: the picture holds still in space while the glass sweeps through it, frosting and dimming to black. Needs Screen Recording permission; one frame is captured per fold and never saved or sent. Macs without the sensor get a short unfold of the wallpaper on wake instead.

Settings persist across launches. Enable Launch at Login from the General pane if you want LiveWall up on boot.

## Build from source

You need Xcode Command Line Tools:

```
xcode-select --install
```

Then from this folder:

```
./build.sh         # compiles Sources/*.swift into LiveWall.app
./make_dmg.sh      # builds and packages into LiveWall.dmg (drag-to-install layout)
./notarize.sh      # builds, signs, packages, notarises, and staples the DMG
                   # (requires a Developer ID cert + notarytool credentials)
```

`build.sh` falls back to ad-hoc signing if you don't have a Developer ID cert installed, so the build still works for local testing.

## OLED tips

- Use a folder of full-motion videos rather than one looping clip. Static-looking videos (slow drone shots) are nearly as bad as a still image for OLED.
- Set rotation to 30 min or 1 hour. Combined with motion within each clip, that gives you full-frame pixel coverage over time.
- Run your monitor's pixel-refresh cycle weekly. LG/ASUS/Samsung OLEDs all have one. LiveWall complements that, doesn't replace it.
- Pause-on-fullscreen is on by default, which is useful — but don't leave the wallpaper paused for long stretches when you're at the desk.

## How it works

LiveWall plays a video behind your desktop icons. Click anything on your desktop or in the menu bar and it all works normally. The video just loops quietly in the background.

If you have more than one display, each gets its own wallpaper. Only the main display plays audio so you're not hearing the same track twice.

Built entirely on standard macOS frameworks. No system extensions, no admin password, no third-party libraries, no tracking.

## Files

```
LiveWall/
├── Sources/
│   ├── main.swift                   entry point
│   ├── AppDelegate.swift            app lifecycle + screen-change handling
│   ├── WallpaperController.swift    sources, rotation, multi-display coord
│   ├── WallpaperWindow.swift        the desktop-level NSWindow
│   ├── VideoWallpaperView.swift     AVQueuePlayer + cross-fade
│   ├── Preferences.swift            UserDefaults wrapper
│   ├── StatusMenu.swift             menu bar dropdown
│   ├── PreferencesWindow.swift      the settings UI (all panes)
│   ├── SidebarItemButton.swift      sidebar nav item
│   ├── LeonardoService.swift        Generate: model list + v2 generations API
│   ├── ImageUploadService.swift     Generate: start/end frame uploads
│   ├── PromptInputView.swift        Generate: prompt box with image drops
│   ├── FeaturedService.swift        Featured tab manifest + downloads
│   ├── LibraryService.swift         Library tab (scans ~/Movies/LiveWall/Library)
│   ├── LidAngleMonitor.swift        Hinge: IOKit lid angle sensor reader
│   ├── LidFoldOverlay.swift         Hinge: capture, freeze, show/hide, release
│   ├── FoldRenderer.swift           Hinge: Metal fold shader (compiled at runtime)
│   ├── HotkeyManager.swift          Carbon RegisterEventHotKey wrapper
│   ├── HotkeyRecorderButton.swift   hotkey capture UI
│   ├── DropTargetView.swift         drag-and-drop file targets
│   ├── BatteryMonitor.swift         IOKit power-source observer
│   ├── FullscreenMonitor.swift      detects fullscreen apps to pause playback
│   ├── VideoThumbnail.swift         first-frame extraction for previews
│   └── Info.plist                   bundle metadata (LSUIElement only)
├── Resources/                       app icon assets
├── docs/                            landing page (GitHub Pages)
├── build.sh                         compile to LiveWall.app
├── make_dmg.sh                      package into LiveWall.dmg
└── notarize.sh                      build → sign → notarise → staple
```

## Privacy

I don't run any tracking, telemetry, or analytics myself. The only network calls LiveWall makes are:

- The WebKit web wallpaper feature, which only loads URLs you give it.
- The Generate tab, which calls hosted video and image generation APIs. The request includes your prompt, any image you attach, and the chosen model / duration / resolution. It also includes a random ID made once per install, which the provider requires so it can tell one user's requests from another's. The ID isn't derived from you or your Mac. As with any HTTP request, the provider's server logs your IP address. Generations bill to my own API account — I can see usage from my dashboard but don't track or share who's using the app.
- Check for Updates in the About pane, which hits `api.github.com` to ask whether a newer LiveWall release exists.

Your file picks and preferences live in `~/Library/Preferences/com.brendan.livewall.plist`. Generated and locally-dropped wallpapers live in `~/Movies/LiveWall/Library/`.

## Caveats

- macOS 13 (Ventura) or later.
- Desktop icons sit on top of the wallpaper, like normal. If you want them hidden: `defaults write com.apple.finder CreateDesktop -bool false && killall Finder` (reverse with `true`).
- YouTube embeds depend on YouTube allowing the embed for that video. Some videos disable embedding and will show an error in the web view.

## License

MIT. Tweak away.

---

Built by [Brendan](https://ko-fi.com/livewall). If LiveWall is useful to you, please consider [supporting the project ❤️](https://ko-fi.com/livewall).
