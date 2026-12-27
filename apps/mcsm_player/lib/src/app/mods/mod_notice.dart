// The errors of the player's mods in play. They are kept for the Mods page.
// A mod that stopped shows a notice in the look of the game's own
// notifications, once per session.
import 'dart:collection';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/widgets.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart'
    show
        notificationBar,
        notificationHide,
        notificationMiddle,
        notificationShow,
        notificationTwoLines;
import 'package:prismarine_ui/prismarine_ui.dart';

import 'mods_rows.dart' show modName;
import 'play_mods.dart' show modErrorsOf, modsScreen;
import 'session_mod_errors.dart';

/// Watches the errors of the mods in [uis] during one session of [slice]
/// and shows a notice for each mod that stopped. A new session needs a new
/// key.
class ModNotice extends StatefulWidget {
  const ModNotice({
    super.key,
    required this.slice,
    required this.errors,
    required this.uis,
    required this.kit,
    required this.screenOf,
    this.linearBlend = false,
  });

  final String slice;
  final SessionModErrors errors;
  final List<(String, UiReplica)> uis;
  final ValueListenable<UiKit> kit;
  final Rect Function(Size size) screenOf;
  final bool linearBlend;

  /// The seconds that a notice stays between its show and its hide.
  static const hold = 7.0;

  @override
  State<ModNotice> createState() => _ModNoticeState();
}

class _ModNoticeState extends State<ModNotice>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;

  /// The mods of the session by id.
  late final Map<String, PlayerMod> _mods;
  late final List<int> _seen;

  /// The errors of each mod as they were kept last and as they are now.
  final _kept = <String, ModErrors>{}, _now = <String, ModErrors>{};
  final _waiting = Queue<String>();

  /// The mods whose stop was shown, by the game's Lua or the player script.
  final _told = <String>{};
  int _playerSeen = -1;
  String? _text;
  Duration _since = Duration.zero;
  double _at = 0;

  static const _show = 0.81, _hide = 0.5;

  @override
  void initState() {
    super.initState();
    _seen = List.filled(widget.uis.length, -1);
    // Nothing can fail in a mod of ours that has data alone.
    _mods = {
      for (final m in PlayerMods.active(widget.slice))
        if (!m.shipped || m.hasLua(widget.slice)) m.id: m,
    };
    _ticker = createTicker(_tick);
    if (_mods.isNotEmpty) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    for (final MapEntry(key: id, value: e) in _now.entries) {
      if (_kept[id] != e) _keep(id, e);
    }
    super.dispose();
  }

  void _keep(String id, ModErrors e) {
    _kept[id] = e;
    widget.errors.lua(id, e);
  }

  void _tick(Duration now) {
    for (var i = 0; i < widget.uis.length; i++) {
      final ui = widget.uis[i].$2;
      if (ui.version == _seen[i]) continue;
      _seen[i] = ui.version;
      if (ui.screens[modsScreen] case final s?) _read(s);
    }
    if (_playerSeen != SessionModErrors.playerVersion) {
      _playerSeen = SessionModErrors.playerVersion;
      for (final m in _mods.values) {
        if (SessionModErrors.playerOf(m.id)?.stopped ?? false) _stopped(m);
      }
    }
    if (_text == null) {
      if (_waiting.isEmpty) return;
      _since = now;
      setState(() {
        _text = _waiting.removeFirst();
        _at = 0;
      });
      return;
    }
    final at = (now - _since).inMicroseconds / 1e6;
    if (at > _show + ModNotice.hold + _hide) {
      return setState(() => _text = null);
    }
    final moving =
        at < _show || at > _show + ModNotice.hold || _at < _show && at >= _show;
    if (moving) setState(() => _at = at);
  }

  /// Keeps the first error of a mod and its stop as they happen. The count
  /// of a mod that fails in every frame is kept at the end of the session.
  void _read(UiScreen s) {
    for (final m in _mods.values) {
      final v = s.items[m.id]?.values;
      if (v == null) continue;
      final e = modErrorsOf(m, v);
      _now[m.id] = e;
      final was = _kept[m.id];
      if (was != null && was.stopped == e.stopped) continue;
      _keep(m.id, e);
      if (e.stopped) _stopped(m);
    }
  }

  void _stopped(PlayerMod m) {
    if (!_told.add(m.id)) return;
    _waiting.add(
      'The mod ${modName(m)} stopped.\n'
      'You can turn it off in the main menu under Settings, Mods.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = _text;
    if (text == null) return const SizedBox.shrink();
    final pose = _at < _show + ModNotice.hold
        ? notificationShow(_at)
        : notificationHide(_at - _show - ModNotice.hold);
    return IgnorePointer(
      child: RepaintBoundary(
        child: ValueListenableBuilder<UiKit>(
          valueListenable: widget.kit,
          builder: (context, kit, _) => LayoutBuilder(
            builder: (context, c) => Stack(
              children: [
                Positioned.fromRect(
                  rect: widget.screenOf(c.biggest),
                  child: UiTheme(
                    kit: kit,
                    child: UiView(
                      child: Stack(
                        children: [
                          // Under the place of the game's own notification,
                          // which may show at the same time.
                          notificationBar(
                            text: text,
                            icon: 'ui_notification_iconTutorial',
                            alpha: pose.alpha,
                            textAlpha: pose.textAlpha,
                            textOffset: pose.textOffset,
                            height: notificationTwoLines,
                            middle: notificationMiddle(pose.y - 1.2),
                            linear: widget.linearBlend,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
