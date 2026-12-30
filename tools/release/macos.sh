#!/bin/zsh
# Builds the macOS release of the player: a universal app with the mcsm tool,
# impellerc, the mods and the shader sources inside, in a .dmg with its
# SHA-256. The app has an ad hoc signature only.
#
#   tools/release/macos.sh [--out=<folder>] [--no-build]
#
# --out is the folder of the .dmg, build/release of the repository by
# default. --no-build packs the app of the last `prismarine build macos
# --universal`. The app's name is PRODUCT_NAME of the macOS runner's
# AppInfo.xcconfig, the one place that sets it. The Dart SDK compiles no
# macOS x64 program on an arm64 Mac: $DART_X64 is the `dart` of an x64 SDK of
# the same version, run under Rosetta. Without it the tools are arm64 only.
set -euo pipefail

repo=${0:A:h:h:h}
app_src=$repo/apps/mcsm_player
out=$repo/build/release
build=1
for a in "$@"; do
  case $a in
    --out=*) out=${a#--out=} ;;
    --no-build) build=0 ;;
    *) print -u2 "macos.sh: unknown argument $a"; exit 64 ;;
  esac
done

name=$(sed -n 's/^PRODUCT_NAME *= *//p' $app_src/macos/Runner/Configs/AppInfo.xcconfig)
version=$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' $app_src/pubspec.yaml)
engine=$(sed -n 's/^engine: *//p' $app_src/prismarine.yaml)
commit=$(git -C $repo rev-parse --short=8 HEAD)
work=$repo/build/release-work/macos
rm -rf $work
mkdir -p $work $out
print "release: $name $version at $commit on $engine"

# The player, universal.
cd $app_src
if (( build )); then
  prismarine build macos --universal
fi
# The engine's paths, which exist once the build has fetched the engine.
eval "$(prismarine env)"
built=$app_src/build/macos/Build/Products/Release/$name.app
[[ -d $built ]] || { print -u2 "macos.sh: no $built; build it with prismarine build macos --universal"; exit 1; }

# The mcsm tool for each CPU in Helpers/<cpu>/, as `dart build cli` lays it
# out, and Helpers/bin/mcsm, which starts the one of the Mac's CPU. lipo does
# not join two Dart programs: the runtime of a joined file finds no snapshot.
(cd $repo && prismarine dart pub get >/dev/null)
cd $repo/tools/mcsm
tools=$work/Helpers
mkdir -p $tools/bin
prismarine dart build cli -t bin/mcsm.dart -o $work/mcsm-arm64
ditto $work/mcsm-arm64/bundle $tools/arm64
target=macos-universal
if [[ -n ${DART_X64:-} ]]; then
  arch -x86_64 $DART_X64 build cli -t bin/mcsm.dart -o $work/mcsm-x64
  ditto $work/mcsm-x64/bundle $tools/x86_64
else
  print "release: no \$DART_X64, the tools are arm64 only and an Intel Mac cannot convert the games"
  target=macos-universal-tools-arm64
fi
cat > $tools/bin/mcsm <<'EOF2'
#!/bin/sh
# Starts the mcsm tool of this Mac's CPU, x86_64 also under Rosetta.
exec "$(cd "$(dirname "$0")/.." && pwd)/$(uname -m)/bin/mcsm" "$@"
EOF2
chmod +x $tools/bin/mcsm

# impellerc of the engine for each CPU and the includes of its shader library.
imp_arm=$PRISMARINE_IMPELLERC
imp_x64=
for c in ${imp_arm:h:h}/host_release/impellerc $PRISMARINE_ENGINE_DIR/macos-x64/src/out/host_release/impellerc; do
  [[ -f $c ]] && { imp_x64=$c; break; }
done
[[ -n $imp_x64 ]] || { print -u2 "macos.sh: no x64 impellerc beside $imp_arm; run prismarine build macos --universal"; exit 1; }
lipo -create $imp_arm $imp_x64 -output $tools/bin/impellerc
cp -R ${imp_arm:h}/shader_lib $tools/bin/shader_lib
# The compilers for the mods that are programs of their own, for each CPU, and
# the kernel file of the libraries of Dart and Flutter, which `mcsm mods build`
# reads.
cp ${imp_arm:h}/universal/gen_snapshot_arm64 $tools/bin/gen_snapshot_arm64
cp ${imp_x64:h}/universal/gen_snapshot_x64 $tools/bin/gen_snapshot_x64
cp ${imp_arm:h}/flutter_patched_sdk/platform_strong.dill $tools/bin/

# The files that the tools and the player read at run time, at their paths in
# the repository, and bundle.json, which marks the release.
res=$work/Resources
mkdir -p $res
cd $repo
for m in mods/*/metadata.yml; do
  rsync -a --exclude packages --exclude program ${m:h}/ $res/${m:h}/
done
rsync -aR packages/mcsm_convert/lib/effects packages/mcsm_look_scene/shaders \
  packages/*/THIRD_PARTY_NOTICES.md packages/mcsm_lua/LICENSE-lua $res/
cat > $res/bundle.json <<EOF
{"version": "$version", "commit": "$commit", "engine": "$engine", "target": "$target"}
EOF
# The mods of Lectern that are programs of their own, with their libraries for
# each CPU.
for m in mods/*/program/lib/main.dart; do
  d=${m%/program/lib/main.dart}
  prismarine dart run tools/mcsm/bin/mcsm.dart mods build $d --to=$res/$d --library=$res \
    --compiler=arm64=$tools/bin/gen_snapshot_arm64 --compiler=x64=$tools/bin/gen_snapshot_x64
done

# The app with its tools and resources, signed again as a whole.
stage=$work/dmg
mkdir -p $stage
ditto $built $stage/$name.app
ditto $tools $stage/$name.app/Contents/Helpers
ditto $res $stage/$name.app/Contents/Resources
codesign --force --deep -s - $stage/$name.app
codesign --verify --deep --strict $stage/$name.app
# The mods' libraries fit the compilers as the signature left them.
$stage/$name.app/Contents/Helpers/bin/mcsm mods shipped
ln -s /Applications $stage/Applications

dmg=$out/$name-$version-macos.dmg
rm -f $dmg
hdiutil create -quiet -volname "$name $version" -srcfolder $stage -fs HFS+ -format UDZO $dmg
(cd $out && shasum -a 256 ${dmg:t} > ${dmg:t}.sha256)
print "release: $dmg, $(du -sh $stage/$name.app | cut -f1) unpacked, $(du -h $dmg | cut -f1) packed"
