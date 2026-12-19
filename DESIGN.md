# GH5 Tether — Design

A minimal Mac app for tethered shooting with the Panasonic LUMIX GH5 (other LUMIX cameras are untested).
It does one thing: show a sharp, smooth live view, take photos, and let you glance back at them.

## Principles

1. **The picture is the interface.** Live view fills everything between the control column and the film strip. Nothing sits on top of it but the camera's own picture and what you turn on.
2. **Quiet chrome.** Simple, minimal, dark, modern — close in spirit to the Claude app: warm near-black surfaces, soft off-white type, one yellow accent (the iOS Camera app's) used sparingly.
3. **Neutral where color matters.** The image area is pure neutral black so it never tints your judgment of color. Warm tones live only in the chrome around it.
4. **Made for a laptop.** A laptop screen is wider than a 4:3 camera picture, so the controls and the film strip take the spare width at the sides instead of covering the bottom of the picture. The shutter keeps the iOS Camera look: a big white button, at the bottom of the control column.
5. **Nothing to set up.** Plug in the camera and it connects. No mounting, no panels, no settings to redo on each launch.
6. **No generic "AI-made" UI.** Avoid the visual habits that make an interface look auto-generated:
   - No status dots, badge dots or colored indicator pips.
   - No borders or outline rings as decoration; separate things with space, opacity and scale instead.
   - No status readouts that the picture already makes obvious (frame rate, "connected"). If live view is moving, it's connected.
   - No pills and chips for their own sake; text sits directly on the image or chrome when it's needed at all.
   - Every element has to earn its place. When in doubt, leave it out.

## Layout

```
┌──────────────┬────────────────────────────────────┬───────┐
│ ● ● ●        │                                    │▓▓▓▓▓▓▓│
│ f/2.8    (🔒)│                                    │▓▓▓▓▓▓▓│  camera values · lock
│ 1/125    ▭   │                                    │▓▓▓▓▓▓▓│  battery
│ ISO 400      │                                    │▓▓▓▓▓▓▓│
│ ±0           │             LIVE VIEW              │▓▓▓▓▓▓▓│  aspect-fit, neutral black
│ 5500K        │                                    │▓▓▓▓▓▓▓│
│ (MF)(AE)(AF) │                                    │▓▓▓▓▓▓▓│  focus
│ (⌖) (≣)      │                                    │▓▓▓▓▓▓▓│
│ (◐) V-LOG→709│                                    │▓▓▓▓▓▓▓│  view
│ (⧉) Grid     │                                    │▓▓▓▓▓▓▓│
│ (▮)(⚠)(RGB)  │                                    │▓▓▓▓▓▓▓│
│              │                                    │▓▓▓▓▓▓▓│
│ (▢) OLD-PIER │                                    │▓▓▓▓▓▓▓│  session
│      ◯       │                                    │▓LIVE▓▓│  shutter at the very bottom
└──────────────┴────────────────────────────────────┴───────┘
   controls                                          film strip
```

### Live view
- Fills everything between the control column and the film strip, aspect-fit on neutral black (`#000`). At a laptop's usual window shape the 4:3 picture fills nearly the whole height.
- **Focus check:** pinch or scroll to zoom up to 8×, drag to pan, double-click to punch in at a point (double-click again to return to fit). The **2×** button cycles 1× → 2× → 4×.
- The camera's own MF Assist magnification, zebras and focus peaking come through as part of the picture. Click-to-focus turns MF Assist off while it searches and puts it back after, so the magnifier doesn't cover the point being measured. Zebras can't be turned off over USB, so a click on a striped spot shows a message instead ("The camera's zebra stripes cover that spot…") and leaves focus alone.
- Optional rule-of-thirds grid: hairlines at 25% white.

### Control column (left of the picture)
- A 180pt column in the chrome color at the left edge of the window. It starts below the window's close, minimize and zoom buttons. Text in it sits on the chrome, so it needs no shadow.
- **One rule:** every control shows its own state, and clicking it is how you change it. Camera values are plain text. Tools are 36pt circles (white at 7% on the chrome): an SF Symbol where there's a clear one, otherwise a short name in 10pt semibold (`MF`, `AE-L`, `AF-L`, `RGB`). A circle's icon or name turns accent yellow while it's on. Where a tool has more than on and off, its current choice sits beside the circle in text, and clicking either opens it. Nothing is shown twice.
- Groups, top to bottom, separated by space alone:
  - **Camera** (what the photo will be): aperture, shutter, ISO, exposure compensation and white balance, one per line (`f/2.8`, `1/125`, `ISO 400`, `±0`, `5500K`). No labels, boxes or dividers. A value the camera's mode doesn't allow changing is in secondary text and can't be clicked. Beside them, the lock circle and under it a battery icon that fills to the level and turns red below 20%.
  - **Focus:** `MF` (the focus mode; a disabled circle, since the camera's lever sets it), `AE-L`, `AF-L`; then peaking and focus stack.
  - **View** (changes only what's on screen, never the file): LUT circle with the LUT name beside it in tracked capitals; overlays circle with the overlays that are on (`Grid · 1:1`, or `Overlays` in secondary text when none); rotate circle (`rotate.right`) with `Rotated 90°`, or `Rotate` in secondary text, turning live view a quarter clockwise per click for shooting with the camera on its side; then histogram, clipping (warning triangle) and `RGB` readout.
  - **Session:** a folder circle with the subject (`OLD-PIER`, or `NO SUBJECT`): it opens Name Photos by Subject… and Show Photos in Finder.
- **Shutter**, at the very bottom: 66pt white disc inside a 78pt white ring with a 4pt gap. It shrinks slightly while pressed. A brief dark flash over the image confirms the shot. It's dimmed and disabled when no camera is connected.
- Zoom isn't in the column: it lives on the picture (pinch, double-click, Z).
- **Scrubber:** clicking a value opens a vertical list of its options over the picture's left edge, the current value in the accent color level with the value in the column, top and bottom fading out, on a soft dark fade from the left edge so it reads over bright subjects. Click an option, or use ↑/↓, to change it. Esc or clicking the value again closes it. White balance is one list: presets, then Kelvin from 2500K to 10000K in 100K steps.
- The current value stays level with the column while it changes, so nearby values are a short move away.
- **White balance panel:** beside the white balance list, `From gray card` with an eyedropper, and under it the fine-tune pad: green at the top, magenta at the bottom, blue left, amber right, like the camera's. Drag on the pad or use ⇧ + arrows; double-click resets. A non-zero fine-tune shows after the white balance (`Daylight A2 G1`).
- **Lock (⌘L):** while locked, the values can't be opened, and any change made on the camera body is put back with a short message.
- **Gray card (W):** `From gray card` in the white balance panel. Click it, then click a gray card in live view; the pointer is an eyedropper (white with a dark outline, the tip as its hot spot) while picking, and Esc cancels.
- **Focus:** click the live picture to focus. A thin box marks the point (off-white while focusing, accent when done, then fades). The focus mode is the `MF` circle in the control column.
- **Exposure checks:** a histogram in a small glass panel at the top right (red, green and blue drawn additively, so where they overlap it's white); clipping warnings painted over the picture (blown highlights red, crushed shadows blue); and an RGB readout beside the pointer, `R 222  G 211  B 214`, in semibold monospaced digits with the tight text shadow. All three are measured on the graded picture. They're circles in the control column's view group and in the menu bar's Overlays menu, on H, C and I.
- **Battery:** an icon beside the camera values that fills to the level, red below 20%. A message warns at 20% and again at 10%.
- **Subject:** what's being shot (a person, a place, a product, an event). It shows beside the folder circle in tracked capitals (`OLD-PIER`), in primary text; click it to change it.
- **Ratings in the strip:** stars in the accent color at the bottom left of a tile; a rejected tile is darkened with an × in the middle. Tiles touch, with no gaps.
- **Client display:** a second window with nothing but the picture, fitted on black: live view, or the photo being reviewed. No controls, peaking, clipping marks or overlays. On a second display it fills the screen with no title bar; with one display it's a plain window you can drag or make full screen. Esc closes it.
- **Overlays** (`square.on.square.dashed`, accent when any overlay is on, the ones that are on named beside it): a menu with Grid, Ghost (latest or pinned shot at 25/40/60%), Pin Shot as Reference, Crop Guide (1:1, 4:5, 2:3, 3:2, 16:9: outside the crop is dimmed, the edge a thin white line), Margins (5% / 10%, dashed), and a Template Overlay (a PNG with transparency, fitted over the picture). The same items are in the menu bar's Overlays menu.
- **Focus stack:** the stack circle opens a one-line glass capsule at the bottom of the picture: `Set near  Set far  − 10 shots +  48 steps, every 5  Shoot stack`. Marks turn to `Near ✓` / `Far ✓` in the accent color. While shooting it reads `Shot 3 of 10  Stop`.
- **Peaking (P):** the scope circle. Peaking is drawn on top after the LUT.
- Values are read from the camera every 2 seconds, so changes made on the camera body show up.
- **LUT name:** beside the LUT circle, in small tracked capitals ("V-LOG → 709" in primary text, or "NO LUT" in secondary). No capsule behind it.
- Text over the picture (scrubber, readout, messages) uses one tight drop shadow (black 60%, 1 pt blur, 0.5 pt down), like iOS Camera; no soft glow.

### Top of the window
- Two sidebar buttons, like a Mac app's: `sidebar.left` beside the window's close, minimize and zoom buttons (in the corner in full screen, where those buttons are hidden) hides and shows the control column (⌥⌘S); `sidebar.right` at the top right does the same for the film strip (⌥⌘F). Plain secondary-grey icons, brighter with a faint rounded backing on hover, with the tight text shadow so they read over the picture when a side is hidden. Hidden sides stay hidden across launches.
- Nothing else. No status pill, camera name or frame rate: a moving picture already says the camera is connected.
- When there's no camera, the empty state in the middle of the window says so.
- Errors appear briefly at the top as plain text on a soft dark scrim, with no border, then fade.

### Film strip (right edge)
- A 112pt column in the chrome color at the right edge of the window, with no hairline or border.
- Thumbnails for this session's photos, oldest at the top. They fill the column's width edge to edge, 4:3, touching with no gap between them, and no corner frames, outlines or rings.
- Inactive thumbnails sit at about 45% opacity. The active item is at 100%, which is the only selection indicator.
- A tile appears the moment the shutter is pressed, before the camera has even named the file. While it waits, heavily blurred blobs drift and merge in it like mist: an off-white layer and a fainter accent-yellow one, at full strength so it reads as "on its way". No spinner.
- When the thumbnail arrives it materializes in about a second: the blobs swell until they cover the tile, the picture sharpens from a blur, and the goo fades out. Changing the LUT later just regrades the thumbnail, without the effect.
- **The last item, at the bottom, is always live:** a tile showing the moving live view, with no dot or badge. Clicking it returns to live view; it's at full opacity while live view is showing.
- Clicking a photo shows it large in place of the live view.
- New photos slide in and the strip scrolls to keep the live tile in view.

### Review
- The photo replaces the live view in the same frame, with the same zoom and pan as live view for checking focus.
- The current LUT is applied, so the photo looks the way it did in live view.
- Taking a photo while reviewing jumps back to live view first.

## Color

| Token | Value | Use |
|---|---|---|
| `image` | `#000000` | Live view and review background |
| `chrome` | `#1F1E1D` | Film strip and window chrome |
| `text` | `#ECE9E2` | Primary text |
| `textSecondary` | `#9C9A92` | Secondary text |
| `accent` | `#FFD60A` (iOS Camera yellow) | Circles and values that are on or open, current choices in lists |

## Type
- SF Pro (system). Mode label 11pt semibold, uppercase, 1.2pt tracking. Empty state 17pt semibold title over 13pt secondary.

## Motion
- Selection changes and new strip items: 0.25s ease-out (spring with no bounce).
- Shutter press: scale to 0.92, then back.
- Shot flash: black at 55% fading out over 0.25s.
- No animation on live frames themselves.

## Keyboard
| Key | Action |
|---|---|
| Space | Take photo |
| ← / → | Previous / next item in the strip |
| Esc | Back to live view |
| ↑ / ↓ | Change the open setting |
| ⇧ + arrows | White balance fine-tune (while white balance is open) |
| W | White balance from a gray card |
| ⌥⌘S / ⌥⌘F | Hide or show the controls / the film strip |
| ⌘R / ⌥⌘R | Rotate live view right / left |
| Click | Focus there |
| [ / ] | Focus nearer / farther (⇧ for bigger steps, MF only) |
| E / F | AE lock / AF lock |
| P | Focus peaking |
| ⌘L | Lock settings |
| G | Grid on/off |
| O | Ghost overlay on/off |
| H | Histogram |
| C | Clipping warnings |
| I | RGB readout |
| 1–5 / 0 | Star the photo under review (or the latest), clear stars |
| X | Reject |
| V | Review each photo as it downloads (for strobes) |
| ⌘N | Name photos by subject |
| ⌘E | Open in the chosen editor |
| ⇧⌘D | Client display |
| R | Pin or unpin the selected (or latest) shot as the ghost |
| Z | Cycle zoom |
| ⌘O | Import a .cube LUT |
| ⌘0–⌘9 | Choose a LUT |

## States
- **Searching:** centered aperture icon, "Connect your GH5", and a short hint (turn it on, plug in USB, quit LUMIX Tether).
- **Connecting:** same, with "Connecting to DC-GH5…".
- **Live:** the normal layout.
- **Camera unplugged:** back to Searching; the session's photos stay in the strip.

## Updates
- Release builds ask GitHub for the latest release when they open, at most once a day. Copies built from source only check when asked.
- A new version shows a standard dialog: `Update`, `Later`, `Skip This Version`. Being offline at launch says nothing; checking by hand (app menu ▸ Check for Updates…) always answers in a dialog.
- Updating downloads the zip, checks it against GitHub's SHA-256, the app's identifier, version and signature, waits for a photo download or focus stack to finish, then swaps the app and reopens it. If it can't (a read-only folder, say), it offers the download page.

## Files
- Photos are saved with the camera's own file names to `~/Pictures/GH5 Tether/<yyyy-mm-dd>/`, or as `<subject>_001.RW2` in `<yyyy-mm-dd>/<subject>/` when named by subject.
- Ratings go to XMP sidecars beside the photo: `name.xmp` and `name.RW2.xmp`.
- With a drop folder chosen, each download is also copied there (a name clash gets `-2`, `-3`).
- Imported LUTs are copied to `~/Library/Application Support/GH5 Tether/LUTs/`.
- The overlay template is copied to `~/Library/Application Support/GH5 Tether/Overlay.png`.
- Built-in LUT: an approximate V-Log L → Rec.709 conversion, generated from Panasonic's published V-Log curve and V-Gamut primaries.

## To do

See [TODO.md](TODO.md).
