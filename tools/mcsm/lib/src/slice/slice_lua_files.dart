part of 'slice_job.dart';

/// The members of [families] that hold one of [meshes], less those.
List<String> _altMeshes(Iterable<String> meshes, List<Set<String>> families) {
  final own = {for (final m in meshes) m.toLowerCase()};
  final out = <String>{};
  for (final f in families) {
    if (!f.any((n) => own.contains(n.toLowerCase()))) continue;
    for (final n in f) {
      if (!own.contains(n.toLowerCase())) out.add(n);
    }
  }
  return out.toList()..sort();
}

/// The props, chores, dialogs, animations, input maps, textures, meshes and
/// walk boxes Lua names by string, and the overlays with [overlays]: each
/// constant as given (when it has one of those extensions) or with the
/// extension appended, when [exists] (the mount resolves it).
Set<String> luaNamedFiles(
  Iterable<String> constants,
  bool Function(String) exists, {
  bool overlays = false,
}) {
  final exts = [
    '.prop',
    '.chore',
    '.dlog',
    '.anm',
    '.imap',
    '.d3dtx',
    // Inventory_InitItem's item meshes (Episode.lua's "obj_stickCrafting",
    // which the crafting table's slot shows by SetD3DMeshOnAgent).
    '.d3dmesh',
    '.wbox',
    if (overlays) '.overlay',
  ];
  return {
    for (final c in constants)
      for (final n in [
        if (exts.any(c.toLowerCase().endsWith)) c,
        if (!c.contains('.'))
          for (final e in exts) '$c$e',
      ])
        if (exists(n)) n,
  };
}

/// Files Lua builds by concatenation
/// (`"ui_action_promptShow" .. "Timed" .. "Keyboard" .. dir`): for each
/// constant of at least 16 characters with an underscore, the chores,
/// meshes, animations and props named the constant plus an alphanumeric
/// suffix (at most 24 characters), at most 64 per constant — every QTE
/// prompt variant (keyboard, facebutton, timed, touch).
Set<String> luaFamilyFiles(
  Iterable<String> constants,
  Iterable<String> files,
) => {for (final f in luaFamilies(constants, files).values) ...f};

/// [luaFamilyFiles] by family: the lower-cased constant → its files.
Map<String, Set<String>> luaFamilies(
  Iterable<String> constants,
  Iterable<String> files,
) {
  const exts = ['.chore', '.d3dmesh', '.anm', '.prop'];
  final byLower = <String, String>{for (final f in files) f.toLowerCase(): f};
  final suffix = RegExp(r'^[A-Za-z0-9]{1,24}$');
  final out = <String, Set<String>>{};
  for (final c in constants) {
    if (c.length < 16 ||
        !c.contains('_') ||
        c.contains('.') ||
        c.contains(' ')) {
      continue;
    }
    final prefix = c.toLowerCase();
    final family = <String>{};
    for (final MapEntry(key: low, value: f) in byLower.entries) {
      if (!low.startsWith(prefix)) continue;
      final ext = exts.where(low.endsWith).firstOrNull;
      if (ext == null) continue;
      final mid = low.substring(prefix.length, low.length - ext.length);
      if (suffix.hasMatch(mid)) family.add(f);
    }
    if (family.isNotEmpty && family.length <= 64) {
      (out[prefix] ??= {}).addAll(family);
    }
  }
  return out;
}

/// Textures Lua names inside a Text2 image tag built by concatenation:
/// UI_Legend.lua's `"<ui_legend_" .. buttonName .. ".d3dtx: " .. pos ..
/// ">"`, the legend's button glyphs (faceButtonLeft/Up/Right, the shoulder
/// buttons…). For each constant that is a tag's start (`<` and a name
/// prefix, no dot or space), the textures named the prefix plus an
/// alphanumeric suffix (at most 24 characters), at most 64 per constant.
Set<String> luaTagTextures(Iterable<String> constants, Iterable<String> files) {
  final tag = RegExp(r'^<([A-Za-z][A-Za-z0-9_]{3,})$');
  final suffix = RegExp(r'^[A-Za-z0-9]{1,24}\.d3dtx$', caseSensitive: false);
  final out = <String>{};
  for (final c in constants) {
    final m = tag.firstMatch(c);
    if (m == null) continue;
    final prefix = m[1]!.toLowerCase();
    final family = [
      for (final f in files)
        if (f.toLowerCase().startsWith(prefix) &&
            suffix.hasMatch(f.substring(prefix.length)))
          f,
    ];
    if (family.length <= 64) out.addAll(family);
  }
  return out;
}

/// A character's textures Lua names around a constant:
/// PlayerChoice_SetClothesTexture's `"skM1_" .. propName .. "_clothes" ..
/// suffix .. ".d3dtx"` with the look's suffix A–F or none (Ep203's
/// Episode.lua: "jessePrison202", "prisonerTrustee"), and
/// PlayerChoice_SetAllTextures' skin and hair alike (PlayerChoice.lua). For
/// each identifier constant, the textures so named.
Set<String> luaCharacterTextures(
  Iterable<String> constants,
  Iterable<String> files,
) {
  final named = RegExp(
    r'^skM1_(.+)_(?:clothes|skin|hair)[A-F]?\.d3dtx$',
    caseSensitive: false,
  );
  final byStem = <String, List<String>>{};
  for (final f in files) {
    if (named.firstMatch(f) case final m?) {
      (byStem[m[1]!.toLowerCase()] ??= []).add(f);
    }
  }
  final identifier = RegExp(r'^[A-Za-z][A-Za-z0-9_]{2,}$');
  return {
    for (final c in constants)
      if (identifier.hasMatch(c)) ...?byStem[c.toLowerCase()],
  };
}

/// Dialogs Lua names by a constant plus a number: Credits.lua's
/// `FileSetExtension("ui_credits" .. episodeNumber, "dlog")`, the closing
/// credits Menu_EndEpisode runs (Menu_ShowCreditsEnd("108")) and the main
/// menu's Credits list (100 + i). For each constant with an underscore and
/// no dot or space, the dialogs named it plus 1–4 digits.
Set<String> luaNumberedDialogs(
  Iterable<String> constants,
  Iterable<String> files,
) {
  final byPrefix = <String, List<String>>{};
  final numbered = RegExp(r'^(.*?)[0-9]{1,4}\.dlog$', caseSensitive: false);
  for (final f in files) {
    if (numbered.firstMatch(f) case final m?) {
      (byPrefix[m[1]!.toLowerCase()] ??= []).add(f);
    }
  }
  return {
    for (final c in constants)
      if (c.contains('_') && !c.contains('.') && !c.contains(' '))
        ...?byPrefix[c.toLowerCase()],
  };
}

/// Files Lua names through `string.format` patterns: a string constant with
/// `%s`/`%d` and one of the Lua-named extensions (Crafting.lua's
/// `"skM1_crafting%s.chore"`, the slot chores that place an item on the
/// table; ItemPlacement.lua's `"skM1_%s%s.chore"` with the agent group
/// `"ItemPlacement"` or a dialog's `ItemPlacement_SetAgentGroup(
/// "anvilPlacement")`). A pattern matching at most 64 of [files] takes them
/// all; a broader one is narrowed by putting each of [narrowers] (the
/// script's own constants and the dialogs' literals) in for its first
/// field, keeping each narrowed pattern that matches 1–64 files. `%s`
/// matches letters, digits and underscores, `%d` digits; case-blind.
Set<String> luaFormatFiles(
  Iterable<(String, Iterable<String>)> patterns,
  Iterable<String> files,
) {
  const exts = ['.prop', '.chore', '.dlog', '.anm', '.imap', '.d3dtx', '.wbox'];
  const cap = 64;
  final fileList = files.toList();
  final field = RegExp('%[sd]');
  RegExp regexOf(String p) {
    final b = StringBuffer('^');
    var at = 0;
    for (final m in field.allMatches(p)) {
      b.write(RegExp.escape(p.substring(at, m.start)));
      b.write(m[0] == '%d' ? '[0-9]+' : '[A-Za-z0-9_]+');
      at = m.end;
    }
    b
      ..write(RegExp.escape(p.substring(at)))
      ..write(r'$');
    return RegExp(b.toString(), caseSensitive: false);
  }

  final out = <String>{};
  final identifier = RegExp(r'^[A-Za-z][A-Za-z0-9_]{3,}$');
  for (final (p, narrowers) in patterns) {
    if (!field.hasMatch(p) || !exts.any(p.toLowerCase().endsWith)) continue;
    // A literal prefix before the first field keeps the scan cheap.
    final prefix = p.substring(0, p.indexOf(field)).toLowerCase();
    final rx = regexOf(p);
    final hits = [
      for (final f in fileList)
        if (f.toLowerCase().startsWith(prefix) && rx.hasMatch(f)) f,
    ];
    if (hits.isEmpty) continue;
    if (hits.length <= cap) {
      out.addAll(hits);
      continue;
    }
    final first = field.firstMatch(p)!;
    for (final n in {...narrowers}) {
      if (!identifier.hasMatch(n)) continue;
      final q = p.replaceRange(first.start, first.end, n);
      final qx = regexOf(q);
      final narrowed = [
        for (final f in hits)
          if (qx.hasMatch(f)) f,
      ];
      if (narrowed.isNotEmpty && narrowed.length <= cap) out.addAll(narrowed);
    }
  }
  return out;
}
