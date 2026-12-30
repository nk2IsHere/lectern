// Several tools beside the game, one at a time.
import 'package:flutter/material.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show UiTool;

import 'tool_fields.dart';

/// One of [tools] with a row above it that shows the others.
class ToolTabs extends StatefulWidget {
  const ToolTabs(this.tools, {super.key, this.at = 0});
  final List<UiTool> tools;

  /// The place of the tool that shows first.
  final int at;

  @override
  State<ToolTabs> createState() => _ToolTabsState();
}

class _ToolTabsState extends State<ToolTabs> {
  late int _at = widget.at.clamp(0, widget.tools.length - 1);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Material(
        color: const Color(0xFF101216),
        child: Row(
          children: [
            for (final (i, t) in widget.tools.indexed)
              TextButton(
                onPressed: () => setState(() => _at = i),
                child: Text(
                  t.title,
                  style: TextStyle(
                    fontSize: 12,
                    color: i == _at ? toolLit : const Color(0xFFB4BAC5),
                  ),
                ),
              ),
          ],
        ),
      ),
      Expanded(
        child: KeyedSubtree(key: ValueKey(_at), child: widget.tools[_at].view),
      ),
    ],
  );
}
