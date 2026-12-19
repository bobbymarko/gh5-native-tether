# GH5 Tether

A minimal, native macOS app for tethered shooting with a Panasonic LUMIX GH5: smooth live view with a LUT, a big shutter button, and a film strip of the photos you've taken this session.

It talks to the camera through macOS's own camera service (ImageCaptureCore), so it works alongside `ptpcamerad` instead of fighting it. No gphoto2, no mounting, no setup.

## Features

- **Live view** at the camera's maximum, 1280×960 at 30 fps, with a LUT: a built-in V-Log L → Rec.709 conversion, or your own `.cube` files.
- **Exposure and white balance** from the settings list beside the picture: aperture, shutter, ISO, exposure compensation, white balance presets and Kelvin, and fine-tune. Lock them so nothing drifts between shots, or set white balance from a gray card.
- **Focus:** click the picture to focus there (MF; the camera's MF Assist magnifier is turned off while it searches and put back after, and a click on zebra stripes says so instead of focusing badly), nudge focus with `[` and `]`, AE/AF lock, focus peaking, and zoom up to 8× to check it.
- **Focus stacking:** mark near and far, choose a number of shots, and GH5 Tether walks focus between them.
- **Consistency:** a ghost of the last or a pinned shot over live view, crop and margin guides, and your own PNG overlay.
- **Exposure checks:** histogram, clipping warnings, and an RGB readout under the pointer.
- **Naming and culling:** name photos by subject (`old-pier_001.RW2`), star or reject them, written to XMP sidecars for Lightroom and darktable.
- **Strobes:** review each photo as it downloads.
- **Handoff:** open in darktable or another editor, or copy each photo into a Lightroom Auto Import folder.
- **Client display:** a clean full-screen picture on a second monitor.
- **Battery:** a warning at 20% and 10%.
- **Film strip** of the session's photos down the right edge; RAW files download automatically to `~/Pictures/GH5 Tether/<date>/`.

See [DESIGN.md](DESIGN.md) for the design.

## Shooting with strobes

The live view can't show what a flash will do, so with strobes the loop is: test shot, look, adjust, shoot again.

1. On the GH5, use **M** mode and turn **Constant Preview** off (Custom menu ▸ Monitor / Display). Live view then stays bright for framing and focus instead of showing your 1/200 s, f/8, ISO 200 exposure as black. Constant Preview only applies in M mode.
2. In GH5 Tether, turn on **Camera ▸ Review Each Photo** (V). Each photo opens full size as soon as it downloads.
3. Check it with the histogram (H), clipping warnings (C) and the RGB readout (I), change aperture or ISO in the settings list, and press Space to shoot again. Esc goes back to live view.

## Handing off to an editor

- **Camera ▸ Open in darktable** (⌘E) opens the photo you're reviewing, or in live view the folder photos are going to. Pick another installed editor (Lightroom Classic, Photoshop, Preview) under **Camera ▸ Editor**.
- **Camera ▸ Copy Each Photo to a Folder…** copies every download into a folder of your choice. Point Lightroom Classic's **File ▸ Auto Import** at it: Lightroom moves files out of that folder as it imports them, and GH5 Tether keeps its own copy.

## Client display

**Window ▸ Client Display** (⇧⌘D) shows the picture on its own, full screen on a second monitor: live view, or whichever photo you're reviewing, with the LUT but no controls, peaking or clipping marks. The GH5 draws zebras and MF Assist into its live view, so turn those off on the camera while a client is watching.

## Install

1. Download `GH5-Tether-<version>.zip` from [Releases](https://github.com/bobbymarko/gh5-native-tether/releases), unzip it, and drag **GH5 Tether** into Applications.
2. GH5 Tether isn't signed with an Apple Developer ID yet, so the first time you open it macOS says it can't verify the app. Click **Done**, then open **System Settings ▸ Privacy & Security**, scroll down, click **Open Anyway** next to GH5 Tether, and confirm. You only do this once.

   Or, in Terminal:

   ```sh
   xattr -dr com.apple.quarantine "/Applications/GH5 Tether.app"
   ```

It runs on Apple silicon and Intel Macs.

### Updates

Once a day, when it opens, GH5 Tether asks GitHub whether there's a newer release. If there is, it offers to download it and reopen itself; it checks the download against GitHub's checksum first. Nothing about you or your photos is sent. Turn this off, or check by hand, in the **GH5 Tether** menu. Versions 0.1.1 and older can't do this, so update those by hand once.

## Requirements

- macOS 14 or later (Liquid Glass panels on macOS 26)
- A Panasonic GH5 over USB, with **USB Mode** set to **PC (Tether)**. Other LUMIX models that use the same PTP commands may work but are untested.

## Build

Building needs Xcode or the Xcode command line tools (Swift 5.10+).

```sh
./build.sh            # builds "build/GH5 Tether.app"
./build.sh --install  # also copies it to /Applications
./release.sh 0.1.0    # universal, ad hoc signed zip in build/release for a GitHub release
```

Quit LUMIX Tether and other camera apps before opening GH5 Tether; only one app can control the camera at a time.

## Keyboard

| Key | Action |
|---|---|
| Space | Take photo |
| ⌥⌘S / ⌥⌘F | Hide or show the controls / the film strip |
| ⌘R / ⌥⌘R | Rotate live view right / left |
| ← / → | Previous / next photo |
| Esc | Back to live view |
| G | Grid |
| Z | Cycle zoom |
| ⌘O | Import LUT |

## Known limitations

- Reviewed photos use the 1920×1440 preview embedded in the RAW file, so zooming far into a reviewed photo is soft.
- Starting the camera's MF Assist magnification from the app isn't supported; turn the focus ring in MF mode.

## How it works

Panasonic's vendor PTP operations (live view `0x9412`/`0x9706`, live view size `0x9414`/`0x9415`, capture `0x9404`, object-added events `0xC108`/`0xC109`) are documented in [libgphoto2](https://github.com/gphoto/libgphoto2). [S1H Native Tether](https://github.com/easonzhangbin/lumix-tether-macos-fix) (MIT) showed the live view size sequence works over a direct connection. This project is written from scratch and contains no Panasonic code.

## License

MIT — see [LICENSE](LICENSE).

Not affiliated with or endorsed by Panasonic. LUMIX is a trademark of Panasonic Holdings Corporation.
