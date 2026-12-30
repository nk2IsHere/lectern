// The tool of a mod beside the running game, drawn from the data that the mod
// gives for it.
import 'package:flutter/material.dart';
import 'package:lectern_mod/host.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show UiToolHost;

import 'jump_row.dart';
import 'tool_fields.dart';

/// Where a [ToolPanelView] gets its panel from.
abstract interface class ToolSource {
  /// Notifies when the panel is another one after an input.
  Listenable get toolChanges;

  /// The panel for what the game shows, or null when the mod has none any more.
  /// The changes of its fields go to [host].
  ToolPanel? toolFor(ToolView view, UiToolHost host);

  /// Called as the panel closes.
  void toolClosed();
}

/// The panel of [source] beside the game of [host].
class ToolPanelView extends StatefulWidget {
  const ToolPanelView({super.key, required this.host, required this.source});
  final UiToolHost host;
  final ToolSource source;

  @override
  State<ToolPanelView> createState() => _ToolPanelViewState();
}

class _ToolPanelViewState extends State<ToolPanelView> {
  final _scroll = ScrollController();
  UiToolHost get _host => widget.host;

  @override
  void dispose() {
    widget.source.toolClosed();
    _scroll.dispose();
    super.dispose();
  }

  ToolView get _view => ToolView(
    scene: _host.scene.value,
    shot: _host.shot.value,
    entry: _host.lookEntry.value,
    displayValues: _host.displayValues,
  );

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xF0181A1F),
    child: ListenableBuilder(
      listenable: Listenable.merge([
        _host.scene,
        _host.shot,
        _host.lookEntry,
        widget.source.toolChanges,
      ]),
      builder: (context, _) {
        final panel = widget.source.toolFor(_view, _host);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(panel, panel?.buttons ?? const []),
            JumpRow(_host.jumps),
            if (panel == null)
              const Padding(
                padding: EdgeInsets.all(10),
                child: Text(
                  'The mod of this tool has stopped.',
                  style: toolDim,
                ),
              )
            else ...[
              Expanded(child: _body(panel.fields)),
              if (panel.footer.isNotEmpty) _footer(panel.footer),
            ],
          ],
        );
      },
    ),
  );

  static const _icons = {
    ToolIcon.shown: Icons.visibility,
    ToolIcon.hidden: Icons.visibility_off,
    ToolIcon.undo: Icons.undo,
  };

  Widget _icon(
    IconData icon,
    String tooltip,
    VoidCallback? onPressed, {
    bool lit = false,
  }) => IconButton(
    iconSize: 18,
    visualDensity: VisualDensity.compact,
    tooltip: tooltip,
    color: lit ? toolLit : null,
    onPressed: onPressed,
    icon: Icon(icon),
  );

  Widget _titleButton(ToolButton b) =>
      _icon(_icons[b.icon] ?? Icons.build, b.label, b.onPressed, lit: b.lit);

  Widget _header(ToolPanel? panel, List<ToolButton> buttons) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 6, 4, 4),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(panel?.title ?? '', style: const TextStyle(fontSize: 14)),
              Text(
                panel?.note ?? '',
                overflow: TextOverflow.ellipsis,
                style: toolDim,
              ),
            ],
          ),
        ),
        // The mod's first button, the one that holds the game, then the rest.
        for (final b in buttons.take(1)) _titleButton(b),
        ValueListenableBuilder(
          valueListenable: _host.held,
          builder: (_, held, _) => _icon(
            held ? Icons.play_arrow : Icons.pause,
            held ? 'Go on with the game' : 'Hold the game',
            () => _host.hold(!held),
          ),
        ),
        for (final b in buttons.skip(1)) _titleButton(b),
        _icon(Icons.close, 'Close', _host.close),
      ],
    ),
  );

  Widget _body(List<ToolField> fields) => Scrollbar(
    controller: _scroll,
    child: ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      children: _groups(fields),
    ),
  );

  /// The fields, those under a heading as one child of the list. The list keeps
  /// its place then when a heading above the visible part closes.
  static List<Widget> _groups(List<ToolField> fields) {
    final out = <Widget>[];
    for (var i = 0; i < fields.length;) {
      final first = fields[i++];
      if (first is! ToolHeading) {
        out.add(_field(first));
        continue;
      }
      out.add(
        Column(
          key: ValueKey('group ${first.id}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _field(first),
            for (; i < fields.length && fields[i] is! ToolHeading; i++) ...[
              if (fields[i].inset && !fields[i - 1].inset)
                const SizedBox(height: 4),
              _field(fields[i]),
            ],
          ],
        ),
      );
    }
    return out;
  }

  static Widget _field(ToolField f) => f.inset
      ? ToolInset(key: ValueKey(f.id), child: ToolFieldView(f))
      : ToolFieldView(f, key: ValueKey(f.id));

  Widget _footer(List<ToolButton> buttons) => Container(
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: Color(0xFF2A2D33))),
    ),
    padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      children: [for (final b in buttons) _button(b)],
    ),
  );

  Widget _button(ToolButton b) {
    final hold = b.onHeld;
    final button = TextButton(
      onPressed: b.onPressed ?? (hold == null ? null : () {}),
      child: Text(b.label, style: const TextStyle(fontSize: 12)),
    );
    final shown = b.help.isEmpty
        ? button
        : Tooltip(message: b.help, child: button);
    return hold == null
        ? shown
        : Listener(
            onPointerDown: (_) => hold(true),
            onPointerUp: (_) => hold(false),
            onPointerCancel: (_) => hold(false),
            child: shown,
          );
  }
}
