# 🎬 mpv Configuration Guide

A high-performance mpv setup featuring **mpv YouTube Layout**, high-quality rendering, and a curated set of Lua scripts.

## 🚀 Highlights

- **Core Engine:** Uses `vo=gpu-next` and `gpu-hq` for superior visual fidelity.
- **Controls:** [mpv YouTube Layout](https://github.com/Camren584/mpv-youtube-layout) provides YouTube-style controls, a slide-up playlist, a speed slider, and settings panels.
- **Seek Previews:** Built into the controller, with local seekbar thumbnails and playlist covers. Thumbfast is no longer used.
- **Miniplayer:** Provided by `kwin-pip.lua` on KDE Plasma Wayland.
- **Hardware Decoding:** Optimized with `hwdec=auto-copy-safe`.
- **Audio:** Dynamic normalization (`dynaudnorm`) is the default mode of the controller's Audio normalization group.
- **Script Shortcuts Preserved:** The controller runs with `shortcuts=no`, so existing keyboard bindings and script hotkeys remain active.

---

## 📸 Showcase

| Main controls & captions | Audio normalization modes |
| :---: | :---: |
| ![Main control bar, timeline, and YouTube-style captions during anime playback](screenshots/01-main-controls.webp) | ![Audio normalization submenu showing Loudness, Dynamic, Stable volume, Vocal boost, and Off modes with hints](screenshots/02-audio-normalization.webp) |
| **More options** — Copy transcript, screenshot, debugging, shortcuts, stats | **Playback speed panel** with slider, presets, ± controls, and active-speed indicator |
| ![More options context menu with Copy transcript and other actions](screenshots/03-more-options.webp) | ![Playback speed panel with 1.25x speed active and preset buttons](screenshots/04-speed-panel.webp) |

Screenshots use the actual controller and configuration during playback of *Sousou no Frieren*.

---

## ⌨️ Essential Keybindings

### **Playback & Navigation**

| Key | Action |
| :--- | :--- |
| `SPACE` | Toggle Pause |
| `f` | Toggle Fullscreen |
| `m` | Mute/Unmute |
| `UP` / `DOWN` | Adjust Volume |
| `[` / `]` | Adjust Speed (±0.25, with toast) |
| `Ctrl + [` / `Ctrl + ]` | Fine Speed Adjust (±0.05) |
| `{` / `}` | Reset Speed to 1.0 |
| `q` | Quit and Save Position |
| `Shift+q` | Quit without Saving Position |

### **Seeking**

| Key | Interval |
| :--- | :--- |
| `LEFT` / `RIGHT` | 5 Seconds |
| `Ctrl + LEFT/RIGHT` | 10 Seconds |
| `Shift + UP/DOWN` | 30 Seconds |
| `Ctrl + UP/DOWN` | Subtitle Seek (Prev/Next Sub) |

Seeking shows a YouTube-style overlay with double chevrons and the amount moved (`5 seconds`, `10 seconds`, `30 seconds`), fades out after release, and accumulates repeated presses in the same direction. A small red pill on the timeline marks the seek position.

### **UI & Scripts**

| Key | Script / Feature |
| :--- | :--- |
| `v` | **YouTube Layout:** Open/close More videos playlist |
| `G` | **YouTube Layout:** Open playback settings |
| `H` | **YouTube Layout:** Open chapters panel |
| `x` | **YouTube Layout:** Reveal controls |
| `Shift+i` | **YouTube Layout:** Stats for nerds (full video, stream, codec, cache, and playback info) |
| `i` | **KWin PiP:** Toggle floating miniplayer (KDE Wayland) |
| `Ctrl+p` | **KWin PiP:** Dedicated toggle (`kwin_pip/toggle`) |
| `Ctrl+t` | **KWin PiP / Always on Top:** Toggle pinned miniplayer |
| `Shift+ENTER` | **Playlist Manager:** Visual playlist with sort/remove/save |
| `ENTER` | **Playlist Manager:** Open visual playlist |
| `F` / `Ctrl+f` | **Quality Menu:** Change video quality (YouTube, etc.) |
| `Alt+f` | **Quality Menu:** Change audio quality |
| `F11` | **Skip Silence:** Toggle auto-skip silent parts |
| `t` | **Seek To:** Input absolute timestamp |
| `F5` / `Ctrl+r` | **Reload:** Reload stuck streams |
| `PGUP` / `PGDWN` | **Better Chapters:** Next/Prev chapter |

The main control bar also has a **Miniplayer** button on the right side; it toggles KWin PiP and shows a red indicator while active. The **speed button** beside it displays the current speed (`1×`, `1.25×`, etc.) and opens the dedicated speed panel with its slider, ± buttons, and presets. `[`/`]` show a `Playback speed` toast; a red underline marks non-1× speeds. **In this video** and **Save screenshot** buttons live on the main control bar, while **Copy transcript** is available from **More options** (right-click or the `MENU` key).

### **Video & Audio Filters**

| Key | Action |
| :--- | :--- |
| `b` | Toggle Debanding |
| `B` | Cycle Deband Strength (Light/Med/Heavy) |
| `F2` | Cycle Audio Normalization (Loudness / Dynamic / Stable volume / Vocal boost / Off) |
| `Ctrl+Alt+r` | Rotate Video (90/180/270/0) |

---

## 🛠 Active Scripts

1. **mpv YouTube Layout** (`scripts/mpv-youtube-layout.lua`) — Primary on-screen controller. Provides YouTube-style controls, built-in seek previews, playlist covers, speed and volume sliders, chapters, settings, stats, and the More videos panel. Pinned to commit `4348133`.
2. **Playlist Manager** — Sorts, shuffles, removes, and saves playlists.
3. **Quality Menu** — On-the-fly yt-dlp format switching for web streams. The controller's own Quality menu only switches tracks already loaded by mpv.
4. **Skip Silence** — Fast-forwards through silence.
5. **Better Chapters** — Chapter navigation across files.
6. **Reload** — Reloads streams that stop buffering.
7. **Night Color** — Disables KDE Night Light during video playback and restores it on pause/stop; status messages use the controller's YouTube-style toast.
8. **Audio Visualizer** — Visualizes audio for music files.
9. **Autoload** — Automatically adds neighboring files to the playlist; they appear in the controller's More videos panel.
10. **Seek To** — Jump to an absolute timestamp with `t`.
11. **KWin PiP (`kwin-pip`)** — Picture-in-picture / always-on-top on KDE Plasma 6 Wayland. It watches mpv's `ontop` property (`Ctrl+t`, `Ctrl+p`, the `i` key, or the main control bar's Miniplayer button) and asks KWin to keep the window above others, show it on all desktops, hide it from the taskbar and Alt+Tab list, and shrink it into a screen corner at the video's aspect ratio. Status toasts use the YouTube-style controller overlay. Config: `script-opts/kwin-pip.conf`.

### Retired Scripts

**ModernZ** and **Thumbfast** were replaced by the controller and its built-in seek previews. Their scripts and configs were moved to `~/.config/mpv-backups/20261228-093008/` and are no longer loaded.

---

## ⚙️ Controller Configuration

`script-opts/mpv-youtube-layout.conf`:

```ini
shortcuts=no
font=Manrope
thumbnails=yes
preloadThumbnails=yes
thumbnailSize=360
```

- `shortcuts=no`: keeps `input.conf` and script keyboard bindings in charge. Mouse controls on the video and timeline remain active.
- `thumbnails=yes`: enables the built-in local seekbar previews and playlist covers.
- `preloadThumbnails=yes`: preloads thumbnails around the timeline and in the playlist.
- `thumbnailSize=360`: thumbnail cache width in pixels.
- The controller uses **KWin PiP** exclusively; its legacy built-in PiP code and floating PiP button were removed. The main control bar's Miniplayer button toggles KWin PiP.
- Preview decoding is local-only; remote URL previews were removed from the controller.

### Playback Settings Panel (`G`)

The controller's settings menu includes YouTube-style toggles and cycles:

- **Skip silence** — toggles the bundled Skip Silence script and reflects its enabled state.
- **Audio normalization** — opens a dropdown submenu like **Audio track** with checkmarked mode choices and a short best-for caption under each mode; see **Audio Normalization Modes** below. The current mode is shown on the row, and `F2` cycles through all modes.
- **Volume boost** — unlocks the volume slider up to 200%.
- **Audio track**, **Subtitles/CC**, and **Quality** — open their own selection submenus with the current choice shown on the right.
- Audio normalization only replaces known normalization filters, so the Skip Silence detection filter is preserved when changing modes.
- Miniplayer, Sleep timer, and Playback speed are intentionally not in this menu; PiP lives on the main Miniplayer button and `i`/`Ctrl+p`, while speed has its own button and panel.
- **Stats for nerds** is available with `Shift+i` (and from the More options menu). The redundant top-right button was removed.

### 🎚 Audio Normalization Modes

Audio normalization is managed as one group in the controller. Only one mode is active at a time, switching modes never stacks filters, and the selected mode is reapplied when the next file loads. Choose a mode from **G → Audio normalization**, or press `F2` to cycle through them.

| Mode | FFmpeg filter | How it works | Best for |
| :--- | :--- | :--- | :--- |
| **Loudness** | `loudnorm=I=-16:TP=-3:LRA=4` | Uses EBU R128 loudness measurement to target **−16 LUFS**, caps true peaks at **−3 dBTP**, and reduces loudness variation toward a **4 LU** range. | Mixed sources and dialogue where consistent perceived loudness matters. |
| **Dynamic** (default) | `dynaudnorm=f=75:g=25:p=0.55` | Dynamically adjusts gain using short **75 ms** frames and a **25-frame** smoothing window. Peak target is **0.55** (~−5.2 dBFS), leaving extra headroom; overall output is more conservative. | General playback with uneven volume; the balanced default. |
| **Stable volume** | `dynaudnorm=f=150:g=9` | Uses longer **150 ms** frames and **9-frame** smoothing with the default peak target **0.95** (~−0.45 dBFS). Keeps output closer to full scale and sounds louder and steadier, but can lift background noise. | Quiet dialogue or wildly varying volume where consistent loudness is more important than headroom. |
| **Vocal boost** | `highpass=f=80,equalizer=f=250:t=q:w=1:g=-2,equalizer=f=2500:t=q:w=1.2:g=4,equalizer=f=4500:t=q:w=1.5:g=2,dynaudnorm=f=150:g=9:p=0.8` | Cuts rumble below **80 Hz**, lowers low-mid mud at **250 Hz** by **2 dB**, boosts speech presence at **2.5 kHz** by **4 dB** and **4.5 kHz** by **2 dB**, then normalizes with peak target **0.8** (~−1.9 dBFS). | Speech, lectures, and dialogue that needs clearer vocals. |
| **Off** | none | Bypasses all normalization filters and preserves the source's original dynamics and loudness relationships. | Music, already well-mastered content, or untouched audio. |

Notes:

- **Loudness** is loudness-based (LUFS), while **Dynamic**, **Stable volume**, and **Vocal boost** use peak-based dynamic normalization (`dynaudnorm`).
- **Dynamic** and **Stable volume** differ mainly in frame size, smoothing window, and peak target; **Stable volume** is louder and more aggressive.
- **Vocal boost** adds EQ around the dynamic normalizer to emphasize speech intelligibility.
- Normalization changes only the audio gain/filter chain; mpv's regular volume control still applies.

### Speed Panel and Smooth Controls

- The right-side speed button opens the standalone **Playback speed** panel; Back/Enter closes it. It is detached from the settings submenus and closes via `menu(nil)`.
- Menu pages slide/fade over `0.17s` (settings ↔ submenus), switches animate smoothly, loading dots pulse, and menu/panel scrollbars use eased motion.
- The chapters/timeline/transcript side panel scrolls with fractional rows clipped to the content area, so wheel and scrollbar scrolling glide instead of stepping.
- The speed button text is scaled to match the toolbar icon weight (shrinking only for long values such as `1.25×`).

## 💬 Subtitle Style

Subtitles use a YouTube-style caption look configured in `mpv.conf`:

- **Font:** `Noto Sans Medium`, 36 px at 720p, scaling with window height.
- **Color:** white text in a 75% opaque black box (`#BF000000`), with 5 px padding and no outline.
- **Placement:** centered at the bottom with 36 px bottom margin and 80 px side margins; long lines wrap into balanced lines.
- **Controls:** the controller smoothly lifts captions above the timeline while its controls are visible (gliding back down when they hide).
- **ASS subtitles:** `sub-ass-override=force` normalizes styled ASS subtitles to the same look. If you watch heavily typeset ASS/anime and want its original positioning and effects, change it to `scale`.

### Notes

- Seek previews use a background `mpv` process and temporarily cache images under `/tmp`. They are cleared when mpv exits.
- Audio normalization is managed as a single group with modes: **Loudness**, **Dynamic** (default), **Stable volume**, **Vocal boost**, and **Off**. Vocal boost uses `highpass`, presence `equalizer` bands, and `dynaudnorm`. The selected mode is reapplied when the next file loads, and changing modes never stacks filters.
- The controller uses its own red seekbar styling by default. To restore the previous amber accent, add `seekbarFgColor=429CE3` to the controller config.
- `border=no` keeps the edge-to-edge YouTube-style window with the controller's custom top-right window buttons. Resize with the controller's bottom-right grip or the right/bottom/SE edge resize zones, **Meta + right-drag** over the video, or set `border=yes` to get the native KDE titlebar and resize borders.

---

## 📁 Directory Structure

- `mpv.conf`: Main rendering, playback, and script-engine settings.
- `input.conf`: All custom keybindings listed above.
- `scripts/`: Lua scripts for extended functionality.
- `script-opts/`: Per-script configuration files.
- `fonts/`: Font assets.
- `screenshots/`: README showcase images.

Backups of the previous setup are stored outside the active config in `~/.config/mpv-backups/`.

---

## Credits

- **mpv YouTube Layout** by [Camren584](https://github.com/Camren584/mpv-youtube-layout) — YouTube-style controller with built-in seek previews and playlist covers. This setup uses commit `4348133`; newer versions are available on the [releases page](https://github.com/Camren584/mpv-youtube-layout/releases/latest).
- **mpv-osc-tethys** by [Zren](https://github.com/Zren/mpv-osc-tethys) — the upstream project that mpv YouTube Layout is forked from.
- **ModernZ** by [Samillion](https://github.com/Samillion/ModernZ) — previous OSC, retained in the backup.
- **Thumbfast** by [po5](https://github.com/po5/thumbfast) — previous seek-thumbnail script, replaced by the controller's built-in previews.
- Thanks to the authors of Playlist Manager, Quality Menu, Skip Silence, Better Chapters, Reload, Seek To, Autoload, Night Color, Audio Visualizer, and KWin PiP, plus the [mpv](https://mpv.io) project.
