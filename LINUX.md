# VHOLUME Photo Camera v1.1.2 for Linux / Proton

**Experimental.** This package runs the Windows Steam version of VHOLUME through Proton on x86-64 Linux. It includes UE4SS, the camera mod, a Linux launch wrapper and a native DNG converter.

Use Python 3.9 or newer and a Vulkan-capable driver. Leave Proton’s default DXVK or VKD3D-Proton renderer enabled. The launch wrapper rejects WineD3D. No root access or separate .NET installation is required.

## Install

1. Install VHOLUME in Steam and launch it once using Proton, then close it.
2. Extract the Linux ZIP and run `python3 install-linux.py` in that folder. If detection is ambiguous, use `python3 install-linux.py --game-path "/path/to/steamapps/common/VHOLUME"`. `--dry-run` checks without writing game files; `--prefix` selects a custom Proton prefix.
3. Copy the **complete launch option printed by the installer** into Steam > VHOLUME > Properties > General > Launch Options. The example below shows the format. Use the actual path printed by the installer.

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

## Compatibility

Automated Ubuntu checks cover installation, folder handling, conversion and camera controls. In-game photo exports and shutdown are unverified on Proton and Steam Deck for this version. Earlier virtual machine tests encountered startup and capture failures. Keep a backup of your previous mod and Steam launch options.

[Previous experimental build](https://github.com/technicallyalex/vholume-photo-camera/releases/tag/v1.1.1)
