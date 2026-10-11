# SP3e2 shadow spike (throwaway)

Per-caster 1024² orthographic depth maps rendered each frame into one r32Float
atlas strip with flutter_scene 0.24.3's internal `ShadowEncoder`, between
`Scene.update` and `Scene.render`, sampled by `assets/materials/spike_receiver.fmat`
(S1 effect-48 occlusion, casters combined by max). The app name is still
`render_proof` (macos project copied from research-sp3/look).

Build: `export PATH=/Volumes/mcsm-toolchain/flutter/bin:$PATH PUB_CACHE=/Volumes/mcsm-toolchain/pub-cache && flutter build macos --release`
Run: `../run.sh 120 --out=../out/x.png --casters=9 --jesse=<rig glb> [--alternate] [--pcf] [--flat] [--recv] [--infotex] [--mode=none] [--bench=60]`
