// The F1 panel's live info: what the game is doing right now — scenes,
// playing chores, agents on stage, Lua threads, dialogs, input, movement.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// One titled list of plain lines.
class InfoSection {
  const InfoSection(this.title, this.lines);
  final String title;
  final List<String> lines;
}

String _f(double v) => v.toStringAsFixed(2);

/// The game's state of [g] as panel sections.
List<InfoSection> gameInfo(GameSession g) {
  final rt = g.runtime;
  final names = _globalFunctions(g.lua.vm.globals);
  return [
    InfoSection('Scenes', [
      for (final s in g.scenes.scenes)
        [
          s.name,
          if (!s.active) 'inactive',
          if (s.active) ...[
            if (s.hidden) 'hidden',
            'prio ${s.renderPriority}',
            '${s.agents.where((a) => a.alive).length} agents',
            't ${_f(s.time)}',
            if (s.timeScale != 1) '×${_f(s.timeScale)}',
            if (s.camera case final c?) 'cam ${c.name}',
          ],
        ].join(' · '),
    ]),
    InfoSection('Chores', [
      for (final c in rt.engine.playing)
        [
          c.data.name,
          '${_f(c.controller.time)}/${_f(c.controller.length)}',
          'prio ${c.controller.priority}',
          if (c.controller.contribution != 1)
            'c ${_f(c.controller.contribution)}',
          if (c.controller.looping) 'loop',
          if (c.controller.paused) 'paused',
          '[${{for (final a in c.agents) a.sceneAgent}.join(', ')}]',
        ].join(' · '),
    ]),
    InfoSection('Agents', [
      for (final s in g.scenes.active)
        for (final a in s.agents)
          if (a.alive)
            [
              a.name,
              if (a.hidden) 'hidden',
              if (rt.world.parentOf(a.name) case final li? when li.attached)
                '→ ${li.agent}',
              s.name,
            ].join(' · '),
    ]),
    InfoSection('Scripts', [
      for (final t in g.lua.sm.threads)
        if (!t.finished) '${_waiting(t)} · ${_where(t.co, names)}',
    ]),
    InfoSection('Dialogs', [
      for (final (id, inst) in g.dlg.instances)
        if (inst.current case final n?)
          [
            n.dlg.dlog,
            n.node.kind.name,
            ?n.node.name.name,
            'ctx $id',
            if (inst.paused) 'paused',
          ].join(' · '),
    ]),
    InfoSection('Choices', _choices(g)),
    InfoSection('Facts', _facts(g)),
    InfoSection('Input', [
      'maps: ${g.input.active.join(', ')}',
      if (g.input.pending.isNotEmpty) 'pending: ${g.input.pending.join(', ')}',
      'cursor ${_f(g.controls.cursor.x)}, ${_f(g.controls.cursor.y)}'
          '${g.controls.cursorHidden ? ' (hidden)' : ''}'
          ' · rollover ${g.controls.rollover?.name ?? '-'}',
      if (g.controls.keysDown.isNotEmpty)
        'keys ${[for (final k in g.controls.keysDown) '0x${k.toRadixString(16)}'].join(' ')}',
    ]),
    InfoSection('Movement', [
      'walk animators: ${g.walkAnimators.length}',
      for (final a in g.pathMovers.keys) 'path mover · ${a.name}',
      for (final a in g.navCams.keys) 'nav cam · ${a.name}',
      for (final t in g.triggers)
        if (t.inside.isNotEmpty)
          'trigger ${t.agent.name} · ${t.inside.map((a) => a.name).join(', ')}',
    ]),
  ];
}

/// What a thread waits on (its blocking flags).
String _waiting(ScriptThread t) {
  final f = t.flags;
  final w = [
    if (f & ScriptThread.sleeping != 0) 'asleep',
    if (f & ScriptThread.sleepWait != 0) 'wait ${_f(t.timer)} s',
    if (f & ScriptThread.controllerWait != 0) 'wait chore',
    if (f & ScriptThread.dlgWait != 0) 'wait dialog',
    if (f & ScriptThread.waitObject != 0) 'wait object',
    if (f & ScriptThread.nextFrameWait != 0) 'next frame',
    if (f & ScriptThread.callbacksWait != 0) 'wait callbacks',
  ];
  return w.isEmpty ? 'each frame' : w.join('+');
}

/// Global functions by value: a thread's entry function has no call-site
/// name, so it is named by the global that holds it.
Map<Object, String> _globalFunctions(LuaTable globals) {
  final out = Map<Object, String>.identity();
  for (var e = globals.next(null); e != null; e = globals.next(e.$1)) {
    if (e.$1 case final String k when e.$2 is LuaFunction) {
      out.putIfAbsent(e.$2!, () => k);
    }
  }
  return out;
}

/// The thread's Lua frames, innermost first: `file:line fn ← …`, the
/// function it was started with last.
String _where(LuaThread co, Map<Object, String> names) {
  final frames = <String>[];
  for (var level = 0; ; level++) {
    final ar = getStackInfo(co, level);
    if (ar == null) break;
    if (ar.what == 'C') continue;
    final fn = ar.name ?? names[ar.func] ?? 'fn@${ar.lineDefined}';
    frames.add('${ar.shortSrc.split('/').last}:${ar.currentLine} $fn');
  }
  if (frames.isEmpty) return '?';
  if (frames.length > 3) frames.replaceRange(2, frames.length - 1, ['…']);
  return frames.join(' ← ');
}

/// The player's picks this run, from the event log: the line said before
/// the offer (the question), then the pick (or the timer's silence), how
/// long it took, and what else was offered.
List<String> _choices(GameSession g) {
  final offers = <Object?, (double, String?, List<Object?>)>{};
  String? said;
  final out = <String>[];
  // The choices a windowed log dropped come first (EventLog.older).
  for (final l in [...g.runtime.log.older, ...g.runtime.log.lines]) {
    switch (l['type']) {
      case 'line_start':
        if (l['text'] case final String text when text.isNotEmpty) {
          said = '${l['speaker'] ?? l['agent'] ?? '?'}: “$text”';
        }
      case 'choices':
        offers[l['instance']] = (
          (l['t'] as num).toDouble(),
          said,
          l['choices'] as List<Object?>,
        );
      case 'choice':
        final (at, question, offer) =
            offers[l['instance']] ?? (0.0, null, const <Object?>[]);
        final i = l['index'] as int;
        final picked = i < offer.length ? offer[i] as Map : const {};
        final timer = l['default'] == true;
        final text = picked['text'] as String?;
        final others = [
          for (final c in offer.cast<Map>())
            if (c['index'] != i)
              if (c['text'] case final String t) t,
        ];
        final t = (l['t'] as num).toDouble();
        out.add(
          [
            '${t.toStringAsFixed(1)} s · ${question ?? '(no line before)'}',
            '→ ${text ?? 'silence'}${timer ? ' (timer)' : ''} · '
                'after ${(t - at).toStringAsFixed(1)} s',
            if (others.isNotEmpty) '  offered: ${others.join(' | ')}',
          ].join('\n'),
        );
    }
  }
  return out;
}

final _symbolFiles = <String, Map<int, String>>{};

/// Symbol names by CRC: every string constant of the slice's Lua scripts
/// (keys Lua names, e.g. LogicSet's), the named Symbols of its dialog flows
/// (rule keys), then its `symbols.json`.
Map<int, String> _symbols(String root) => _symbolFiles.putIfAbsent(root, () {
  final out = <int, String>{};
  int crcOf(String h) =>
      int.parse(h.substring(0, 8), radix: 16) << 32 |
      int.parse(h.substring(8), radix: 16);
  final flows = sliceListing(root, 'flows');
  if (flows.isNotEmpty) {
    final named = RegExp(r'"\$sym": "([0-9a-f]{16})",\s*"name": "([^"]*)"');
    for (final f in flows.whereType<File>()) {
      for (final m in named.allMatches(f.readAsStringSync())) {
        out[crcOf(m[1]!)] = m[2]!;
      }
    }
  }
  final scripts = sliceListing(root, 'scripts');
  if (scripts.isNotEmpty) {
    void walk(LuaProto p) {
      for (final k in p.constants) {
        if (k is String) out[symbolOfLua(k)] = k;
      }
      p.protos.forEach(walk);
    }

    for (final f in scripts.whereType<File>()) {
      if (!f.path.endsWith('.luac')) continue;
      try {
        walk(undumpChunk(f.readAsBytesSync(), f.path));
      } on Object {
        // Not a binary chunk: no names from it.
      }
    }
  }
  final f = File(sliceFile(root, 'symbols.json'));
  if (f.existsSync()) {
    for (final e in (jsonDecode(f.readAsStringSync()) as Map).entries) {
      out[crcOf(e.key as String)] = e.value as String;
    }
  }
  return out;
});

/// The game's stored state: every key of a `logic_*` agent whose value was
/// set this run (owned by its runtime set, not the shipped .prop or the
/// scene file), less the engine's own `Runtime: …` keys.
List<String> _facts(GameSession g) {
  final names = _symbols(g.slice.root);
  final out = <String>[];
  final seen = <String>{};
  for (final s in g.scenes.active) {
    for (final a in s.agents) {
      if (!a.alive || !a.name.startsWith('logic_') || !seen.add(a.name)) {
        continue;
      }
      final set = g.agentProps(a.name);
      final runtime = set.endTarget;
      for (final crc in set.keys()) {
        if (!identical(set.ownerOf(crc), runtime)) continue;
        final key = names[crc] ?? hex64(crc);
        if (key.startsWith('Runtime: ')) continue;
        out.add('${a.name} · $key = ${_value(set.get(crc)?.value)}');
      }
    }
  }
  return out;
}

String _value(Object? v) => switch (v) {
  final double d => d.toStringAsFixed(d == d.roundToDouble() ? 0 : 3),
  {r'$sym': final String h} => h,
  _ => '$v',
};
