# VHOLUME Photo Camera for Proton

**Experimental Steam Proton build · VHOLUME build 27627128**

The installer preserves your camera settings and key bindings. If you use another UE4SS version, back up your loader and mods before installing.

The supported Linux use case is the Windows Steam edition of VHOLUME running through **Proton with its default Vulkan-backed renderer**: DXVK for DirectX 11 or VKD3D-Proton for DirectX 12. Use a Vulkan-capable graphics driver supported by your chosen Proton version. WineD3D and standalone Wine are outside the support target. This package does not replace your graphics driver, Proton or its renderers, and does not force a graphics API.

The camera shares the Windows capture implementation and Camera Settings controls: game-resolution photos, PNG, scene-linear EXR, lossless linear DNG, all seven output selections and the eight-photo background RAW queue. Photos fit the current viewport and selected framing. The camera never changes the game's resolution or display mode. Old size and capture-method preferences are ignored; the saved output format is retained.

Python **3.9 or newer** is required. No root access, PowerShell or separately installed .NET runtime is required. In-game rendering, exports and shutdown on Proton remain unverified.

## Install

1. Install VHOLUME in Steam and launch it once using Proton, then close it.
2. Extract the Proton ZIP and run `python3 install-linux.py` in that folder. If detection is ambiguous, use `python3 install-linux.py --game-path "/path/to/steamapps/common/VHOLUME"`. `--dry-run` checks without writing game files; `--prefix` selects a custom Proton prefix.
3. Copy the **complete launch option printed by the installer** into Steam > VHOLUME > Properties > General > Launch Options. It looks like:

   ```text
   python3 '/path/to/VHOLUME/VHOLUME/Binaries/Win64/ue4ss/Mods/VHOLUMEPhotoCamera/Proton/bridge.py' %command%
   ```

   The wrapper loads UE4SS and handles native Linux folders and DNG jobs. Integrate existing options with it; retain the complete printed path. Leave Proton's default graphics backend enabled. Remove `PROTON_USE_WINED3D=1` if present. The launcher rejects that explicit override with instructions before starting helpers or the game; it does not rewrite your Steam settings.
4. Enter a level. Press **5** for camera mode, **6** for Camera Settings, **right-click / LT** for the viewfinder and **left-click / RT** for a photo.

## Restore a previous installation

Close VHOLUME. In **VHOLUME/Binaries/Win64/ue4ss**, find the dated **VHOLUME-backup-…** folder. It contains the files replaced during installation.

Move the current **VHOLUMEPhotoCamera** folder out of **ue4ss/Mods** and restore the folder of the same name from the backup. If the backup contains **Loader**, restore its **dwmapi.dll** to **Win64** and its **UE4SS.dll** and **UE4SS-settings.ini** to **Win64/ue4ss** together. Restore your previous Steam launch option.

## Photos and native helpers

The default photo location is `<Steam library>/steamapps/compatdata/4131730/pfx/drive_c/users/steamuser/AppData/Local/VHOLUME/Saved/Screenshots/Windows`.

Camera Settings > Photos > Choose Folder uses Zenity or KDialog. Open Folder uses `xdg-open` or `gio`. Selected paths are translated through the active Proton prefix. Flatpak Steam must be able to access the game, photo directory, Python and desktop tools; the installer does not change sandbox permissions.

The native DNG converter is bundled and built from the same C# source as Windows. It uses an eight-photo disk-backed queue, retains each photo's settings, recovers waiting jobs next launch and can finish active conversion after the game closes. Lowering the finder does not cancel queued saves. The launch wrapper must stay enabled for folder actions and new DNG jobs.

EXR and DNG contain rendered linear HDR RGB before film grading and grain. Focus blur, rendered exposure and motion are baked in; these are not sensor-mosaic RAW files. PNG includes the selected film look and grain. HDR data does not guarantee detail that the game's renderer did not produce.

## Feature parity

Capture settings, native sizing, output controls, rendering, exposure, focus, film, motion captures, controls, subjects and the RAW queue are shared with Windows. The Proton package uses native helpers for folder actions and DNG conversion. Both packages use the current game resolution and leave display settings unchanged.

Scroll to focus; Shift + wheel gives fine focus, Ctrl + wheel aperture, Alt + wheel shutter and Ctrl + Alt + wheel ISO. Hold R / T / Y / U with the wheel for lens / film / aspect / exposure mode. Controller A / X / B / Y selects autofocus / AF-MF / DOF / Camera Settings. See GUIDE.md for the full layout.
