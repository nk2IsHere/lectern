part of 'game_menu.dart';

// The presses of an unattended run of the menu (`--menu-press`), each on
// the page it opens.

/// The times that the menu took its presses in this process. The menu takes
/// them each time it opens, such as after a session that it started, up to
/// `MCSM_MENU_RUNS` times.
int _pressRuns = 0;

extension _MenuPresses on GameMenuState {
  /// Returns the context that a press's key acts on. Gives a parked focus
  /// back to the last focused node first.
  Future<BuildContext?> _pressFocus() async {
    final last = _lastFocus;
    if (primaryFocus?.context == null && last?.context != null) {
      last!.requestFocus();
      await Future<void>.delayed(Duration.zero);
    }
    return primaryFocus?.context;
  }

  /// Presses [GameMenu.presses] on the pages they open, each after a shot, a
  /// second apart once the seasons' texts are read. An entry is the id of a
  /// button or one of these:
  /// - `wait` presses nothing, `wait:<ms>` waits that long more.
  /// - `enter` presses the focused control as Enter does. `delete` and `delete2`
  ///   run the focused row's first and second actions as Delete and Shift with
  ///   Delete do.
  /// - `back` goes back a page. `up` and `down` move the focus as the arrow keys
  ///   do, `left` and `right` change the focused value. `page`, `home` and `end`
  ///   scroll a credits roll.
  /// - On the episode select a card's id selects that card, `action` presses its
  ///   button and `more` opens its More Options. On the settings a tab's id
  ///   shows that tab and a row's id presses that row.
  /// - `move:<x>:<y>`, `click`, `wheel:<dy>` and `pan:<dx>:<dy>` work a mouse and
  ///   a trackpad (menu_pointer_presses.dart).
  /// - `unclean` asks about the mods after a run that ended by itself, which a
  ///   run with presses does not do on its own.
  Future<void> _press() async {
    final presses = widget.presses;
    final env = Platform.environment;
    final every = int.tryParse(env['MCSM_MENU_PRESS_MS'] ?? '') ?? 1000;
    final shots = int.tryParse(env['MCSM_MENU_SHOTS'] ?? '') ?? 1;
    final runs = int.tryParse(env['MCSM_MENU_RUNS'] ?? '') ?? 1;
    if (++_pressRuns > runs) return;
    FocusManager.instance.addListener(_keepFocus);
    _keepFocus();
    for (var i = 0; i <= presses.length; i++) {
      await Future<void>.delayed(Duration(milliseconds: every));
      if (!mounted) return;
      if (shots > 0 && (i % shots == 0 || i == presses.length)) {
        await widget.onShot?.call(i);
      }
      if (i == presses.length || !mounted) return;
      if (presses[i] == 'wait') continue;
      if (presses[i].startsWith('wait:')) {
        final ms = int.tryParse(presses[i].substring(5)) ?? 0;
        await Future<void>.delayed(Duration(milliseconds: ms));
        continue;
      }
      // The device in use and the pads' style, as a touch of a pad or a key
      // and the Button Prompts setting set them.
      if (presses[i].startsWith('device:')) {
        UiActiveInput.use(pad: presses[i] == 'device:pad');
        continue;
      }
      if (presses[i].startsWith('prompts:')) {
        UiActiveInput.prompts = UiPadStyle.values
            .where((s) => s.name == presses[i].substring(8))
            .firstOrNull;
        UiActiveInput.use(pad: UiActiveInput.pad);
        continue;
      }
      // A pad plugged in or unplugged, `pad+:<guid>:<name>` and
      // `pad-:<name>`, which the menu lists at its next check of the pads.
      if (presses[i].startsWith('pad+:')) {
        final spec = presses[i].substring(5);
        final colon = spec.indexOf(':');
        if (colon < 0) {
          throw StateError('--menu-press: ${presses[i]} needs <guid>:<name>');
        }
        ActiveInputWatch.shared.plug(
          PadDevice(
            uuid: spec.substring(0, colon),
            name: spec.substring(colon + 1),
          ),
        );
        continue;
      }
      if (presses[i].startsWith('pad-:')) {
        ActiveInputWatch.shared.unplug(presses[i].substring(5));
        continue;
      }
      if (await _pointerPress(presses[i])) continue;
      if (presses[i] == 'enter') {
        final ctx = await _pressFocus();
        if (ctx != null && ctx.mounted) {
          Actions.maybeInvoke(ctx, const ActivateIntent());
        }
        continue;
      }
      if (presses[i] == 'unclean') {
        mods.askAfterUncleanEnd();
        continue;
      }
      if (presses[i] == 'back') {
        back();
        continue;
      }
      if (presses[i] case 'left' || 'right' || 'delete' || 'delete2') {
        final ctx = await _pressFocus();
        if (ctx != null && ctx.mounted) {
          Actions.maybeInvoke(ctx, switch (presses[i]) {
            'left' => const UiAdjustIntent(-1),
            'right' => const UiAdjustIntent(1),
            'delete' => const UiRowActionIntent(0),
            _ => const UiRowActionIntent(1),
          });
        }
        continue;
      }
      if (presses[i].startsWith('debug:')) {
        _pressDebug(presses[i].substring(6));
        return;
      }
      if (presses[i] case 'up' || 'down' || 'page' || 'home' || 'end') {
        final ctx = await _pressFocus();
        if (ctx != null && ctx.mounted) {
          Actions.maybeInvoke(ctx, switch (presses[i]) {
            'up' => const DirectionalFocusIntent(TraversalDirection.up),
            'down' => const DirectionalFocusIntent(TraversalDirection.down),
            'page' => const ScrollIntent(
              direction: AxisDirection.down,
              type: ScrollIncrementType.page,
            ),
            _ => ScrollToDocumentBoundaryIntent(forward: presses[i] == 'end'),
          });
        }
        continue;
      }
      final page = buildMenuPage(this, pages.last);
      if (page.carousel case final c?) {
        _carouselPress(c, presses[i]);
        continue;
      }
      if (page.settings case final p?) {
        _settingsPress(p, presses[i]);
        continue;
      }
      final items = page.page.items;
      final button = items
          .whereType<UiMenuButton>()
          .where((b) => b.id == presses[i])
          .firstOrNull;
      if (button == null) {
        throw StateError(
          '--menu-press: page ${pages.last} has no button ${presses[i]}',
        );
      }
      button.onPressed?.call();
    }
  }

  /// Starts the episode selected on the episode select (or of the open
  /// More Options) as the button of its shipped debug menu with the script
  /// [spec] does, in a new playthrough. [spec] is `<script>` or
  /// `<script>:<n>`, the n-th button of that script. For unattended checks
  /// of an episode's end and the hand-over to the next.
  void _pressDebug(String spec) {
    final page = pages.last;
    final c = _carousel.currentState;
    final name = page.startsWith('episode:')
        ? page.substring(8)
        : c == null
        ? null
        : buildMenuPage(this, page).carousel?.cards[c.index].id;
    final e = [
      for (final l in widget.catalog.values) ...l,
    ].where((x) => x.name == name).firstOrNull;
    if (e == null) {
      throw StateError('--menu-press: debug:$spec needs an episode selected');
    }
    final at = spec.lastIndexOf(':');
    final n = at < 0 ? null : int.tryParse(spec.substring(at + 1));
    final script = n == null ? spec : spec.substring(0, at);
    final buttons = [
      for (final d in launcherData(e.path, null).debugMenu)
        if (d.script?.toLowerCase() == script.toLowerCase()) d,
    ];
    if (buttons.length < (n ?? 1)) {
      throw StateError(
        '--menu-press: ${e.name} has no debug menu button for $spec',
      );
    }
    final d = buttons[(n ?? 1) - 1];
    start(e, {
      'kind': 'debug',
      'script': d.script,
      'command': ?d.command,
      'slot': nextFreeSlot(widget.stores[e.season]),
    });
  }

  /// Presses [id] on the episode select [c]. A card's id selects it,
  /// `action` presses the selected card's button and `more` its More
  /// Options.
  void _carouselPress(UiCarouselPage c, String id) {
    final state = _carousel.currentState;
    final at = c.cards.indexWhere((x) => x.id == id);
    if (state != null && at >= 0) {
      state.select(at);
      return;
    }
    final card = state == null ? null : c.cards[state.index];
    switch (id) {
      case 'action' when card?.action != null:
        card!.action!.onPressed?.call();
      case 'more' when card?.legend.isNotEmpty ?? false:
        card!.legend.last.onPressed?.call();
      default:
        throw StateError('--menu-press: the episode select has no $id');
    }
  }

  /// Presses [id] on the settings [p]: a tab's id shows that tab and a
  /// row's id presses the row as Enter does, toggling a checkbox, stepping a
  /// choice or pressing a button.
  void _settingsPress(UiSettingsPage p, String id) {
    final tab = p.tabs.indexWhere((t) => t.id == id);
    if (tab >= 0) {
      p.onTab(tab);
      return;
    }
    switch (p.shown?.rows.where((r) => r.id == id).firstOrNull) {
      case UiSettingCheck(:final onOpen?):
        onOpen();
      case UiSettingCheck(:final value, :final onChanged):
        onChanged(!value);
      case UiSettingChoice(:final values, :final index, :final onChanged):
        onChanged((index + 1) % values.length);
      case UiSettingButton(:final onPressed):
        onPressed();
      case UiSettingCycle(:final onStep):
        onStep(1);
      case UiSettingSlider(:final value, :final step, :final onChanged):
        onChanged((value + step).clamp(0.0, 1.0));
      // A binding waits for a key that an unattended run does not press.
      case UiSettingBinding() || UiSettingHeading() || UiSettingInfo():
        break;
      case null:
        throw StateError('--menu-press: the settings have no tab or row $id');
    }
  }
}
