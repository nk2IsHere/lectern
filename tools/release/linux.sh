#!/usr/bin/env bash
# Builds the Linux release of the player for this computer's CPU on Ubuntu
# 24.04, the system of apps/mcsm_player/tool/linux/Dockerfile: the release
# folder with the mcsm tool, impellerc, the mods and the shader sources,
# packed as a tarball and as an AppImage, each with its SHA-256.
#
#   tools/release/linux.sh [--out=<folder>] [--no-build] [--no-appimage]
#
# --out is the folder of the packages, build/release by default. --no-build
# packs the bundle of the last `prismarine build linux`. The AppImage needs
# $APPIMAGETOOL or appimagetool on PATH. The app's name is PRODUCT_NAME of the
# macOS runner's AppInfo.xcconfig, the executable and the application id those
# of the Linux runner's CMakeLists.txt.
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
app_src=$repo/apps/mcsm_player
out=$repo/build/release
build=1
appimage=1
for a in "$@"; do
  case $a in
    --out=*) out=${a#--out=} ;;
    --no-build) build=0 ;;
    --no-appimage) appimage=0 ;;
    *) echo "linux.sh: unknown argument $a" >&2; exit 64 ;;
  esac
done

cmake_var() { sed -n "s/^set($1 \"\(.*\)\")/\1/p" "$app_src/linux/CMakeLists.txt"; }
name=$(sed -n 's/^PRODUCT_NAME *= *//p' "$app_src/macos/Runner/Configs/AppInfo.xcconfig")
binary=$(cmake_var BINARY_NAME)
app_id=$(cmake_var APPLICATION_ID)
version=$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' "$app_src/pubspec.yaml")
engine=$(sed -n 's/^engine: *//p' "$app_src/prismarine.yaml")
commit=$(git -C "$repo" rev-parse --short=8 HEAD)
case $(uname -m) in
  x86_64) cpu=x64 ;;
  aarch64 | arm64) cpu=arm64 ;;
  *) echo "linux.sh: no release for the CPU $(uname -m)" >&2; exit 1 ;;
esac
work=$repo/build/release-work/linux
rm -rf "$work"
mkdir -p "$work" "$out"
echo "release: $name $version for $cpu at $commit on $engine"

# The player.
cd "$app_src"
if ((build)); then
  prismarine build linux
fi
# The engine's paths, which exist once the build has fetched the engine.
eval "$(prismarine env)"
built=$app_src/build/linux/$cpu/release/bundle
[[ -x $built/$binary ]] || { echo "linux.sh: no $built/$binary; build it with prismarine build linux" >&2; exit 1; }
folder=$work/$name
cp -a "$built" "$folder"

# The mcsm tool with its libraries, impellerc and the includes of its shader
# library, in tools/.
(cd "$repo" && prismarine dart pub get >/dev/null)
(cd "$repo/tools/mcsm" && prismarine dart build cli -t bin/mcsm.dart -o "$work/mcsm")
mkdir -p "$folder/tools"
cp -a "$work/mcsm/bundle/." "$folder/tools/"
cp "$PRISMARINE_IMPELLERC" "$folder/tools/bin/impellerc"
cp -a "$(dirname "$PRISMARINE_IMPELLERC")/shader_lib" "$folder/tools/bin/shader_lib"
# The compiler for the mods that are programs of their own and the kernel file
# of the libraries of Dart and Flutter, which `mcsm mods build` reads.
cp "$(dirname "$PRISMARINE_IMPELLERC")/gen_snapshot" "$folder/tools/bin/gen_snapshot"
cp "$(dirname "$PRISMARINE_IMPELLERC")/flutter_patched_sdk/platform_strong.dill" "$folder/tools/bin/"

# The files that the tools and the player read at run time, at their paths in
# the repository, and bundle.json, which marks the release, in data/.
res=$folder/data
cd "$repo"
for m in mods/*/metadata.yml; do
  d=$(dirname "$m")
  mkdir -p "$res/$d"
  rsync -a --exclude packages --exclude program "$d/" "$res/$d/"
done
rsync -aR packages/mcsm_convert/lib/effects packages/mcsm_look_scene/shaders \
  packages/*/THIRD_PARTY_NOTICES.md packages/mcsm_lua/LICENSE-lua "$res/"
cat > "$res/bundle.json" <<EOF
{"version": "$version", "commit": "$commit", "engine": "$engine", "target": "linux-$cpu"}
EOF
# The mods of Lectern that are programs of their own, with their libraries for
# this CPU.
for m in mods/*/program/lib/main.dart; do
  d=${m%/program/lib/main.dart}
  prismarine dart run tools/mcsm/bin/mcsm.dart mods build "$d" --to="$res/$d" --library="$res"
done
"$folder/tools/bin/mcsm" mods shipped

base=$name-$version-linux-$cpu
tar -C "$work" -czf "$out/$base.tar.gz" "$name"
(cd "$out" && sha256sum "$base.tar.gz" > "$base.tar.gz.sha256")
echo "release: $out/$base.tar.gz, $(du -sh "$folder" | cut -f1) unpacked, $(du -h "$out/$base.tar.gz" | cut -f1) packed"

((appimage)) || exit 0

# The AppImage: the same folder as the AppDir, with the entry point, the
# desktop entry and the icon that appimagetool asks for. The player finds its
# data/ and tools/ beside its executable inside the mounted image.
tool=${APPIMAGETOOL:-$(command -v appimagetool || true)}
[[ -n $tool ]] || { echo "linux.sh: no appimagetool; set APPIMAGETOOL or put it on PATH" >&2; exit 1; }
appdir=$work/AppDir
cp -a "$folder" "$appdir"
cat > "$appdir/AppRun" <<EOF
#!/bin/sh
exec "\$APPDIR/$binary" "\$@"
EOF
chmod +x "$appdir/AppRun"
cat > "$appdir/$app_id.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$name
Comment=Plays Minecraft: Story Mode from your own copies of the games, with a new engine.
Exec=$binary
Icon=$app_id
Categories=Game;
X-AppImage-Version=$version
EOF
cp "$app_src/macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_512.png" "$appdir/$app_id.png"
ln -s "$app_id.png" "$appdir/.DirIcon"
# appimagetool is an AppImage itself. A container has no FUSE to mount it.
APPIMAGE_EXTRACT_AND_RUN=1 ARCH=$(uname -m) "$tool" --no-appstream "$appdir" "$out/$base.AppImage"
(cd "$out" && sha256sum "$base.AppImage" > "$base.AppImage.sha256")
echo "release: $out/$base.AppImage, $(du -h "$out/$base.AppImage" | cut -f1)"
