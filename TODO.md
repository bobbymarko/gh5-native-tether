# To do

## Next: match the updated design

The design was tightened to avoid generic "AI-made" UI (see principle 6 in [DESIGN.md](DESIGN.md)). Done:

- [x] Remove the status pill at the top (camera name, frame rate, connection dot). Keep the empty state for "no camera".
- [x] Show errors as plain text on a soft scrim, without the capsule.
- [x] Mode label: drop the glass capsule behind the LUT name; text only.
- [x] Film strip: no hairline on top, no tile borders, rings or rounded frames.
- [x] Film strip: thumbnails fill the tray's height edge to edge, touching, with no gap.
- [x] Film strip: inactive thumbnails at ~45% opacity; the active one at 100% is the only selection indicator.
- [x] Live tile: remove the red dot and "LIVE" badge; it's the moving live image, full opacity when live view is showing.
- [x] Remove the now-unused `live`, `ok`, `busy` and `chromeLine` colors.
- [x] Accent changed from orange to neon green (`#39FF14`); the LUT name is off-white over a soft bottom scrim so it stays legible on bright subjects.
- [x] Builds are signed with the Mac's Apple Development certificate (when there is one), so macOS remembers the camera access permission across rebuilds.

## Test what hasn't been tested

- [x] Grid button. (Fixed: the grid now covers only the picture, not the black bars beside it.)
- [x] Keyboard shortcuts: Space, ← / →, Esc, G, Z, ⌘O.
- [ ] Photos taken with the camera's own shutter button arrive in the strip.
- [ ] RAW + JPEG mode: both files saved, one tile per shot.
- [x] Importing a `.cube` LUT, and switching LUTs while reviewing a photo. (Added a LUT menu in the menu bar with ⌘0–⌘9.)
- [ ] Unplugging and replugging the camera mid-session.

## Studio features (product photography), in priority order

Panasonic property codes for ISO (`0x02000020`), shutter (`0x02000030`), aperture (`0x02000040`), white balance (`0x02000050`, Kelvin `0x02000052`, fine-tune `0x02000053`/`0x02000054`), exposure compensation (`0x02000060`), AF area (`0x02000070`) and AF/AE lock (`0x03000021`–`0x03000025`) are documented in libgphoto2's `ptp.h`. The camera's own White Set (custom WB from a gray card) is not.

1. **Exposure and white balance panel**
   - [x] Aperture, shutter speed, ISO and exposure compensation, read from and written to the camera.
   - [x] White balance: presets and exact Kelvin.
   - [x] White balance fine-tune (amber–blue `0x02000053`, green–magenta `0x02000054`), ±9 each; positive is blue and green. The camera keeps a separate fine-tune for each white balance mode.
   - [x] Keep values in sync when they're changed on the camera body (polled every 2 seconds).
   - [x] Option to lock settings so the camera can't drift between shots in a series (⌘L).
   - [x] Gray-card WB (W): click a gray card in live view; the app steps Kelvin and green–magenta until the patch reads neutral.
2. **Focus control**
   - [x] Click in live view to focus. The AF area position isn't documented over USB, so: in AF modes the camera runs one-shot AF (`0x9405` `0x03000024`) at its own AF area (tested); in MF the app runs its own contrast AF at the clicked point with focus drive (tested: it brought a fully blurred scene into focus, but takes 20–30 seconds; make it faster). The focus lever can't be changed over USB (`0x201D`), and Olympus clutch lenses must have the ring pushed forward.
   - [x] AF lock and AE lock toggles (F, E). The camera accepts them; not yet checked that it holds exposure and focus.
   - [x] Manual focus nudge: `[` / `]`, ⇧ for coarse (focus drive `0x9416`: 1 far fast, 2 far slow, 3 near slow, 4 near fast, 0 stop). MF only. Tested.
   - [x] App-drawn focus peaking (P): color choice in the Camera menu, drawn after the LUT, never in thumbnails. The camera's zebras are baked into live view and get outlined too; turn them off on the camera.
3. **Focus stacking**
   - [x] Set near and far focus points and a number of shots; the app steps focus and shoots at each step. The camera doesn't report a focus position, so the app counts its own focus moves in fine steps (a coarse step ≈ 9 fine on the 12-40); moving the focus ring by hand between marks isn't counted. MF only.
   - [x] Save each stack to its own folder (`Stack HH-mm-ss` inside the day's folder), ready for Helicon or Photoshop.
4. **Consistency across a product line**
   - [x] Ghost overlay: the latest or a pinned reference shot, semi-transparent (25/40/60%) over live view. O toggles, R pins the selected shot.
   - [x] Crop guides (1:1, 4:5, 2:3, 3:2, 16:9) dim outside the crop; 5% or 10% dashed margin guides inside it.
   - [x] Custom PNG overlay template, fitted over the picture.
5. **Exposure checks**
   - [x] Histogram for live view and review (H): red, green and blue, of the graded picture.
   - [x] Clipping warnings (C): any channel at 250+ turns red, every channel at 5 or less turns blue. Measured after the LUT, so a log-to-709 LUT's highlight roll-off counts.
   - [x] RGB readout beside the pointer (I): a 5×5 average of the graded picture, without peaking or clipping marks.
6. **Naming and culling**
   - [x] Name shots by product or SKU with an auto counter (`mug-blue_001.RW2`), one folder per product (Camera ▸ Name Photos by Product…, ⌘N). The counter continues from files already in the folder; a RAW and its JPEG share a number.
   - [x] Star (1–5, 0 clears) or reject (X) the photo under review, or the latest in live view. Written to `name.xmp` (Lightroom) and `name.RW2.xmp` (darktable); a sidecar another app wrote only gets its rating changed.
7. **Strobes**
   - [x] Strobe-friendly workflow: Review Each Photo (V) shows every new photo as soon as it downloads; settings, histogram and clipping work in review, and Space shoots again from there. README explains Constant Preview.
8. **Handoff to an editor**
   - [x] Copy Each Photo to a Folder… (for Lightroom Classic's Auto Import, which moves files out of its watched folder, so GH5 Tether keeps its own copy), and Open in darktable / Lightroom Classic / Photoshop / Preview (⌘E): the photo under review, or in live view the folder photos are going to.
9. **Client display**
   - [x] Window ▸ Client Display (⇧⌘D): live view or the photo under review, graded but without controls, peaking or clipping marks. Full screen on a second display, or a window when there's only one. The camera's own zebras and MF Assist are part of the live picture, so turn them off on the GH5 when a client is watching.

## Improvements

- [x] Update check against GitHub Releases, with Update / Later / Skip, then a verified download, swap and relaunch. No dependencies; signing updates with our own key (or a Developer ID) would be stronger.
- [x] Accent changed from neon green to the iOS Camera yellow (`#FFD60A`), in the app icon too. Focus peaking keeps its own color choice, green by default.
- [x] "Product" is now "Subject" throughout the app, so naming photos suits any kind of photography.
- [x] Rotate live view in quarter turns (rail circle, ⌘R / ⌥⌘R) for shooting with the camera on its side. The client display, live tile and guides turn with it; clicks for focus, the gray card and the RGB readout map back to the camera's own frame. Photos already carry the camera's orientation, so review isn't turned.
- [x] Downloadable build: `release.sh` makes a universal, ad hoc signed zip for GitHub Releases, and the README explains getting past Gatekeeper until there's a Developer ID. The app's identifier is `io.github.bobbymarko.gh5tether` and its folders are called GH5 Tether; a Mac that ran the old `com.local.tether` build gets its settings, LUTs and overlay template carried over once.
- [ ] Sign with a Developer ID and notarize releases (needs the Apple Developer Program).
- [x] Sidebar buttons at the top left and top right (⌥⌘S, ⌥⌘F) hide the control column and the film strip, so the picture can fill the window. The eyedropper pointer is now also set from a cursor-update tracking area and the hover handler, since SwiftUI reset it to the arrow.
- [x] Control column from first principles: every control shows its own state and opens on click. Camera values as text with the lock and a battery icon beside them; tools as 36pt circles (icon, or a short name like `AE-L`), green when on, with the current choice beside the LUT, overlays and product circles. Grouped camera, focus, view, session. The gray card moved into the white balance panel, and picking shows an eyedropper pointer.
- [x] The film strip tile appears the moment the shutter is pressed (the camera only announces the file a few seconds later), with flowing goo while it waits and a materialize effect when the thumbnail arrives. Drawn with SwiftUI Canvas (blur plus alpha threshold), since the Metal compiler isn't installed with Xcode 26 by default.
- [x] Laptop layout: the controls stack in a column at the left edge (values at the top, tools two across, shutter at the very bottom) and the film strip runs down the right edge, so the 4:3 picture uses the full height and nothing covers its bottom. The value scrubber opens vertically over the picture's left edge.

- [x] Battery level: read every 30 s from the standard PTP property `0x5001` (ImageCaptureCore's `batteryLevel` isn't available for the GH5). Under 20% it shows in red in the settings row, with a warning at 20% and 10%; it's also in the Camera menu.

- [x] Faster click-to-focus in MF: double jumps while the spot is still a flat blur, no more refusing a blurred start, back to the sharpest coarse position and a short fine climb from there, and an early stop when it was already in focus. About 3 s from fully blurred (was 20–30 s, or "too little detail").
- [x] The camera's MF Assist magnifier is baked into live view while focus moves, covering the middle half of the frame for about 10 s, so clicking there measured the magnifier. Click-to-focus now turns MF Assist off over USB (property `0x02000122`, found by reading every property before and after changing it on the camera; 0 is off) and puts the photographer's setting back afterwards, or on the next connection if the camera was unplugged mid-way. The arrow-key nudges keep it, since the magnifier helps there.
- [x] The camera's zebras are baked into live view too: they're drawn sharp whatever the focus, so clicking a striped highlight focused badly. Zebra Pattern isn't available over USB (no property changed when it was switched off, across about 7,000 property codes), so it can't be turned off the way MF Assist is. Instead, click-to-focus compares two frames 0.2 s apart at the point first: the stripes crawl (a change of 0.12–0.15) while a still product doesn't (0.001 at most), so above 0.02 it says the stripes cover that spot and doesn't move focus.

- [ ] Full-resolution review for focus checking. The RAW's embedded preview is only 1920×1440, so zooming into a reviewed photo is soft. A full RAW decode doesn't have the V-Log look, so the V-Log LUT would make it look wrong: decide whether to show full-res without the LUT, or decode in a log-like way.
- [ ] Start the camera's MF Assist magnification from the app (the command isn't documented; needs a safe way to find it).

## Later

- [ ] Wi-Fi connection to the camera, so shooting works without a cable. The GH5 has built-in Wi-Fi for remote control from Panasonic's phone apps; research how that protocol does live view and capture, and what frame rate and resolution it gets compared with USB.
