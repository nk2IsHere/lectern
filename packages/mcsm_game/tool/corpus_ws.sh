#!/bin/bash
# corpus_ws.sh: the regression corpus (tool/corpus.dart) on the Linux
# workstation, in the mcsm-linux-player container (usage: --help).
usage() {
  cat <<'EOF'
corpus_ws.sh: the regression corpus (tool/corpus.dart) on the Linux
workstation (ssh $MCSM_WS_HOST, 16 threads), in the mcsm-linux-player
container, under $MCSM_WS_ROOT/corpus. The sim is bit-identical
on Mac and Linux, so fingerprints made on either machine compare.

  corpus_ws.sh sync                       # Mac -> workstation: the live
                                          # slices (no media) and
                                          # $MCSM_DATA/corpus (runs, baseline)
  corpus_ws.sh check <tree> [args…]       # ship <tree>'s HEAD, build, run
                                          # `corpus.dart check` there (args:
                                          # --only, --expect=<local file>,
                                          # --full, --tail…); report back
  corpus_ws.sh baseline <tree> [args…]    # `corpus.dart baseline` (or
  corpus_ws.sh rebaseline <tree> [args…]  # rebaseline --only=…) there, then
                                          # pull the baseline back to the Mac
  corpus_ws.sh record <tree> [args…]      # `corpus.dart record` there, then
                                          # pull the runs back
  corpus_ws.sh snapshots <tree> [args…]   # `corpus.dart snapshots` there
                                          # (the baseline's chunk starts),
                                          # then pull the baseline back
  corpus_ws.sh pull                       # workstation -> Mac: runs, baseline

The check's report lands in $MCSM_DATA/corpus/checks/<name>/report.txt
(and its exit code is the check's). CORPUS_JOBS (default 16) sets the
parallel runs. Nothing here touches the workstation outside
$MCSM_WS_ROOT/corpus; containers are named mcsm-corpus-<pid> and
stopped by `docker stop <name>` only.

The workstation's ssh alias (MCSM_WS_HOST, or CORPUS_WS) and project root
(MCSM_WS_ROOT) come from the environment or the private config
(tools/toolchain/private_env.sh).
EOF
}
case ${1:-} in help | -h | --help) usage; exit 0 ;; esac
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../.." && pwd)
. "$repo/tools/toolchain/private_env.sh"
[[ -n ${CORPUS_WS:-} ]] || mcsm_need MCSM_WS_HOST
mcsm_need MCSM_WS_ROOT
WS=${CORPUS_WS:-$MCSM_WS_HOST}
R=$MCSM_WS_ROOT/corpus
# The data dir: MCSM_DATA, else the nearest data/ with converted slices up
# from this tree (a worktree under data/work finds the repo's data/).
DATA=${MCSM_DATA:-}
d=$repo
while [[ -z $DATA && $d != / ]]; do
  if [[ -d $d/data/converted ]]; then DATA=$d/data
  elif [[ $(basename "$d") == data && -d $d/converted ]]; then DATA=$d
  fi
  d=$(dirname "$d")
done
# prismarine.sh finds the pinned prismarine in the pub cache of the machine,
# which env.sh sets. The env.sh is the one of the checkout that holds $DATA.
# The env.sh of a worktree falls back to the empty pub cache in the data/ of
# the worktree. env.sh is a zsh script. A zsh sources it and prints the value.
envsh=$repo/tools/toolchain/env.sh
if [[ $(basename "${DATA:-.}") == data && -f $(dirname "$DATA")/tools/toolchain/env.sh ]]; then
  envsh=$(dirname "$DATA")/tools/toolchain/env.sh
fi
if command -v zsh >/dev/null; then
  pub=$(MCSM_DATA=$DATA zsh -c 'source "$1" >/dev/null 2>&1; print -r -- "$PUB_CACHE"' _ "$envsh")
  [[ -n $pub ]] && export PUB_CACHE=$pub
fi
set -euo pipefail
ssh_() { ssh -o BatchMode=yes "$WS" "$@"; }

# The container wrapper: dart from the workstation's Flutter SDK, cargo for
# the Lua compiler's build hook, MCSM_DATA=$R/data. The git config in its
# home maps the URL of the prismarine pin to the bare repo that ship fills.
setup() {
  ssh_ "mkdir -p $R/data/converted/s1/slices $R/data/corpus $R/trees $R/home $R/pub-cache
[ -L $R/home/.rustup ] || ln -s /opt/rustup $R/home/.rustup
[ -L $R/home/.cargo ] || ln -s /opt/cargo $R/home/.cargo
cat > $R/indocker.sh <<'EOF'
#!/bin/bash
R=$MCSM_WS_ROOT/corpus
exec docker run --rm -i -v $MCSM_WS_ROOT:$MCSM_WS_ROOT \\
  -e HOME=\$R/home -e PUB_CACHE=\$R/pub-cache -e MCSM_DATA=\$R/data \\
  -e RUSTUP_HOME=/opt/rustup -e CARGO_HOME=/opt/cargo \\
  -e PATH=$MCSM_WS_ROOT/engine/sdk/bin:$MCSM_WS_ROOT/engine/sdk/bin/cache/dart-sdk/bin:/opt/cargo/bin:/usr/local/bin:/usr/bin:/bin \\
  -w \$R --name \"mcsm-corpus-\$\$\" mcsm-linux-player bash -c \"\$*\"
EOF
chmod +x $R/indocker.sh
git config --file $R/home/.gitconfig url.$R/prismarine.git.insteadOf $("$repo/tools/toolchain/prismarine.sh" url)
git config --file $R/home/.gitconfig safe.directory '*'"
}

# The commands that run the corpus program on the workstation are
# prismarine_replay's corpus_remote.sh from the pinned prismarine checkout,
# with this container and the shipping of the tree's prismarine pin. The
# container gets prismarine from the bare repo $R/prismarine.git, which
# receives the commit that the tree pins.
remote() {
  local checkout
  checkout=$("$repo/tools/toolchain/prismarine.sh" checkout)
  CORPUS_HOST=$WS CORPUS_ROOT=$R CORPUS_WRAP=./indocker.sh \
    CORPUS_PACKAGE=packages/mcsm_game CORPUS_LOCAL=$DATA/corpus \
    CORPUS_SHIP='"$TREE/tools/toolchain/prismarine.sh" ship "$CORPUS_HOST" "$CORPUS_ROOT/prismarine.git"' \
    exec "$checkout/packages/prismarine_replay/tool/corpus_remote.sh" "$@"
}

cmd=${1:-}
shift || true
case "$cmd" in
  setup) setup ;;
  sync)
    setup
    rsync -a --delete --exclude='*.ogg' --exclude='*.mp3' --exclude='*.png' \
      "$DATA/converted/s1/slices/"ep10[1-8] "$WS:$R/data/converted/s1/slices/"
    rsync -a "$DATA/corpus/runs" "$DATA/corpus/baseline" "$WS:$R/data/corpus/"
    ;;
  pull)
    rsync -a "$WS:$R/data/corpus/runs" "$WS:$R/data/corpus/baseline" "$DATA/corpus/"
    ;;
  check | baseline | rebaseline | record | snapshots) remote "$cmd" "$@" ;;
  *)
    usage
    exit 2
    ;;
esac
