# VHOLUME Photo Camera v1.1.2 — Windows Patch Notes

The latest update to VHOLUME Photo Camera overhauls the mod’s menus. Players can now view and adjust all camera settings directly on the rear screen of a new handheld camera.

Changes since v1.1.1

## First-person camera

- Added a handheld camera with an articulated right arm and hand, including animations for equipping, raising, lowering and stowing the camera.
- Added movement animations for walking, sprinting, jumping, landing and wall running. Arm swing scales with movement speed, and the camera shifts to the right during sprints.
- In portrait mode, the arm and camera rotate 90 degrees and the rear display switches to a vertical layout.

## Live viewfinder

- Added a live preview inside the eyepiece. It shows the selected lens and framing without the viewfinder HUD.
- Raising the camera brings the eyepiece into full view. The HUD appears as the camera reaches eye level.
- Movement gradually blurs the camera body while the eyepiece stays in focus. Blur strength scales with speed, including during jumps and wall runs.

## Camera Settings

- Renamed **Photo Studio** to **Camera Settings** and moved the menu to the camera’s rear display.
- The rear display shows the current lens, framing, film stock and control shortcuts.
- Opening Camera Settings brings the display closer and keeps the menu upright in both landscape and portrait mode.

## Rendering and photo capture

- Reduced bright halos around out-of-focus foreground objects.
- Moved PNG and EXR encoding to background threads to reduce stutter during capture.
- **Photos now use the current game resolution.** Removed custom resolution presets, including 6K and 8K, and the option to temporarily switch the game’s resolution for a shot.
- Saved output format preferences carry over from v1.1.1. Previous resolution overrides no longer apply.

## Known issues

- A crash has been reported when switching levels after extended play. The cause remains under investigation.
