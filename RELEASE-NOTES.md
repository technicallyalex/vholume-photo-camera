# VHOLUME Photo Camera v1.1.3

Changes since v1.1.2

## Performance

- Optimized the camera model and arm animations.
- Reduced stuttering when equipping the camera, raising the viewfinder and opening Camera Settings.
- Reduced the delay when saving your first photo on Windows.
- Improved performance while saving DNG photos on Windows.

## Bug fixes

- Fixed a memory leak that occurred while moving with the camera equipped.
- Fixed garbled text in Camera Settings after changing levels or resizing the game window.

## Known issues

- Brief stutters can still occur while moving, leaving Camera Settings or equipping the camera immediately after loading.
- We’re investigating reports of a crash when changing levels after extended play.

The memory fix requires the included experimental UE4SS update. See the [upgrade guide](GUIDE.md). Proton support is experimental and hasn’t been tested in-game for this build.
