# Tether — Design

A minimal Mac app for tethered shooting with a Panasonic LUMIX (built and tested on the GH5).
It does one thing: show a sharp, smooth live view, take photos, and let you glance back at them.

## Principles

1. **The picture is the interface.** Live view fills everything between the control column and the film strip. Nothing sits on top of it but the camera's own picture and what you turn on.
2. **Quiet chrome.** Simple, minimal, dark, modern — close in spirit to the Claude app: warm near-black surfaces, soft off-white type, one neon green accent used sparingly.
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
┌──────────┬─────────────────────────────────────────┬───────┐
│ ● ● ●    │                                         │▓▓▓▓▓▓▓│
│ f/2.8    │                                         │▓▓▓▓▓▓▓│
│ 1/125    │                                         │▓▓▓▓▓▓▓│
│ ISO 400  │                                         │▓▓▓▓▓▓▓│
│ ±0       │               LIVE VIEW                 │▓▓▓▓▓▓▓│  aspect-fit, neutral black
│ 5500K    │                                         │▓▓▓▓▓▓▓│
│ MF       │                                         │▓▓▓▓▓▓▓│
│ V-LOG→709│                                         │▓▓▓▓▓▓▓│
│          │                                         │▓▓▓▓▓▓▓│
│ (◐) (#)  │                                         │▓▓▓▓▓▓▓│
│ (⌖) (🔒) │                                         │▓▓▓▓▓▓▓│  tools, two across
│ (✎) (≣)  │                                         │▓▓▓▓▓▓▓│
│ (1×)(▢)  │                                         │▓▓▓▓▓▓▓│
│    ◯     │                                         │▓LIVE▓▓│  shutter at the very bottom
└──────────┴─────────────────────────────────────────┴───────┘
  controls                                            film strip
```

### Live view
- Fills everything between the control column and the film strip, aspect-fit on neutral black (`#000`). At a laptop's usual window shape the 4:3 picture fills nearly the whole height.
- **Focus check:** pinch or scroll to zoom up to 8×, drag to pan, double-click to punch in at a point (double-click again to return to fit). The **2×** button cycles 1× → 2× → 4×.
- The camera's own MF Assist magnification, zebras and focus peaking come through as part of the picture. Click-to-focus turns MF Assist off while it searches and puts it back after, so the magnifier doesn't cover the point being measured. Zebras can't be turned off over USB, so a click on a striped spot shows a message instead ("The camera's zebra stripes cover that spot…") and leaves focus alone.
- Optional rule-of-thirds grid: hairlines at 25% white.

### Control column (left of the picture)
- A 136pt column in the chrome color at the left edge of the window. It starts below the window's close, minimize and zoom buttons. Text in it sits on the chrome, so it needs no shadow.
- **Settings list** at the top: the camera's aperture, shutter speed, ISO, exposure compensation and white balance, one per line in plain text (`f/2.8`, `1/125`, `ISO 400`, `±0`, `5500K`). No labels, boxes or dividers. A value the camera's mode doesn't allow changing is shown in secondary text and can't be clicked. Under it, in secondary text: `Locked` while settings are locked, the focus mode (`MF`, `AF-S`…), `AE-L` / `AF-L` in the accent color while on, and the battery in red when low. Then the LUT name and the product name.
- **Tools**, two across, above the shutter: LUT and Overlays; Peaking and Lock; Gray card and Focus stack; Zoom and Folder. Icon buttons are 40pt circles in Liquid Glass (macOS 26), falling back to a thin material on older macOS.
- **Shutter**, at the very bottom: 66pt white disc inside a 78pt white ring with a 4pt gap. It shrinks slightly while pressed. A brief dark flash over the image confirms the shot. It's dimmed and disabled when no camera is connected.
- **Scrubber:** clicking a value opens a vertical list of its options over the picture's left edge, the current value in the accent color level with the value in the settings list, top and bottom fading out. Click an option, or use ↑/↓, to change it. Esc or clicking the value again closes it. White balance is one list: presets, then Kelvin from 2500K to 10000K in 100K steps.
- The current value stays level with the settings list while it changes, so nearby values are a short move away.
- **White balance fine-tune:** while the white balance scrubber is open, a small square pad sits beside it: green at the top, magenta at the bottom, blue left, amber right, like the camera's. Drag on it or use ⇧ + arrows; double-click resets. A non-zero fine-tune shows after the white balance in the list (`Daylight A2 G1`).
- **Lock (⌘L):** while locked, the values can't be opened, `Locked` shows under them, and any change made on the camera body is put back with a short message.
- **Gray card (W):** the eyedropper button. Click it, then click a gray card in live view; the cursor is a crosshair while picking and Esc cancels.
- **Focus:** click the live picture to focus. A thin box marks the point (off-white while focusing, accent when done, then fades). The focus mode shows under the values in the control column.
- **Exposure checks:** a histogram in a small glass panel at the top right (red, green and blue drawn additively, so where they overlap it's white); clipping warnings painted over the picture (blown highlights red, crushed shadows blue); and an RGB readout beside the pointer, `R 222  G 211  B 214`, in semibold monospaced digits with the tight text shadow. All three are measured on the graded picture. They're in the Overlays menu, on H, C and I.
- **Battery:** nothing while it's fine. At 20% or less `Battery 20%` appears under the values in red, and a message warns at 20% and again at 10%.
- **Product name:** when photos are named by product, the name shows under the LUT name in tracked capitals (`MUG-BLUE`), in primary text; click it to change it.
- **Ratings in the strip:** stars in the accent color at the bottom left of a tile; a rejected tile is darkened with an × in the middle. Tiles touch, with no gaps.
- **Client display:** a second window with nothing but the picture, fitted on black: live view, or the photo being reviewed. No controls, peaking, clipping marks or overlays. On a second display it fills the screen with no title bar; with one display it's a plain window you can drag or make full screen. Esc closes it.
- **Overlays button** (top right of the tools, `square.on.square.dashed`; accent when any overlay is on): a menu with Grid, Ghost (latest or pinned shot at 25/40/60%), Pin Shot as Reference, Crop Guide (1:1, 4:5, 2:3, 3:2, 16:9: outside the crop is dimmed, the edge a thin white line), Margins (5% / 10%, dashed), and a Template Overlay (a PNG with transparency, fitted over the picture). The same items are in the menu bar's Overlays menu.
- **Focus stack:** the stack button beside the eyedropper opens a one-line glass capsule at the bottom of the picture: `Set near  Set far  − 10 shots +  48 steps, every 5  Shoot stack`. Marks turn to `Near ✓` / `Far ✓` in the accent color. While shooting it reads `Shot 3 of 10  Stop`.
- **Peaking (P):** the scope button. Peaking is drawn on top after the LUT.
- Values are read from the camera every 2 seconds, so changes made on the camera body show up.
- **Mode label:** under the values, the current LUT name in small tracked capitals in secondary text ("V-LOG → 709", or "NO LUT"). No capsule behind it.
- Text over the picture (scrubber, readout, messages) uses one tight drop shadow (black 60%, 1 pt blur, 0.5 pt down), like iOS Camera; no soft glow.

### Top of the window
- Nothing. No status pill, camera name or frame rate: a moving picture already says the camera is connected.
- When there's no camera, the empty state in the middle of the window says so.
- Errors appear briefly at the top as plain text on a soft dark scrim, with no border, then fade.

### Film strip (right edge)
- A 112pt column in the chrome color at the right edge of the window, with no hairline or border.
- Thumbnails for this session's photos, oldest at the top. They fill the column's width edge to edge, 4:3, touching with no gap between them, and no corner frames, outlines or rings.
- Inactive thumbnails sit at about 45% opacity. The active item is at 100%, which is the only selection indicator.
- A tile appears the moment the shutter is pressed, before the camera has even named the file. While it waits, heavily blurred blobs drift and merge in it like mist: an off-white layer and a fainter accent-green one, at full strength so it reads as "on its way". No spinner.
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
| `accent` | `#39FF14` (neon green) | Active toggle icons (LUT, grid, zoom) |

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
| ⌘N | Name photos by product |
| ⌘E | Open in the chosen editor |
| ⇧⌘D | Client display |
| R | Pin or unpin the selected (or latest) shot as the ghost |
| Z | Cycle zoom |
| ⌘O | Import a .cube LUT |
| ⌘0–⌘9 | Choose a LUT |

## States
- **Searching:** centered aperture icon, "Connect your LUMIX", and a short hint (turn it on, plug in USB, quit LUMIX Tether).
- **Connecting:** same, with "Connecting to DC-GH5…".
- **Live:** the normal layout.
- **Camera unplugged:** back to Searching; the session's photos stay in the strip.

## Files
- Photos are saved with the camera's own file names to `~/Pictures/Tether/<yyyy-mm-dd>/`, or as `<product>_001.RW2` in `<yyyy-mm-dd>/<product>/` when named by product.
- Ratings go to XMP sidecars beside the photo: `name.xmp` and `name.RW2.xmp`.
- With a drop folder chosen, each download is also copied there (a name clash gets `-2`, `-3`).
- Imported LUTs are copied to `~/Library/Application Support/Tether/LUTs/`.
- The overlay template is copied to `~/Library/Application Support/Tether/Overlay.png`.
- Built-in LUT: an approximate V-Log L → Rec.709 conversion, generated from Panasonic's published V-Log curve and V-Gamut primaries.

## To do

See [TODO.md](TODO.md).
