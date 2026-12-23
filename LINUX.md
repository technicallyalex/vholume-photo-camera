# VHOLUME Photo Camera - Proton

**1.1.2** / Private Proton validation only

The supported Linux use case is the Windows Steam edition of VHOLUME running through **Proton with its default Vulkan-backed renderer**: DXVK for DirectX 11 or VKD3D-Proton for DirectX 12. Use a Vulkan-capable graphics driver supported by your chosen Proton version. WineD3D and standalone Wine are outside the support target. This package does not replace your graphics driver, Proton or its renderers, and does not force a graphics API.

The camera shares the Windows capture implementation and Camera Settings controls: game-resolution photos, PNG, scene-linear EXR, lossless linear DNG, all seven output selections and the eight-photo background RAW queue. Photos fit the current viewport and selected framing. The camera never changes the game's resolution or display mode. Old size and capture-method preferences are ignored; the saved output format is retained.

Python **3.9 or newer** is required. No root access, PowerShell or separately installed .NET runtime is required. This is a private validation candidate, not a new public release or a certified Steam Deck build. See its QA report for actual renderer, levels, format checks and remaining gaps.

## Install

1. Install VHOLUME in Steam and launch it once using Proton, then close it.
2. Extract the Linux ZIP and run `python3 install-linux.py` in that folder. If detection is ambiguous, use `python3 install-linux.py --game-path "/path/to/steamapps/common/VHOLUME"`. `--dry-run` checks without writing game files; `--prefix` selects a custom Proton prefix.
3. Copy the **complete launch option printed by the installer** into Steam > VHOLUME > Properties > General > Launch Options. It looks like:

   ```text
   python3 '/path/to/VHOLUME/VHOLUME/Binaries/Win64/ue4ss/Mods/VHOLUMEPhotoCamera/Proton/bridge.py' %command%
   ```

   The wrapper loads UE4SS and handles native Linux folders and DNG jobs. Integrate existing options with it; retain the complete printed path. Leave Proton's default graphics backend enabled. Remove `PROTON_USE_WINED3D=1` if present. The launcher rejects that explicit override with instructions before starting helpers or the game; it does not rewrite your Steam settings.
4. Press **5** for camera mode, **6 / controller View** for Camera Settings, **right-click / LT** for the finder and **left-click / RT** for a photo.

The installer backs up an existing mod as `PhotoCamera-backup-...` beside `ue4ss/Mods`. Close the game before installing or restoring. To roll back, move the current `VHOLUMEPhotoCamera` out of `Mods`, restore the chosen backup there under that name, and use its matching launch option. Existing UE4SS files and user settings are preserved.

## Photos and native helpers

The default photo location is `<Steam library>/steamapps/compatdata/4131730/pfx/drive_c/users/steamuser/AppData/Local/VHOLUME/Saved/Screenshots/Windows`.

Camera Settings > Photos > Choose Folder uses Zenity or KDialog. Open Folder uses `xdg-open` or `gio`. Selected paths are translated through the active Proton prefix. Flatpak Steam must be able to access the game, photo directory, Python and desktop tools; the installer does not change sandbox permissions.

The native DNG converter is bundled and built from the same C# source as Windows. It uses an eight-photo disk-backed queue, retains each photo's settings, recovers waiting jobs next launch and can finish active conversion after the game closes. Lowering the finder does not cancel queued saves. The launch wrapper must stay enabled for folder actions and new DNG jobs.

EXR and DNG contain rendered linear HDR RGB before film grading and grain. Focus blur, rendered exposure and motion are baked in; these are not sensor-mosaic RAW files. PNG includes the selected film look and grain. HDR data does not guarantee detail that the game's renderer did not produce.

## Feature parity

Capture settings, native sizing, output controls, rendering, exposure, focus, film, motion captures, controls, subjects and the RAW queue are shared with Windows. Only the photo-folder and helper-launch Lua adapters differ. Both packages use the current game resolution and leave display settings unchanged.

Scroll to focus; Shift + wheel gives fine focus, Ctrl + wheel aperture, Alt + wheel shutter and Ctrl + Alt + wheel ISO. Hold R / T / Y / U with the wheel for lens / film / aspect / exposure mode. Controller A / X / B / Y selects autofocus / AF-MF / DOF / Camera Settings. See GUIDE.md for the full layout.

## Verification scope

This package is for validation only. The previous Proton VM had intermittent startup and capture failures, including a startup failure without the mod. That result does not establish the cause of the capture failure. Live exports, scene completeness, clean shutdown and Steam Deck compatibility remain unverified on this revision. Keep the previous working package available for rollback.
