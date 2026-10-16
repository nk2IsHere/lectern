#!/bin/zsh
# clean-work.sh [--yes] [--slices] [--keep <name>]…: frees disk in data/work,
# where agents keep their build mirrors (mcsm-<name>), git worktrees
# (src-<name>, worktrees of the scratch clone c2-src) and test slices
# (slice-<name>). Without --yes it only lists what it would delete.
#
# Never deleted:
#   mcsm, mcsm-head, head-src  the shared mirror and play.sh's HEAD build
#   c2-src                     the scratch clone (its fix-<name> branches stay
#                              when their worktrees go)
#   oracle-audio, engine       the FMOD oracle bottle, the engine checkout
#   a dir named by --keep, or holding a .in-use file (agents mark the mirror
#   and worktree they work in), or that a running process uses (in its
#   command line or as its working directory)
# Test slices (slice-*) go only with --slices. A worktree with uncommitted
# changes is kept and reported (git worktree remove refuses it).
set -e
source ${0:A:h}/env.sh
work=$MCSM_DATA/work
yes=0 slices=0 keep=(mcsm mcsm-head head-src c2-src oracle-audio engine)
while (( $# )); do
  case $1 in
    --yes) yes=1 ;;
    --slices) slices=1 ;;
    --keep) shift; keep+=($1) ;;
    *) echo "usage: clean-work.sh [--yes] [--slices] [--keep <name>]…"; exit 2 ;;
  esac
  shift
done

# What running processes use: command lines and working directories.
procs=$(ps -axo command)
cwds=$(lsof -a -d cwd -Fn 2>/dev/null | sed -n 's/^n//p')
in_use() {
  local d=$work/$1
  [[ -e $d/.in-use ]] && return 0
  [[ $procs == *$d/* || $procs == *$d\ * || $procs == *$d ]] && return 0
  print -r -- $cwds | grep -q -e "^$d\$" -e "^$d/" && return 0
  return 1
}

df_before=$(df -k $work | awk 'NR==2 {print $4}')
for d in $work/*(N/); do
  n=${d:t}
  (( ${keep[(Ie)$n]} )) && continue
  case $n in
    mcsm-*|src-*) ;;
    slice-*) (( slices )) || { echo "keep  $n (test slice; --slices deletes it)"; continue } ;;
    *) echo "skip  $n (not an agent dir)"; continue ;;
  esac
  if in_use $n; then echo "keep  $n (in use)"; continue; fi
  size=$(du -sh $d 2>/dev/null | cut -f1)
  if (( ! yes )); then echo "would delete  $n ($size)"; continue; fi
  if [[ $n == src-* ]] && git -C $work/c2-src worktree list --porcelain | grep -qx "worktree $d"; then
    if git -C $work/c2-src worktree remove $d 2>/dev/null; then
      echo "deleted  $n ($size; its branch stays in c2-src)"
    else
      echo "keep  $n (uncommitted changes; commit or remove them, then rerun)"
    fi
  else
    rm -rf $d && echo "deleted  $n ($size)"
  fi
done
(( yes )) && git -C $work/c2-src worktree prune
df_after=$(df -k $work | awk 'NR==2 {print $4}')
if (( yes )); then
  echo "free: $(( df_before / 1048576 )) GB → $(( df_after / 1048576 )) GB"
else
  echo "free: $(( df_before / 1048576 )) GB (dry run; --yes deletes; APFS clones share blocks, so sizes overlap)"
fi
