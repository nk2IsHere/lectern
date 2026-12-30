// The fields of a mod's tool, one widget for each kind.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lectern_mod/host.dart';

import 'tool_colour.dart';
import 'tool_sky.dart';

const toolLabel = TextStyle(fontSize: 12, color: Color(0xFFD8DCE3));

/// The style of numbers and notes.
const toolDim = TextStyle(fontSize: 11, color: Color(0xFF8D95A3));
const toolLit = Color(0xFF7BD88F);
const toolWarning = Color(0xFFF2C46D);
const _edge = Color(0xFF454B57);

/// The field of a tool.
class ToolFieldView extends StatelessWidget {
  const ToolFieldView(this.field, {super.key});
  final ToolField field;

  @override
  Widget build(BuildContext context) => switch (field) {
    final ToolSlider f => ToolSliderRow(
      f.about,
      value: f.value,
      text: f.text,
      onChanged: f.onChanged,
    ),
    final ToolColour f => ToolColourRow(f),
    final ToolSwitch f => ToolRow(
      f.about,
      child: Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
          height: 28,
          child: FittedBox(
            child: Switch(
              value: f.on,
              onChanged: f.about.locked != null
                  ? null
                  : (on) {
                      f.about.onBegin?.call();
                      f.onChanged(on);
                    },
            ),
          ),
        ),
      ),
    ),
    final ToolChoice f => ToolRow(
      f.about,
      child: DropdownButton<int>(
        value: f.index,
        isDense: true,
        style: Theme.of(context).textTheme.bodySmall!.merge(toolLabel),
        underline: const SizedBox(),
        items: [
          for (final (i, v) in f.values.indexed)
            DropdownMenuItem(value: i, child: Text(v)),
        ],
        onChanged: f.about.locked != null
            ? null
            : (i) {
                f.about.onBegin?.call();
                f.onChanged(i!);
              },
      ),
    ),
    final ToolClock f => ToolClockRow(f),
    final ToolPad f => ToolPadView(f),
    final ToolText f => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        f.text,
        style: f.warns ? toolDim.copyWith(color: toolWarning) : toolDim,
      ),
    ),
    final ToolChips f => Padding(
      padding: EdgeInsets.only(bottom: f.groups ? 6 : 8),
      child: Wrap(
        spacing: f.groups ? 0 : 6,
        runSpacing: f.groups ? 0 : 6,
        children: [
          for (final (i, v) in f.values.indexed)
            _Chip(
              v,
              on: i == f.index,
              tab: f.groups,
              onTap: () => f.onChosen(i),
            ),
        ],
      ),
    ),
    final ToolSegments f => Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 10),
      child: SegmentedButton<int>(
        showSelectedIcon: false,
        // A style of its own takes the place of the theme's font.
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          textStyle: WidgetStatePropertyAll(
            Theme.of(context).textTheme.bodySmall!.copyWith(fontSize: 12),
          ),
        ),
        segments: [
          for (final (i, v) in f.values.indexed)
            ButtonSegment(
              value: i,
              enabled: v.enabled,
              label: Text(v.label),
              tooltip: v.help,
            ),
        ],
        selected: {f.index},
        onSelectionChanged: (s) => f.onChosen(s.first),
      ),
    ),
    final ToolHeading f => _Heading(f),
    final ToolAction f => Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: f.onPressed,
        child: Text(f.text, style: const TextStyle(fontSize: 12)),
      ),
    ),
  };
}

/// The fields that belong to a heading, beside a line down their side.
class ToolInset extends StatelessWidget {
  const ToolInset({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.only(left: 8),
    decoration: const BoxDecoration(
      border: Border(left: BorderSide(width: 2, color: _edge)),
    ),
    child: child,
  );
}

/// A label with its help, a control and the button that takes the change back.
class ToolRow extends StatelessWidget {
  const ToolRow(this.about, {super.key, required this.child});
  final ToolValue about;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 28,
    child: Row(
      children: [
        SizedBox(
          width: 128,
          child: Tooltip(
            message: [about.help, ?about.locked].join('\n'),
            waitDuration: const Duration(milliseconds: 400),
            child: Text(
              about.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: about.locked != null
                  ? toolDim
                  : about.edited
                  ? toolLabel.copyWith(color: toolLit)
                  : toolLabel,
            ),
          ),
        ),
        Expanded(child: child),
        SizedBox(width: 24, child: ToolReset(about)),
      ],
    ),
  );
}

/// The button that takes the change of a value back, while there is one.
class ToolReset extends StatelessWidget {
  const ToolReset(this.about, {super.key});
  final ToolValue about;

  @override
  Widget build(BuildContext context) => !about.edited
      ? const SizedBox()
      : IconButton(
          padding: EdgeInsets.zero,
          iconSize: 15,
          tooltip: 'Take this change back',
          onPressed: () {
            about.onBegin?.call();
            about.onReset?.call();
          },
          icon: const Icon(Icons.replay),
        );
}

/// A slider from 0 to 1 with its text.
class ToolSliderRow extends StatelessWidget {
  const ToolSliderRow(
    this.about, {
    super.key,
    required this.value,
    required this.text,
    required this.onChanged,
  });
  final ToolValue about;
  final double value;
  final String text;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => ToolRow(
    about,
    child: Row(
      children: [
        Expanded(
          child: SliderTheme(
            data: const SliderThemeData(
              trackHeight: 2,
              thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: RoundSliderOverlayShape(overlayRadius: 10),
            ),
            child: Slider(
              value: math.max(0, math.min(1, value)),
              onChangeStart: (_) => about.onBegin?.call(),
              onChanged: about.locked != null ? null : onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 46,
          child: Text(text, textAlign: TextAlign.right, style: toolDim),
        ),
      ],
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.field);
  final ToolHeading field;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Divider(height: 9),
      InkWell(
        onTap: field.onPressed,
        child: SizedBox(
          height: 24,
          child: Row(
            children: [
              Text(
                field.title,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (field.note.isNotEmpty)
                Text(field.note, style: toolDim.copyWith(color: toolLit)),
              const SizedBox(width: 8),
              Text(field.action, style: toolDim),
              Icon(
                field.open ? Icons.expand_less : Icons.expand_more,
                size: 18,
                color: const Color(0xFF8D95A3),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class _Chip extends StatelessWidget {
  const _Chip(
    this.text, {
    required this.on,
    required this.tab,
    required this.onTap,
  });
  final String text;
  final bool on, tab;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(4),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: on && !tab ? const Color(0xFF2F6F43) : null,
        border: tab
            ? Border(
                bottom: BorderSide(
                  width: 2,
                  color: on ? toolLit : const Color(0x00000000),
                ),
              )
            : Border.all(color: _edge),
        borderRadius: tab ? null : BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          color: on ? const Color(0xFFFFFFFF) : const Color(0xFFB4BAC5),
        ),
      ),
    ),
  );
}
