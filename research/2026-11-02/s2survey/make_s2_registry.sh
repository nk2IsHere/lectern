#!/bin/zsh
# Builds a scratch copy of packages/telltale with an S2 type registry
# (s2_types.g.dart from TTK's minecraft-story-mode-season-2-2017.vdb.json) for
# the survey probes. Nothing in packages/ changes.
# Ambiguous types the S2 vdb doesn't list (nested ::Sample, Tri, Entry...) take
# S1's choice when S1 resolved them, else $S2_PICK ("Type=crchex;...").
# usage: make_s2_registry.sh <worktree> <ttk-clone> <scratch-dir>
set -e
WT=$1 TTK=$2 OUT=$3
rm -rf $OUT/telltale_s2pkg; mkdir -p $OUT/telltale_s2pkg
cp -R $WT/packages/telltale/{lib,tool,pubspec.yaml} $OUT/telltale_s2pkg/
cd $OUT/telltale_s2pkg
python3 - <<'P'
p='tool/gen_meta_types.dart'; s=open(p).read()
s=s.replace("""    } else {
      missing.add('$t (ambiguous""","""    } else if (fallback.containsKey(t) && versions.containsKey(fallback[t])) {
      crc = fallback[t]!;
    } else {
      missing.add('$t (ambiguous""",1)
s=s.replace("""  final byType =""","""  final fallback = <String, int>{
    ...(jsonDecode(File('$ttk/data/versiondb/minecraft-story-mode-2015.vdb.json').readAsStringSync()) as Map)
        .map((k, v) => MapEntry((k as String).replaceAll(' ', ''), v as int)),
  };
  final picks = <String, int>{
    for (final kv in (Platform.environment['S2_PICK'] ?? '').split(';').where((e) => e.contains('=')))
      kv.split('=')[0]: int.parse(kv.split('=')[1], radix: 16),
  };
  final byType =""",1)
s=s.replace("    if (season.containsKey(t)) {","    if (picks.containsKey(t) && versions.containsKey(picks[t])) {\n      crc = picks[t]!;\n    } else if (season.containsKey(t)) {",1)
s=s.replace("  season.keys.forEach(want);","  season.keys.forEach(want);\n  for (final kv in (Platform.environment['S2_PICK'] ?? '').split(';').where((e) => e.contains('='))) {\n    want(kv.split('=')[0]);\n  }",1)
open(p,'w').write(s)
P
dart --packages=$WT/.dart_tool/package_config.json tool/gen_meta_types.dart $TTK 07447b6 minecraft-story-mode-season-2-2017.vdb.json s2
python3 - $WT $OUT <<'P'
import json,sys
wt,out=sys.argv[1:3]
p=json.load(open(wt+'/.dart_tool/package_config.json'))
for x in p['packages']:
    if x['name']=='telltale': x['rootUri']='file://'+out+'/telltale_s2pkg'
    elif not x['rootUri'].startswith('file:'): x['rootUri']='file://'+wt+'/.dart_tool/'+x['rootUri']
json.dump(p,open(out+'/pc_s2.json','w'))
P
