# VHOLUME Photo Camera

<img src="art/branding/vholume-photo-camera-logo.webp" width="96" height="96" alt="VHOLUME Photo Camera viewfinder logo">

A photography mod for VHOLUME with an optical viewfinder, dedicated controller controls, and modifier-plus-scrollwheel adjustments for the camera's core settings.

**Version 1.1.4** adds a hotshoe flash, photo playback on the rear screen, new camera sounds and movement-aware animations. [Patch notes](RELEASE-NOTES.md)

[Windows v1.1.4 installer](https://github.com/technicallyalex/vholume-photo-camera/releases/download/v1.1.4/VHOLUME-Photo-Camera-v1.1.4-Windows-Installer.zip) · [Linux / Proton v1.1.4 (experimental)](https://github.com/technicallyalex/vholume-photo-camera/releases/download/v1.1.4/VHOLUME-Photo-Camera-v1.1.4-Linux-Proton.zip) · [Installation](#downloads-and-installation) · [Controls](GUIDE.md)

![The handheld camera with its hotshoe flash and rear display in Conapt](examples/v1.1.4/handheld-camera.png)

## Controls built for photography

Use the left stick to move and the right stick to aim. **LT** raises the finder, **RT** takes a photo, and **A** focuses. Shoulder buttons and the D-pad adjust focus and exposure; Camera Settings supports controller navigation. The viewfinder switches its shortcut labels to match the active input device. [Complete controller layout](GUIDE.md#controller)

On keyboard, **5** toggles camera mode and **6** opens Camera Settings. **Right-click** opens the finder from either, **left-click** shoots, and **middle-click** runs single-shot AF. Press **H** to toggle the flash.

| Scrollwheel input | Adjusts |
| --- | --- |
| Wheel / Shift + wheel | Focus / fine focus |
| Ctrl + wheel / Alt + wheel | Aperture / shutter speed |
| Ctrl + Alt + wheel | ISO |
| R / T / Y / U + wheel | Lens / film / aspect ratio / exposure mode |

Letter modifiers are editable in **Camera Settings > Keybinds > Wheel**. Camera input takes priority while the finder is raised; movement and mouse-look remain available, including Ctrl to slide. The game's pause menu remains accessible.

![The 35 mm viewfinder with the flash indicator, focus distance and exposure controls](examples/v1.1.4/viewfinder.png)

## Flash and playback

The hotshoe flash lights nearby subjects. Each pair below uses the same camera position and exposure. The flash is off on the left and on on the right.

<a href="examples/v1.1.4/portrait-flash-off.png"><img src="examples/v1.1.4/portrait-flash-off.png" width="49%" alt="Portrait with ambient light"></a> <a href="examples/v1.1.4/portrait-flash-on.png"><img src="examples/v1.1.4/portrait-flash-on.png" width="49%" alt="The same portrait with flash"></a>

<a href="examples/v1.1.4/room-flash-off.png"><img src="examples/v1.1.4/room-flash-off.png" width="49%" alt="Conapt interior with ambient light"></a> <a href="examples/v1.1.4/room-flash-on.png"><img src="examples/v1.1.4/room-flash-on.png" width="49%" alt="The same interior with flash"></a>

Open **Camera Settings → Photos → Playback** to review your newest shot. Use **Left** for newer photos and **Right** for older ones.

![Playback on the rear screen with Newer and Older controls](examples/v1.1.4/playback.png)

## Full-resolution photos and RAW editing

Version 1.1.4 uses **game resolution only** on Windows and Proton. Photos fit within the current viewport while preserving the selected aspect ratio and portrait orientation. The camera renders the complete framed photo directly and never changes the game's video settings. Old size presets are ignored while your output format is retained.

| Format | What it saves |
| --- | --- |
| PNG | The finished film look and ISO-based grain |
| EXR | Scene-linear HDR RGB before the film look and artificial grain |
| DNG | Lossless linear HDR RGB with ISO, aperture, shutter, focal length and capture-time metadata |

Save any combination of all three. DNG works with familiar RAW editing tools such as Photoshop / Camera Raw. It contains rendered RGB: focus blur, depth of field, exposure and motion are baked into the pixels. Its available highlight range comes from the scene render. [Capture and editing guide](GUIDE.md#full-resolution-photos-and-hdr-output)

An **eight-photo background DNG queue** lets you keep shooting once each frame has rendered and exported. Each photo keeps its own settings. Lowering the finder, opening Camera Settings, stowing or pausing leaves captured photos saving. Interrupted queues recover next launch, and a failed conversion does not stop the remaining photos. Rendering and source export still take time.

![The Photos tab with Playback, output format and photo folder controls](examples/v1.1.4/photos.png)

## Exposure, optics and film

Choose **Game**, **Manual**, **Aperture Priority**, or **Shutter Priority**. Auto ISO has adjustable minimum and maximum values and a preferred minimum shutter in Aperture Priority. ISO controls grain across all eleven generic film looks, rather than grain being fixed to a film preset.

- Eight lenses: **16, 24, 35, 50, 85, 135, 200 and 600 mm**, each with its own model.
- **f/1.0 to f/16**, shutter speeds from **8 seconds to 1/32000 second**, and **ISO 100 to 6400**.
- Manual and fine focus, single-shot AF, DOF on by default, and a **1x / 2x / 4x / 8x lens blur multiplier** that leaves exposure unchanged.
- Optional aim-sensitivity scaling for zoomed lenses; wide lenses do not speed up the base sensitivity.
- Intentional camera motion during exposures of **1/15 second or slower** in the physical exposure modes.

<a href="examples/v1.1.4/lens.png"><img src="examples/v1.1.4/lens.png" width="49%" alt="Lens settings for the 35 mm lens"></a> <a href="examples/v1.1.4/exposure.png"><img src="examples/v1.1.4/exposure.png" width="49%" alt="Exposure settings with the flash enabled"></a>

## Optical viewfinder and Camera Settings

The shaded LCD places keybinds beside mode, shutter, aperture, ISO and lens. The EV meter sits above the image, focus lamps beside the LCD, and fixed sidebars show film, framing and focus information. Choose **Optical, Square, Circle or None** for the reticle and optionally enable a rule-of-thirds grid.

Seven aspect ratios include **3:2, 4:3, 1:1, 16:9, 5:4, 21:9 and 65:24**, with portrait rotation. Sidebars stay beside the image even in wide formats.

<a href="examples/v1.1.4/portrait-camera.png"><img src="examples/v1.1.4/portrait-camera.png" width="49%" alt="The handheld camera rotated into portrait orientation"></a> <a href="examples/v1.1.4/portrait-finder.png"><img src="examples/v1.1.4/portrait-finder.png" width="49%" alt="The same view framed vertically in the 35 mm viewfinder"></a>

Camera Settings groups Photos, Lens, Film, Frame, Exposure, Subjects and About into consistent panels with rotating low-poly icons. Choose or open the output folder, configure capture settings, change keybinds, and place subjects with five poses. **G** starts subject placement; Camera Settings also has a Place Subject button. The About tab lists the installed version and credits.

![Camera Settings showing the Frame tab with aspect ratio, portrait, reticle and thirds grid controls](examples/v1.1.4/frame.png)

## Downloads and installation

Version 1.1.4 is available for Windows and as an experimental Linux build for Steam Proton.

| Platform | Version | Downloads |
| --- | --- | --- |
| Windows | [v1.1.4](https://github.com/technicallyalex/vholume-photo-camera/releases/tag/v1.1.4) | [Installer](https://github.com/technicallyalex/vholume-photo-camera/releases/download/v1.1.4/VHOLUME-Photo-Camera-v1.1.4-Windows-Installer.zip) · [Manual ZIP](https://github.com/technicallyalex/vholume-photo-camera/releases/download/v1.1.4/VHOLUME-Photo-Camera-v1.1.4-Windows-Manual.zip) · [SHA-256](https://github.com/technicallyalex/vholume-photo-camera/releases/download/v1.1.4/SHA256SUMS.txt) |
| Linux / Proton | [v1.1.4](https://github.com/technicallyalex/vholume-photo-camera/releases/tag/v1.1.4) | [Experimental installer](https://github.com/technicallyalex/vholume-photo-camera/releases/download/v1.1.4/VHOLUME-Photo-Camera-v1.1.4-Linux-Proton.zip) |

[Patch notes](RELEASE-NOTES.md) · [Earlier releases](https://github.com/technicallyalex/vholume-photo-camera/releases)

**Windows:** close the game, extract the installer, and run **Install Photo Camera.cmd**. It finds the Steam installation, installs the bundled UE4SS loader if needed, and backs up a previous mod. Manual installation and rollback are covered in the [guide](GUIDE.md#install-and-switch-back).

**Linux / Proton:** extract the Linux package, run `python3 install-linux.py`, and copy its complete printed launch option into Steam's VHOLUME properties. Python 3.9+ is required. [Linux setup](LINUX.md) covers prefixes, optional native folder choosers, and Flatpak limits.

Photos default to `%LOCALAPPDATA%\VHOLUME\Saved\Screenshots\Windows` on Windows, or the corresponding directory inside the Proton prefix. Change it in **Camera Settings > Photos > Choose Folder**.

## Compatibility

Windows testing used Steam build **27627128** with experimental **UE4SS 4.0.0-83-gbe802251**. The memory fix requires the bundled loader. A brief hitch can still occur during startup or when equipping the camera immediately after loading. A reported level-change crash after extended play remains under investigation. Live Proton capture and shutdown, physical controllers, Steam Input, speaker playback and Lightroom remain unverified for v1.1.4.

## Example photos

<a href="examples/city-16mm.png"><img src="examples/city-16mm.png" alt="VHOLUME cityscape with a wide lens" width="49%"></a> <a href="examples/concrete-85mm.png"><img src="examples/concrete-85mm.png" alt="Black-and-white concrete detail at 85 mm" width="49%"></a>

<a href="examples/portrait-135mm.png"><img src="examples/portrait-135mm.png" alt="Character portrait at 135 mm" width="49%"></a> <a href="examples/photos/stacked-concrete-50mm.png"><img src="examples/photos/stacked-concrete-50mm.png" alt="Stacked concrete detail, 50 mm, Neutral, ISO 100" width="49%"></a>

<a href="examples/photos/sunlit-arch-50mm.png"><img src="examples/photos/sunlit-arch-50mm.png" alt="Sunlit arch, 50 mm, Vivid Color, ISO 320" width="49%"></a> <a href="examples/photos/golden-city-16mm.png"><img src="examples/photos/golden-city-16mm.png" alt="Golden city architecture, 16 mm, Vivid Color, ISO 320" width="49%"></a>

<a href="examples/photos/tower-detail-85mm.png"><img src="examples/photos/tower-detail-85mm.png" alt="Tower detail with soft foreground, 85 mm, Vivid Color, ISO 320" width="49%"></a> <a href="examples/photos/sunlit-alley-50mm.png"><img src="examples/photos/sunlit-alley-50mm.png" alt="Sunlit alley, 50 mm, Vivid Color, ISO 320" width="49%"></a>

<a href="examples/photos/grainy-bridge-50mm.png"><img src="examples/photos/grainy-bridge-50mm.png" alt="Bridge in the mist, 50 mm, ISO 2500" width="49%"></a> <a href="examples/photos/night-tower-blur-16mm.png"><img src="examples/photos/night-tower-blur-16mm.png" alt="Blurred night tower, 16 mm, Crisp B&amp;W, ISO 100" width="49%"></a>

<a href="examples/photos/red-lit-arch-16mm.png"><img src="examples/photos/red-lit-arch-16mm.png" alt="Red-lit arch in the mist, 16 mm, Vivid Slide, ISO 125" width="49%"></a> <a href="examples/photos/misty-courtyard-16mm.png"><img src="examples/photos/misty-courtyard-16mm.png" alt="Misty courtyard, 16 mm, ISO 400" width="49%"></a>

<a href="examples/photos/monochrome-framing-16mm.png"><img src="examples/photos/monochrome-framing-16mm.png" alt="Monochrome architectural framing, 16 mm, Crisp B&amp;W, ISO 400" width="49%"></a> <a href="examples/photos/monochrome-portrait-200mm.png"><img src="examples/photos/monochrome-portrait-200mm.png" alt="Monochrome portrait, 200 mm" width="49%"></a>

## Credits

Camera RAW support was inspired by [NewBarkTownKris](https://github.com/NewBarkTownKris) and their [Denshattack! Photo Camera](https://github.com/NewBarkTownKris/denshattack-photo-camera).

This product includes DNG technology under license by Adobe.
