#!/bin/bash
# findagent.sh <agent name> [start [length]] : the live Agent objects with that name (name < 16 chars: stored inline
# at agent+0x28 with size +0x38 and capacity 15 at +0x3c; the Agent vtable), with the node (+0x50), the parent node
# (node+0x64) and the parent's global translation (node+0x4c).
D=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
printf '.foreach (hh { s -[1]a %s L?%s "%s" }) { .if ((dwo(${hh}+0x10)==0n%d) & (dwo(${hh}+0x14)==0xf) & (dwo(${hh}-0x28)=={{agent_vtable}})) { r $t1=poi(${hh}+0x28); .printf "AGENT %%p node=%%p parent=%%p\\n", ${hh}-0x28, @$t1, poi(@$t1+0x64); .if (poi(@$t1+0x64) > 0x10000) { df poi(@$t1+0x64)+0x4c L3 } } }\nq\n' "${2:-00100000}" "${3:-7fe00000}" "$1" "${#1}" > $t/findagent.cdb
"$D/peek.sh" $t/findagent.cdb | grep -a -A1 "^AGENT"
rm -rf $t
