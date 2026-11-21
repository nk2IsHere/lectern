part of 'slice_walk.dart';

/// Every quoted string literal in a dialog's script and visibility texts
/// (`mScriptText`, `mScriptVisCond`), anywhere in its tree.
Iterable<String> dlogScriptLiterals(Object? root) sync* {
  final literal = RegExp(
    '"([^"\\\\]*)"'
    r"|'([^'\\]*)'",
  );
  final texts = <String>[];
  void visit(Object? v) {
    switch (v) {
      case final MetaObject o:
        for (final MapEntry(:key, :value) in o.fields.entries) {
          if ((key == 'mScriptText' || key == 'mScriptVisCond') &&
              value is String) {
            texts.add(value);
          } else {
            visit(value);
          }
        }
        o.extra.values.forEach(visit);
      case final List l:
        l.forEach(visit);
      case final MetaMap m:
        for (final (k, val) in m.entries) {
          visit(k);
          visit(val);
        }
    }
  }

  visit(root);
  for (final t in texts) {
    for (final m in literal.allMatches(t)) {
      yield m[1] ?? m[2]!;
    }
  }
}

/// The String values of a dialog's object user props (`DlgObjectProps`'
/// `user` set), which Lua reads by DlgGetObjUserPropsValue: SeasonStats.lua
/// takes each character's "Category Animation" from ui_season.dlog and plays
/// it (docs/formats/telltale/engine-api/dialog.md "User props of an
/// object").
Iterable<String> dlogUserPropStrings(Object? root) sync* {
  final out = <String>[];
  void strings(MetaPropertySet p) {
    for (final g in p.groups) {
      for (final (_, v) in g.entries) {
        if (v is String && v.isNotEmpty) out.add(v);
      }
    }
    final e = p.embedded;
    if (e != null) strings(e);
  }

  void visit(Object? v) {
    switch (v) {
      case final MetaObject o:
        if (o.type == 'DlgObjectProps' && o.extra['user'] is MetaPropertySet) {
          strings(o.extra['user']! as MetaPropertySet);
        }
        o.fields.values.forEach(visit);
        o.extra.values.forEach(visit);
      case final List l:
        l.forEach(visit);
      case final MetaMap m:
        for (final (k, val) in m.entries) {
          visit(k);
          visit(val);
        }
    }
  }

  visit(root);
  yield* out;
}

/// Every quoted string literal in [root]'s keyframed String values (a
/// chore's `Script - Command` track holds Lua the chore runs at its keys,
/// e.g. Ep103 `cs_suitUpRightGlove_1`'s `AgentSetProperty("Jesse",
/// "skM1_jesse - Texture", PlayerChoice_GetTexture("skM1_jesseEnderman_oneGlove"))`).
Iterable<String> choreScriptLiterals(Object? root) sync* {
  final literal = RegExp(
    '"([^"\\\\]*)"'
    r"|'([^'\\]*)'",
  );
  final texts = <String>[];
  void visit(Object? v) {
    switch (v) {
      case final MetaObject o:
        if (o.type == 'KeyframedValue<String>') {
          for (final s in (o['mSamples'] as List? ?? const [])) {
            final text = s is MetaObject ? s['mValue'] : null;
            if (text is String && text.contains('(')) texts.add(text);
          }
        }
        o.fields.values.forEach(visit);
        o.extra.values.forEach(visit);
      case final List l:
        l.forEach(visit);
      case final MetaMap m:
        for (final (k, val) in m.entries) {
          visit(k);
          visit(val);
        }
    }
  }

  visit(root);
  for (final t in texts) {
    for (final m in literal.allMatches(t)) {
      yield m[1] ?? m[2]!;
    }
  }
}

/// Every `LogicGroup::LogicItem` of a dialog's rules (a `LogicGroup`'s
/// `mItems`, agent name → item) with its property set: the values the rule
/// tests or sets on that agent.
List<(String, MetaPropertySet)> _logicItemProps(MetaObject dlog) {
  final out = <(String, MetaPropertySet)>[];
  void walk(Object? v) {
    switch (v) {
      case final MetaObject o:
        if (o.type == 'LogicGroup' && o['mItems'] is MetaMap) {
          for (final (k, item) in (o['mItems'] as MetaMap).entries) {
            if (k is! String || item is! MetaObject) continue;
            if (item['Baseclass_PropertySet'] case final MetaPropertySet ps) {
              out.add((k, ps));
            }
          }
        }
        o.fields.values.forEach(walk);
        o.extra.values.forEach(walk);
      case final List l:
        l.forEach(walk);
      case final MetaMap m:
        for (final (_, x) in m.entries) {
          walk(x);
        }
    }
  }

  walk(dlog);
  return out;
}

/// The animation and chore handles (name CRCs) of the
/// `KeyframedValue<AnimOrChore>` samples in a control animation.
Set<int> _animOrChoreKeys(Object? animation) {
  final out = <int>{};
  void walk(Object? v) {
    switch (v) {
      case final MetaObject o:
        if (o.type == 'KeyframedValue<AnimOrChore>') {
          for (final s in (o['mSamples'] as List? ?? const [])) {
            final value = s is MetaObject ? s['mValue'] : null;
            if (value is! MetaObject) continue;
            for (final h in [value['mhAnim'], value['mhChore']]) {
              final crc = switch (h) {
                final MetaHandleBase b => b.crc,
                final MetaHandle b => b.crc,
                _ => 0,
              };
              if (crc != 0) out.add(crc);
            }
          }
          return;
        }
        o.fields.values.forEach(walk);
        o.extra.values.forEach(walk);
      case final List l:
        l.forEach(walk);
    }
  }

  walk(animation);
  return out;
}

/// The Style component's guide keys (see formats/telltale/engine-api/
/// walking.md "Style idles").
final _styleGuideKeys = {
  crc64OfName('Style Guide'),
  for (var i = 2; i <= 5; i++) crc64OfName('Style Guide$i'),
};

/// The style guides [root] names: "Style Guide"…"Style Guide5" values in
/// keyframed String tracks (chores) and property sets (props); each is
/// `<value>.style`.
Set<String> styleGuideNames(Object? root) {
  final out = <String>{};
  void walk(Object? v) {
    switch (v) {
      case final MetaObject o:
        if (o.type.startsWith('KeyframedValue<')) {
          final base =
              (o['Baseclass_AnimatedValueInterface<T>']
                  as MetaObject?)?['Baseclass_AnimationValueInterfaceBase'];
          final name = base is MetaObject ? base['mName'] : null;
          if (name is MetaSymbol && _styleGuideKeys.contains(name.crc)) {
            for (final s in (o['mSamples'] as List? ?? const [])) {
              final g = s is MetaObject ? s['mValue'] : null;
              if (g is String && g.isNotEmpty) out.add(g);
            }
          }
        }
        o.fields.values.forEach(walk);
        o.extra.values.forEach(walk);
      case final MetaPropertySet p:
        for (final g in p.groups) {
          for (final (k, val) in g.entries) {
            if (_styleGuideKeys.contains(k) &&
                val is String &&
                val.isNotEmpty) {
              out.add(val);
            }
            walk(val);
          }
        }
        walk(p.embedded);
      case final List l:
        l.forEach(walk);
      case final MetaMap m:
        for (final (a, b) in m.entries) {
          walk(a);
          walk(b);
        }
    }
  }

  walk(root);
  return out;
}

final _textureOverridesKey = crc64OfName('Render Texture Overrides');

/// The textures [root]'s "Render Texture Overrides" values name
/// (`Map<String, String>`: texture → replacement texture file, both by name;
/// the setter loads the replacement by that name and swaps it into each
/// texture instance of the key's name, an empty value hides it; see
/// formats/telltale/visual/materials.md "Shader texture overrides").
/// TownFair's clouds take `tile_cloudsTownFairNight.d3dtx` this way.
Set<String> textureOverrideNames(Object? root) {
  final out = <String>{};
  void walk(Object? v) {
    switch (v) {
      case final MetaObject o:
        o.fields.values.forEach(walk);
        o.extra.values.forEach(walk);
      case final MetaPropertySet p:
        for (final g in p.groups) {
          for (final (k, val) in g.entries) {
            if (k == _textureOverridesKey && val is MetaMap) {
              for (final (_, to) in val.entries) {
                if (to is String && to.isNotEmpty) out.add(to);
              }
            }
            walk(val);
          }
        }
        walk(p.embedded);
      case final List l:
        l.forEach(walk);
      case final MetaMap m:
        for (final (a, b) in m.entries) {
          walk(a);
          walk(b);
        }
    }
  }

  walk(root);
  return out;
}

/// The textures [root]'s T3Texture chore values swap in by name: every
/// sample of a `KeyframedValue<String>` of value kind 0x16 (mFlags' top
/// byte; the render object's texture slot +0x34, which loads the sample's
/// name and swaps it into the instance; see formats/telltale/visual/
/// materials.md "T3Texture chore resources"). Ep107/108
/// PAMA's faces (`obj_screenBadlandsTown_<mood>.d3dtx`) are named only so.
Set<String> choreTextureNames(Object? root) {
  final out = <String>{};
  void walk(Object? v) {
    switch (v) {
      case final MetaObject o:
        if (o.type == 'KeyframedValue<String>') {
          final base =
              (o['Baseclass_AnimatedValueInterface<T>']
                      as MetaObject?)?['Baseclass_AnimationValueInterfaceBase']
                  as MetaObject?;
          final flags = base?['mFlags'];
          if (flags is int && (flags >>> 24) & 0xff == 0x16) {
            for (final smp in (o['mSamples'] as List?) ?? const []) {
              if (smp case MetaObject(
                fields: {'mValue': final String n},
              ) when n.isNotEmpty) {
                out.add(n);
              }
            }
          }
        }
        o.fields.values.forEach(walk);
        o.extra.values.forEach(walk);
      case final MetaPropertySet p:
        for (final g in p.groups) {
          for (final (_, val) in g.entries) {
            walk(val);
          }
        }
        walk(p.embedded);
      case final List l:
        l.forEach(walk);
      case final MetaMap m:
        for (final (a, b) in m.entries) {
          walk(a);
          walk(b);
        }
    }
  }

  walk(root);
  return out;
}

/// The textures a language DB's lines name in Text2 image markup
/// (`<name.d3dtx:dy>`, or `<name:dy>` without the extension, as S2's
/// keyboard glyphs are written; see formats/telltale/visual/text.md "Inline
/// images"), each with its `.d3dtx`.
Set<String> landbTextImages(MetaObject landb) {
  final out = <String>{};
  final map = landb['mLanguageResources'];
  if (map is! MetaMap) return out;
  // Text2 reads everything between `<` and `>` as an image, its name up to
  // the last colon (text_layout.dart).
  final re = RegExp(r'<([^<>]+)>');
  void scan(Object? o) {
    if (o is String) {
      for (final m in re.allMatches(o)) {
        final body = m.group(1)!;
        final colon = body.lastIndexOf(':');
        final name = (colon < 0 ? body : body.substring(0, colon)).trim();
        if (name.isEmpty) continue;
        out.add(name.contains('.') ? name : '$name.d3dtx');
      }
    } else if (o is MetaObject) {
      o.fields.values.forEach(scan);
    } else if (o is List) {
      o.forEach(scan);
    }
  }

  for (final (_, res) in map.entries) {
    scan(res);
  }
  return out;
}
