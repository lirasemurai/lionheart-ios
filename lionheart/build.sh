#!/bin/bash
set -euo pipefail
root="$PWD"
test -s private/SLUS_008.92
mkdir -p stage
cd stage
fetch() {
    git init -q "$1"
    git -C "$1" fetch -q --depth=1 "https://github.com/$2.git" "$3"
    git -C "$1" checkout -q --detach FETCH_HEAD
    test "$(git -C "$1" rev-parse HEAD)" = "$3"
}
fetch engine rash-pro/lionheart dd3113be7b22312989c34e4f50d2bda227ae0578
fetch SDL libsdl-org/SDL 5d249570393f7a37e037abf22cd6012a4cc56a71
curl -fsSL --retry 3 https://github.com/KhronosGroup/MoltenVK/releases/download/v1.4.2/MoltenVK-ios.tar -o mvk.tar
echo "b5d947b1660e6e9fed40b9cd2387e160aaab9e80b775c0cef7e14059405178c1  mvk.tar" | shasum -a 256 -c -
tar xf mvk.tar
mvk="$PWD/MoltenVK/MoltenVK"
cd engine
cmake -S tools/assetgen -B native-assets -DCMAKE_BUILD_TYPE=Release
cmake --build native-assets --target assetgen --parallel 3
cmake -S generator -B native -DCMAKE_BUILD_TYPE=Release
cmake --build native --target lionheart-gen --parallel 3
input=("$root/private/SLUS_008.92")
if [[ "${LH_OVERLAYS:-0}" == 1 ]]; then
    cue="$root/private/Disc 1.cue"
    printf '%s\n' 'FILE "disc1.bin" BINARY' '  TRACK 01 MODE2/2352' '    INDEX 01 00:00:00' > "$cue"
    input=(--disc "$cue")
fi
native/lionheart-gen "${input[@]}" --mode fast --timing exact --host-mode precise --shape linked -o generated
if [[ "${LH_OVERLAYS:-0}" == 1 ]]; then
    python3 - generated/manifest.json <<'PYTHON'
import json, sys
with open(sys.argv[1]) as manifest:
    rows = json.load(manifest)["overlays"]
compiled = {row["index"] for row in rows if row["emitted_instructions"] > 0}
if not {2, 25, 26}.issubset(compiled):
    sys.exit("Missing field, battle or world-map code")
PYTHON
fi
cp -R "$root/lionheart" mobile
python3 mobile/port.py
cmake -S . -B phone -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=16.0 -DCMAKE_BUILD_TYPE=Release -DCMAKE_MACOSX_BUNDLE=OFF \
  -DGENERATED_DIR="$PWD/generated" -DMVK="$mvk" -DFF8_FRAME_IDENTITY_LINKED=ON -DFF8_PLAYER=OFF -DFF8_RCHEEVOS=OFF -DFF8_STATE_BRIDGE=OFF \
  -DFF8_MOVIES=OFF -DFF8_VULKAN=ON -DFF8_PGXP=ON -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TEST=OFF \
  -DSDL_VULKAN=ON -DSDL_METAL=ON -DSDL_RENDER_METAL=ON -DCMAKE_POLICY_VERSION_MINIMUM=3.5
cmake --build phone --target ff8 --parallel 3
app=Payload/Lionheart.app
mkdir -p Payload
cp -R phone/Lionheart.app "$app"
cp LICENSE "$app/Lionheart-LICENSE"
cp THIRD_PARTY_NOTICES.md "$app/"
cp ../SDL/LICENSE.txt "$app/SDL-LICENSE"
cp third_party/parallel-psx/COPYING "$app/parallel-psx-COPYING"
cp -R licenses "$app/"
cp third_party/barlow/OFL.txt "$app/licenses/Barlow-OFL.txt"
cp third_party/nlohmann/LICENSE.MIT "$app/licenses/nlohmann-MIT.txt"
cp third_party/imgui/LICENSE.txt "$app/licenses/ImGui-MIT.txt"
cp third_party/spleen/LICENSE "$app/licenses/Spleen-BSD.txt"
sed -n '/^ALTERNATIVE A - MIT License/,/^ALTERNATIVE B/{ /^ALTERNATIVE B/!p; }' third_party/stb/stb_image.h > "$app/licenses/stb-image.txt"
sed -n '/Copyright (c) 2018 Arseny Kapoulkine/,$p' third_party/parallel-psx/volk/volk.h > "$app/licenses/volk.txt"
sed -n '1,/^ \*\//p' third_party/parallel-psx/vulkan/vulkan.cpp > "$app/licenses/Vulkan-helpers.txt"
for notice in stb-image volk Vulkan-helpers; do
  grep -q 'THE SOFTWARE IS PROVIDED' "$app/licenses/$notice.txt"
done
echo 'SDL2 UIKit Vulkan loading was modified for statically linked MoltenVK on iOS.' >> "$app/THIRD_PARTY_NOTICES.md"
cp ../MoltenVK/LICENSE "$app/MoltenVK-LICENSE"
plutil -lint "$app/Info.plist"
test "$(plutil -extract CFBundleExecutable raw "$app/Info.plist")" = Lionheart
lipo "$app/Lionheart" -verify_arch arm64
otool -L "$app/Lionheart"
zip -qry "$root/FF8-unsigned.ipa" Payload
unzip -tq "$root/FF8-unsigned.ipa"
