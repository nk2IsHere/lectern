#!/bin/zsh
# ws_setup.sh (MCSM_DATA, and the workstation from tools/toolchain/private_env.sh): the Ep201 slice to the workstation's shared slices (once), this agent's tree (HEAD) shipped and
# debug_run built there as an AOT bundle, in the mcsm-linux-player container, under agents/ep201play.
set -eu
. ${0:A:h}/../../../tools/toolchain/private_env.sh
WS=$MCSM_WS_HOST; R=$MCSM_WS_ROOT; A=$R/agents/ep201play
T=$(cd ${0:A:h}/../../.. && pwd)
ssh -o BatchMode=yes $WS "mkdir -p $A/home $A/pub-cache $A/runs; [ -L $A/home/.rustup ] || ln -s /opt/rustup $A/home/.rustup; [ -L $A/home/.cargo ] || ln -s /opt/cargo $A/home/.cargo"
cat <<EOS | ssh -o BatchMode=yes $WS "cat > $A/indocker.sh; chmod +x $A/indocker.sh"
#!/bin/bash
# indocker.sh <name> <cmd>: <cmd> in the mcsm-linux-player container (dart, cargo), as corpus_ws.sh's.
n=\$1; shift
exec docker run --rm -i -v $R:$R -e HOME=$A/home -e PUB_CACHE=$A/pub-cache -e MCSM_DATA=$A/data \\
  -e RUSTUP_HOME=/opt/rustup -e CARGO_HOME=/opt/cargo \\
  -e PATH=$R/engine/sdk/bin:$R/engine/sdk/bin/cache/dart-sdk/bin:/opt/cargo/bin:/usr/local/bin:/usr/bin:/bin \\
  -w $A --name "mcsm-ep201play-\$n" mcsm-linux-player bash -c "\$*"
EOS
if [[ ${SLICE:-1} == 1 ]]; then
  ssh -o BatchMode=yes $WS "mkdir -p $R/shared/slices/ep201"
  rsync -a $MCSM_DATA/converted/s2/slices/ep201/ $WS:$R/shared/slices/ep201/
fi
c=$(git -C $T rev-parse --short=8 HEAD)
git -C $T archive --format=tar --prefix=src-$c/ HEAD | ssh -o BatchMode=yes $WS "cd $A && rm -rf src-$c && tar -xf - 2>/dev/null"
ssh -o BatchMode=yes $WS "cd $A && ./indocker.sh build 'cd src-$c && dart pub get >/dev/null && cd packages/mcsm_game && dart build cli -t tool/debug_run.dart -o $A/bin-$c' > $A/build-$c.log 2>&1; echo build exit \$?; ls $A/bin-$c/bundle/bin"
echo $c > $MCSM_DATA/evidence/ep201play/ws_commit.txt
