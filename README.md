# Lionheart iOS

Experimental UIKit and Game Controller interface for [Lionheart](https://github.com/rash-pro/lionheart), targeting iOS 16+ on ARM64. Includes touch controls, gamepad detection, a pause menu, ten state slots and Vulkan presentation through MoltenVK. The software renderer is available as a fallback.

## Local build

Use a fresh checkout on a Mac with Xcode, the iPhoneOS SDK, CMake and Python 3. Supply your own USA Disc 1 executable at `private/SLUS_008.92`. Run `bash lionheart/build.sh` from the repository root. The script downloads pinned dependencies and creates `FF8-unsigned.ipa`. Keep the resulting IPA and stage directory private because they contain translated code. Sign the app for your device before installation.

Launch once, then put your own single-track USA disc images in Files → Lionheart → disc. Start with disc1.cue and its matching BIN. The app also accepts raw 2352-byte disc1.bin files. Use Menu or L3 + R3 to open settings. Keep regular in-game saves.

## CI

Run `bash ci-test.sh` to exercise destination and input checks against a mock GitHub CLI. The manual workflow defaults to a toolchain check and dummy transfers. Only the owner can request the private build on main. Keep the ios-build environment restricted to main and review changes before running. Never expose credentials to pull requests. The release step checks destination visibility. Keep that repository private permanently.

## Credits

The build fetches Lionheart (MIT, see LICENSE.lionheart), SDL2 (zlib) and MoltenVK (Apache-2.0) and includes dependency notices in the app. See Lionheart's third-party notices for bundled components including parallel-psx. This source tree contains no retail executable, disc data or prebuilt game.

### Experimental Disc 1 build

Keep the original USA Disc 1 raw image in the private repository only.
Attach it as `disc1.bin` to a private repository release tagged `lionheart-inputs`.
Select both **Build with private input** and **Include private USA Disc 1 overlays**
in the manual workflow. The runner checks the image digest, generates linked
code from the disc and requires emitted field, battle and world-map instructions.
Leave overlays unchecked for the existing executable-only build.
No performance improvement has been measured.
