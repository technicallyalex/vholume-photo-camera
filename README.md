# VHOLUME Photo Camera

<img src="art/branding/vholume-photo-camera-logo.webp" width="96" height="96" alt="VHOLUME Photo Camera viewfinder logo">

Equip a camera in VHOLUME, frame a shot in the live viewfinder and review it on the camera’s rear screen. Choose from eight lenses, eleven film looks and seven aspect ratios. Save a finished photo or export a file for editing.

![The handheld camera with its hotshoe flash and rear display in Conapt](examples/v1.1.4/handheld-camera.png)

## Downloads and installation

Choose the installer for your platform. Run it again to update Photo Camera.

For the Steam edition of VHOLUME, build **27627128**. The mod uses the bundled experimental **UE4SS 4.0.0-83-gbe802251**. If you already use UE4SS, back up your loader and mods before installing. Check compatibility before replacing a shared loader.

| Platform | Download |
| --- | --- |
| Windows | [VHOLUME-Installer.exe](https://github.com/technicallyalex/vholume-photo-camera/releases/download/v1.1.5/VHOLUME-Installer.exe) |
| Linux / Proton | [Experimental Proton ZIP](https://github.com/technicallyalex/vholume-photo-camera/releases/download/v1.1.5/VHOLUME-Linux-Proton.zip) |

[v1.1.5 release notes](RELEASE-NOTES.md) · [Checksums](https://github.com/technicallyalex/vholume-photo-camera/releases/download/v1.1.5/SHA256SUMS.txt) · [Earlier releases](https://github.com/technicallyalex/vholume-photo-camera/releases)

### Windows

1. Close VHOLUME and open **VHOLUME-Installer.exe**.
2. Check the detected Steam folder. If necessary, use **Browse** to select the folder shown by **Steam > VHOLUME > Manage > Browse local files**.
3. Select **Install Photo Camera**. The installer backs up previous mod files in **VHOLUME/Binaries/Win64/ue4ss**.

[Installation, updates and rollback](GUIDE.md#install-and-switch-back)

### Linux with Proton

1. Install Python 3.9 or newer. Launch VHOLUME once through Steam Proton, then close it.
2. Extract the Linux ZIP and run `python3 install-linux.py` in that folder.
3. Paste the complete launch option printed by the installer into **Steam > VHOLUME > Properties > General > Launch Options**. Keep Proton’s default Vulkan renderer enabled.

[Proton setup and troubleshooting](LINUX.md)

## The handheld camera

The player carries the camera in a custom right hand. The arm moves with your stride, leans into wall runs and steadies during slides. Raise the camera to bring the live viewfinder into full screen.

## Take your first photo

1. Press **5** to equip the camera. You can also press **6** to open **Camera Settings** while the camera is stowed.
2. **Right-click** to raise the viewfinder. Frame your shot and **middle-click** to focus.
3. **Left-click** to take the photo once the viewfinder settles. The saved image excludes the HUD.
4. Press **6** to open **Camera Settings**, then select **Photos > Playback**. The newest photo opens first. Press **Right** for older photos and **Left** for newer ones.
5. Select **Photos > Open Folder** to find the files. On Windows, the default folder is `%LOCALAPPDATA%\VHOLUME\Saved\Screenshots\Windows`. Use **Choose Folder** to change it.

![The 35 mm viewfinder with the flash indicator, focus distance and exposure controls](examples/v1.1.4/viewfinder.png)

## Default controls

| Action | Keyboard and mouse | Controller |
| --- | --- | --- |
| Equip or stow camera | **5** | **View** opens settings or stows the camera |
| Camera Settings | **6** | **Y** while using the camera |
| Raise or lower viewfinder | **Right-click** | **LT** |
| Take a photo | **Left-click** | **RT** |
| Single-shot autofocus | **Middle-click** | **A** |
| Switch auto and manual focus | **F** | **X** |
| Toggle depth of field | **B** | **B** |
| Change lens | `[` or `]` | **D-pad Left / Right** |
| Rotate a rectangular frame | **P** | **RB + Y** |
| Toggle flash | **H** | **Exposure > Flash** |
| Slow walk in solo play | **V** | **L3** |

With the viewfinder raised, scroll to adjust the selected setting. Hold a modifier to see which value it controls.

| Mouse wheel | Adjusts |
| --- | --- |
| Wheel / Shift + wheel | Manual focus / fine focus |
| Ctrl + wheel / Alt + wheel | Aperture / shutter speed |
| Ctrl + Alt + wheel | Manual ISO |
| R / T / Y / U + wheel | Lens / film / aspect ratio / exposure mode |

Change bindings in **Camera Settings > Keybinds**. The viewfinder shows shortcuts for your active input device. [Full keyboard and controller layouts](GUIDE.md#keyboard-and-mouse)

## Framing and focus

Use **Lens** to choose **16, 24, 35, 50, 85, 135, 200 or 600 mm**. For a softer background, enable depth of field and raise **Lens > DOF Multiplier**. The multiplier changes blur independently of exposure.

Choose **3:2**, **4:3**, **1:1**, **16:9**, **5:4**, **21:9** or **65:24** in **Frame**. Press **P** to turn the camera for a portrait shot. The square frame stays fixed. **Thirds Grid** adds a composition guide. **Reticle** changes the center markings. The eyepiece shows a live preview. Raise the camera to expand it into the full viewfinder.

<a href="examples/v1.1.4/portrait-camera.png"><img src="examples/v1.1.4/portrait-camera.png" width="49%" alt="The handheld camera rotated into portrait orientation"></a> <a href="examples/v1.1.4/portrait-finder.png"><img src="examples/v1.1.4/portrait-finder.png" width="49%" alt="The same view framed vertically in the 35 mm viewfinder"></a>

![Camera Settings showing the Frame tab with aspect ratio, portrait, reticle and thirds grid controls](examples/v1.1.4/frame.png)

## Exposure and motion

**Game** uses VHOLUME’s automatic exposure. In this mode, aperture controls depth of field and ISO controls grain. In **Manual**, **Aperture Priority** and **Shutter Priority**, you can change how the camera meters the scene. The viewfinder marks automatic values with **AUTO**. Choose a film look in **Film** to change the preview and PNG colors.

For motion trails, choose **Manual** or **Shutter Priority**, set the shutter to **1/15 second or slower** and take a photo. Pan or move while **EXPOSING** appears. Lowering the viewfinder cancels an unfinished exposure.

<a href="examples/v1.1.4/lens.png"><img src="examples/v1.1.4/lens.png" width="49%" alt="Lens settings for the 35 mm lens"></a> <a href="examples/v1.1.4/exposure.png"><img src="examples/v1.1.4/exposure.png" width="49%" alt="Exposure settings with the flash enabled"></a>

[Exposure modes and Auto ISO](GUIDE.md#exposure) · [Long exposures](GUIDE.md#intentional-camera-motion)

## Flash and subjects

Press **H** to toggle the hotshoe flash. Look for **FLASH** in the viewfinder. The effect is strongest at close range. Each pair shows the same scene with ambient light on the left and flash on the right.

<a href="examples/v1.1.4/portrait-flash-off.png"><img src="examples/v1.1.4/portrait-flash-off.png" width="49%" alt="Portrait with ambient light"></a> <a href="examples/v1.1.4/portrait-flash-on.png"><img src="examples/v1.1.4/portrait-flash-on.png" width="49%" alt="The same portrait with flash"></a>

<a href="examples/v1.1.4/room-flash-off.png"><img src="examples/v1.1.4/room-flash-off.png" width="49%" alt="Conapt interior with ambient light"></a> <a href="examples/v1.1.4/room-flash-on.png"><img src="examples/v1.1.4/room-flash-on.png" width="49%" alt="The same interior with flash"></a>

Press **G** to place a subject. Use **Z** and **X** to turn it, **C** to cycle poses and **Left-click** to place it. **Backspace** undoes the last placement.

## Photo formats and playback

Select **Camera Settings > Photos > Output Format**. Use **Prev** and **Next** to choose any combination of PNG, EXR and DNG. Photos fit the current game resolution and the selected aspect ratio. Change the game’s video settings to change the capture size.

| Format | What it saves |
| --- | --- |
| PNG | The finished film look and ISO-based grain |
| EXR | Scene-linear HDR RGB before the film look and artificial grain |
| DNG | Lossless linear HDR RGB with ISO, aperture, shutter, focal length and capture-time metadata |

**Playback** shows PNG, JPEG, EXR and DNG. DNG files include a JPEG preview for in-game review. Up to eight DNG photos can wait for conversion. Check the save indicator before quitting.

![The Photos tab with Playback, output format and photo folder controls](examples/v1.1.4/photos.png)

![Playback on the rear screen with Newer and Older controls](examples/v1.1.4/playback.png)

[Photo formats and editing](GUIDE.md#full-resolution-photos-and-hdr-output)

## Troubleshooting and known issues

- **No photo in Playback** — Check **Photos > Open Folder** for the file. For DNGs, Playback uses the embedded preview.
- **Shutter unavailable** — Wait for the camera to finish raising. If the DNG queue is full, wait for a save to finish or switch to PNG or EXR.
- **Brief pause on first use** — The game may hitch when loading the camera or equipping it immediately after a level loads.
- **Level changes** — A crash reported after extended play remains under investigation.
- **Proton** — In-game rendering, saving and shutdown remain unverified on Linux and Steam Deck.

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
