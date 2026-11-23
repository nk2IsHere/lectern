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

# Ships <tree>'s committed HEAD to $R/trees/<name> and builds the corpus
# tool there (dart build cli: the AOT binary with the Lua compiler library).
# The container gets prismarine from the bare repo $R/prismarine.git, which
# receives the commit that the tree pins.
ship() {
  local tree=$1 name
  name=$(basename "$tree")-$(git -C "$tree" rev-parse --short=8 HEAD)
  "$tree/tools/toolchain/prismarine.sh" ship "$WS" "$R/prismarine.git" >&2
  if ! ssh_ "test -x $R/trees/$name/bin/bundle/bin/corpus"; then
    git -C "$tree" archive --format=tar --prefix="$name/" HEAD |
      ssh_ "cd $R/trees && rm -rf $name && tar -xf - 2>/dev/null"
    ssh_ "cd $R && ./indocker.sh 'cd trees/$name && dart pub get >/dev/null && cd packages/mcsm_game && dart build cli -t tool/corpus.dart -o $R/trees/$name/bin >/dev/null'" >&2
  fi
  echo "$name"
}

# Runs `corpus.dart <cmd>` from a shipped tree with its binary.
run() {
  local name=$1
  shift
  ssh_ "cd $R && ./indocker.sh 'cd trees/$name/packages/mcsm_game && CORPUS_COMMIT=${name##*-} dart run tool/corpus.dart $* --jobs=${CORPUS_JOBS:-16} --exe=$R/trees/$name/bin/bundle/bin/corpus'"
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
  check)
    tree=$1
    shift
    name=$(ship "$tree")
    args=()
    for a in "$@"; do
      if [[ $a == --expect=* ]]; then
        f=${a#--expect=}
        scp -q "$f" "$WS:$R/data/corpus/expect-$name.txt"
        a=--expect=$R/data/corpus/expect-$name.txt
      fi
      args+=("$a")
    done
    out=checks/$name-$(date +%Y%m%d-%H%M%S)
    set +e
    run "$name" check ${args[@]+"${args[@]}"} --out=$R/data/corpus/$out
    code=$?
    set -e
    mkdir -p "$DATA/corpus/$out"
    rsync -a --exclude='*.fp.gz' "$WS:$R/data/corpus/$out/" "$DATA/corpus/$out/"
    echo "report: $DATA/corpus/$out/report.txt (fingerprints stay on the workstation: $R/data/corpus/$out)"
    exit $code
    ;;
  baseline | rebaseline | record | snapshots)
    tree=$1
    shift
    name=$(ship "$tree")
    run "$name" "$cmd" "$@"
    rsync -a "$WS:$R/data/corpus/runs" "$WS:$R/data/corpus/baseline" "$DATA/corpus/"
    ;;
  *)
    usage
    exit 2
    ;;
esac
