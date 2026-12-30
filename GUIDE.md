# VHOLUME Photo Camera Guide

**Version 1.1.4** / Windows · Experimental Linux/Proton build

This version prepares camera assets during level startup. Press **5** to equip the camera and **6** to open Camera Settings. A short pause is possible during first use. When saving DNG photos, wait for the queue to finish before quitting. On Windows, keep PhotoFolder.dll and Photo-Folder.ps1 together in the camera Scripts folder for folder actions and playback.

## Install and switch back

Photo Camera uses **experimental UE4SS 4.0.0-83-gbe802251** with the loader crash dump dialog disabled. Avoid standalone 4.0.0, which crashed during startup in testing. Close VHOLUME and back up your existing Win64 loader and camera before making changes. The game’s Win64 folder is under **VHOLUME/Binaries/Win64** in the Steam game folder. Keep your photos and files in **Saved** in place.

### Windows installer

Extract the Windows Installer ZIP and run **Install Photo Camera.cmd**. The installer detects Steam and saves the previous camera in **ue4ss/PhotoCamera-backup-…**. It upgrades the stock v1.1.2 loader when the previous camera and original loader settings are present and no other mod directories are installed. It backs up the old pair and settings under **ue4ss/PhotoCamera-loader-backup-…**. Reinstalling with the bundled pair keeps existing loader settings.

### Manual upgrade

1. For a shared or customized loader, check that every mod supports this experimental version before proceeding. Keep a separate copy of your entire loader, including its settings and mods. Do not mix versions of the proxy and core DLLs.
2. Move the old **ue4ss/Mods/VHOLUMEPhotoCamera** folder out of **Mods**. For an older loader, back up **dwmapi.dll**, **ue4ss/UE4SS.dll** and **ue4ss/UE4SS-settings.ini** outside the game. Preserve other mods and your key bindings.
3. On Windows, copy the contents of **Loader** from the Manual ZIP into **Win64**, merging the **ue4ss** folder. Copy **ue4ss/Mods/VHOLUMEPhotoCamera** from the same ZIP into **Win64/ue4ss/Mods**. Compare customized settings with the new defaults before reapplying them.
4. For Steam Proton, follow **LINUX.md** instead. If the installer stops for a customized loader, the matching four loader files are in the included UE4SS archive. After backup, extract that archive into **Win64**, then rerun the Linux installer to install the Proton-specific camera.

### Restore a previous version

Close VHOLUME. Move the new camera folder outside **Mods**. Restore the dated camera backup as **ue4ss/Mods/VHOLUMEPhotoCamera**. When rolling back a loader upgrade, restore **dwmapi.dll** to **Win64**, then **UE4SS.dll** and **UE4SS-settings.ini** to **Win64/ue4ss** from the matching loader backup. Restore the previous Steam launch option if you used Proton. Leave other mods and the game’s **Saved** folder intact.

## Optical finder

Press **P** or **RB + Y** to rotate a rectangular frame. The camera turns grip-down for portrait shots and the rear display switches to a single column. In the viewfinder, the eyepiece pulls back briefly as the camera turns. Camera Settings stays level for reading. Close it to see the selected orientation. Square frames have no rotation control.

Press **5** to carry the camera or put it away. **Right-click / LT** raises it through the eyepiece in 0.36 seconds or lowers it in 0.30 seconds. The shutter becomes available once the finder settles. **6 / Camera Settings** brings the rear LCD closer for mouse, keyboard or controller navigation. Press **6** again to return to the previous view, or use **Right-click / LT** to go straight to the finder.

The raised finder reserves space on both sides for camera readouts, including at 16:9. At 1920 x 1080, the 3:2 frame is 1380 x 920 pixels and the 16:9 frame is 1440 x 810 pixels. A thin exposure scale is centered above the image with an amber pointer. The recessed LCD shows mode, shutter, aperture, ISO, and lens, with segmented numerals and shaded glass. Focus lamps sit at the bottom-left beside the LCD. Film and aspect information stay in the left sidebar; focus distance, subject distance, focus controls, and the lens blur multiplier stay in the matching right sidebar. Small muted labels sit above larger values, with controls grouped separately.

Shortcuts appear directly in the labels for their settings and switch with the active input device. Keyboard labels reflect customized bindings. Hold a wheel modifier or controller shoulder button to highlight the settings it adjusts. The Frame card in Camera Settings offers the new Optical reticle alongside Square, Circle, and None.

Toggle the rule-of-thirds guide using **Frame > Thirds Grid** in Camera Settings. In Camera Settings, **LB / RB** move controller focus between buttons and **A** activates the focused button.

Under **Lens > DOF Multiplier**, select **1x**, **2x**, **4x**, or **8x** to exaggerate out-of-focus lens blur. **1x** preserves the baseline. Higher multipliers widen the rendering aperture and allow larger blur kernels while keeping the displayed aperture, exposure, and focus distance unchanged. DOF must be enabled for the multiplier to take effect. The choice saves with the camera settings and works in every exposure mode.

The Frame card offers **21:9 Ultrawide** and **65:24 Panoramic** alongside the existing formats, with matching rotating frame models. Both can rotate into portrait orientation. Captures preserve the selected ratio; wider ratios have shorter frames so the sidebars remain beside the image. The HUD is excluded from saved photos.

## Screenshot folder

In Camera Settings, select **Photos > Choose Folder** to open the platform folder chooser. The chosen folder is checked for write access and saved for future sessions. **Open Folder** opens the current destination in the desktop file manager and confirms that the folder opened. **Reset Folder** restores the game's screenshot directory. Selecting the Photos card with Enter or controller A opens Output Settings; folder actions have their own buttons. Instant photos and motion exposures both use this destination. Canceling the chooser keeps the previous folder.

The Exposure card has a rotating low-poly +/- model. The exposure settings show a short hint for the hovered or focused control, with the selected mode as the default.

## Full-resolution photos and HDR output

Open **Camera Settings > Photos > Output Settings**. Choose **PNG**, **EXR**, **DNG**, or any combination of these formats. PNG includes the selected film simulation and ISO grain. EXR is a 16-bit floating-point linear HDR image before the tone curve, with film grading and artificial grain removed. Focus, aperture, DOF multiplier, exposure, and intentional camera motion remain rendered into the image; those effects cannot be undone as if this were sensor RAW data. A small JSON sidecar records the capture settings.

Use an editor that supports OpenEXR. Interpret the EXR as linear sRGB / Rec.709 primaries with a D65 white point; apply a display transform or tone mapping for viewing. An unprocessed EXR can look different from the PNG. Exposure and highlight adjustments can use values above display white. HDR outputs come directly from the scene render; they are not reconstructed from PNG. [Unreal HDR capture and export](https://dev.epicgames.com/documentation/en-us/unreal-engine/python-api/class/ImageWriteBlueprintLibrary?application_version=5.4)

**DNG** is a losslessly compressed, scene-linear RGB file using the openly documented DNG format. Open it in Lightroom or Photoshop / Camera Raw to use familiar RAW exposure, white-balance, and highlight controls. It includes capture date, aperture, shutter speed, ISO, and focal length. Film simulation and artificial grain are excluded. The converter uses up to four compression workers with a bounded memory queue and fast lossless compression. Files can be slightly larger than earlier previews. The included converter is open source under the MIT license; its source and build instructions are in the manual package's **source/DNG** folder. Windows uses the built-in .NET Framework. Linux/Proton includes a native executable built from the same source; no .NET installation or separate converter download is needed. Use the Linux launch wrapper so the game can communicate with its native helpers.

This is **rendered linear DNG**, not sensor RAW. Focus blur, DOF, motion, and the rendered exposure are already part of its pixels. Its available highlight range comes from the HDR render. A power-of-two normalization recorded in Baseline Exposure preserves all source half-float RGB values in lossless float32 data. Adobe may apply its own initial rendering, so the DNG can look different from the PNG; edit its exposure and tone as needed. PNG retains the selected film look. DNG can be saved alone, with PNG, with EXR, or with both. During conversion the finder shows progress. Once the frame is captured, saving continues when you lower the finder, stow the camera, open Camera Settings, or pause. Lowering the finder still cancels an unfinished exposure. GPU render targets are released before conversion begins. The disk-backed queue is recovered on the next launch if the game closes before saving finishes. Waiting for it to finish is still the quickest way to obtain every final file.

[Adobe DNG specification and tools](https://www.adobe.com/support/downloads/dng/dng_sdk.html). This product includes DNG technology under license by Adobe.

### Background RAW save queue

After a frame has rendered and its source files are on disk, the camera is ready for another exposure while DNG conversion continues. Up to **eight photos** may be saving or waiting. The finder and Camera Settings show progress and the number in the queue. At capacity, the shutter reports **Save queue full**; it does not replace an older photo. PNG/EXR-only photos can still be taken when the RAW queue is full.

One converter runs at a time, using up to four compression workers. Waiting photos retain their own lens, film, ISO, aperture, shutter speed, output folder and format choices. Their GPU render targets are released as soon as the source files are exported. Changing settings for a new photo does not change older photos in the queue. Rendering and source export still take time; this is not an instantaneous burst mode.

Lowering the finder, opening Camera Settings, stowing, and pausing leave queued saves running. An unfinished long exposure can still be canceled. If a conversion fails, the affected unfinished outputs are cleaned up and the following photos continue. A small journal in the game's Saved directory lets completed frames resume after the game closes. Keep the mod and its selected photo folders in place until recovery finishes. Conversions need free disk space for the temporary HDR sources and final outputs.

**Game resolution** is the only capture size on Windows and Linux/Proton. Photos fit within the current game viewport, with its dimensions rotated for portrait orientation. The selected aspect ratio is preserved with small integer rounding, and the exact output dimensions appear in Output Settings. A matching aspect ratio uses the game's complete pixel dimensions. Photos are rendered directly with the selected framing; they are not cropped from a HUD screenshot or enlarged from a smaller image.

The camera never changes the game window, resolution, fullscreen mode or saved video preferences. Old resolution presets and capture-method preferences are ignored; your PNG, EXR and DNG selection is retained. Change resolution in the game's own video settings when you want a different native capture size.

Windows and Linux/Proton use this same capture path and retain all seven output selections and the eight-photo RAW save queue. The Windows build uses the current game resolution. The separate Linux/Proton build still needs in-game capture and shutdown testing.

## Flash and playback

Press **H** or use **Exposure → Flash** to toggle the hotshoe flash. Look for **FLASH** in the finder. Close subjects get the strongest light. The flash fires with the shutter, including during slow exposures.

Select **Photos → Playback** to review the current folder. Use **Left** for newer photos and **Right** for older ones. The newest shot opens first. Playback shows PNG, JPEG and EXR files, preferring PNG for matching pairs. DNG-only shots require an external viewer. Previews load in the background.

See **About** for the installed version, contributors and licenses.

## Exposure

Press **5** for camera mode or **6** for Camera Settings. **6** can open Camera Settings even when the camera is stowed. Controller **View** retains its existing Camera Settings entry. Select **Exposure > Edit Exposure** to change exposure settings.

| Mode | You set | The camera sets |
| --- | --- | --- |
| **Game** | Aperture for depth of field and ISO for grain. Shutter speed is display-only. | VHOLUME sets exposure as usual. |
| **M** | Aperture, shutter speed, and ISO | ISO if Auto ISO is enabled |
| **A** | Aperture and ISO if Auto ISO is off | Shutter speed and optional Auto ISO |
| **S** | Shutter speed and ISO if Auto ISO is off | Aperture and optional Auto ISO |

Game mode is the default. In M, A, and S, a wider aperture, slower shutter, or higher ISO brightens the image. Available settings cover f/1.0 to f/16, 8 seconds to 1/32000 second, and ISO 100 to 6400 in roughly one-third-stop steps. [Unreal Engine exposure documentation](https://dev.epicgames.com/documentation/en-us/unreal-engine/auto-exposure-in-unreal-engine)

Enable **Auto ISO** to set minimum and maximum sensitivity. Aperture Priority prefers the configured minimum shutter speed and can slow down after reaching the ISO ceiling. The viewfinder marks camera-set values **AUTO** and shows exposure error in EV. Film looks set preview and PNG color and tone; EXR and DNG remain ungraded. The actual ISO determines grain strength and size, including with the Neutral look.

### Intentional camera motion

Raise the finder in **M** or **S** and set the shutter to **1/15 s or slower**. **Alt + wheel down** or **LB + D-pad left** slows the shutter. **A** also records motion when it meters a shutter speed in that range.

Press **left-click** or **RT** once, then walk or pan while the finder shows **EXPOSING**. The mod locks focus and exposure at the start and blends scene samples as the camera moves. The completed photo saves in the selected output formats. Lower the finder or stow the camera to cancel an exposure while it is still in progress. Once the exposed frame is saving, these actions leave the save running. Game mode and faster shutter speeds use a single-frame scene render after a short preparation period.

Motion captures keep the selected aspect ratio and fit within the current game resolution. Sample density depends on the game's frame rate. [Unreal Engine scene capture documentation](https://dev.epicgames.com/documentation/en-us/unreal-engine/rendering-components-in-unreal-engine)

## Keyboard and mouse

**5** toggles camera mode without opening Camera Settings. **6** opens Camera Settings or goes back one level. Right-click raises or lowers the finder while using the camera; from Camera Settings it always opens the finder, including when Camera Settings was opened from the raised finder. Left-click takes a photo. Middle-click runs single-shot autofocus. **F** switches AF/MF. **Enter** selects the focused Camera Settings control or uses the selected card. The regular camera shortcuts remain available.

| Hold while scrolling | Adjust |
| --- | --- |
| Nothing | Manual focus |
| **Shift** | Fine manual focus |
| **Ctrl** | Aperture |
| **Alt** | Shutter speed |
| **Ctrl + Alt** | Manual ISO |
| **R** | Lens |
| **U** | Exposure mode |
| **Y** | Frame ratio |
| **T** | Film look |

The wheel chords apply with the finder raised. Change the four letter-key modifiers in **Keybinds > Wheel**. **Ctrl**, **Alt**, and their combination adjust aperture, shutter speed, and ISO. Use either **Shift** key for fine focus. In Camera Settings, **Tab** navigates controls.

A dedicated Enhanced Input context gives camera controls priority while the finder is raised. Movement and mouse-look mappings remain available, including movement remaps. The camera context is removed when the finder lowers, Camera Settings or a game menu opens, the camera is stowed, or the level changes. Held camera keys must be released before their game actions can resume.

**Ctrl** continues to reach the game for sliding while the finder is raised. **Ctrl + wheel** also adjusts aperture. LCD values keep padding around their edges and shrink to fit narrow portrait frames.

## Controller

The layout uses Xbox-style labels. The left stick moves and the right stick aims.

| Input | Action |
| --- | --- |
| **View / LT / RT** | Open Camera Settings or stow / raise or lower finder / take photo |
| **A / X / B / Y** | Single-shot AF / AF or MF / depth of field / Camera Settings |
| **L3** | Toggle slow walk in solo play |
| **D-pad Left/Right / Up / Down** | Previous or next lens / exposure mode / frame ratio |
| **LB + D-pad Left/Right / Up/Down** | Slower or faster shutter / close or open aperture |
| **RB + D-pad Left/Right / Up/Down** | Focus nearer or farther / raise or lower manual ISO |
| **RB + A / B / X / Y** | Hold for fine focus / toggle Auto ISO / next film look / rotate frame |
| **Camera Settings D-pad / A / B** | Navigate or adjust / select / back |
| **Subject placement RT / LT / D-pad Left/Right / Up / X** | Place / finish / rotate / change pose / undo |

The game's normal pause control still opens its menu. Photos use the selected Camera Settings output folder; the Windows default is **%LOCALAPPDATA%\VHOLUME\Saved\Screenshots\Windows**.

## Compatibility and testing

Photo Camera targets the Steam edition with UE4SS **4.0.0-83-gbe802251 (experimental)**. Close the game before updating. For a first check, press **5**, open **6**, select a lens, then right-click to raise the finder and left-click to shoot. Lower the finder to return to the camera. Check that your photo appears in the configured folder.

Physical controllers, Steam Input, sound and live Proton compatibility still need confirmation. A previously reported crash on level changes remains under investigation. Back up saves before testing.

## Credits

Camera RAW support was inspired by [NewBarkTownKris](https://github.com/NewBarkTownKris) and their [Denshattack! Photo Camera](https://github.com/NewBarkTownKris/denshattack-photo-camera).
