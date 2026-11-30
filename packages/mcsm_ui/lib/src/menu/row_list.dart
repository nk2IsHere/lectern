// The column of a list menu's rows. Rows that fit show as one column. A list
// longer than its room shows the whole rows that fit, from a first row that
// follows the focus and the mouse wheel a row at a time, as S2's
// JumpScrollList does [SRC Menu_JumpScrollList.lua].
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// A column of [rows], each [heights] logical pixels high, centred across
/// the width, with [footer] after the rows that show.
class UiRowList extends StatefulWidget {
  const UiRowList({
    super.key,
    required this.heights,
    required this.rows,
    this.footer,
  });

  final List<double> heights;
  final List<Widget> rows;
  final Widget? footer;

  @override
  State<UiRowList> createState() => _UiRowListState();
}

class _UiRowListState extends State<UiRowList> {
  final _scroll = ScrollController();
  int _first = 0;
  double _room = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  double _total(int from, int to) {
    var h = 0.0;
    for (var i = from; i < to; i++) {
      h += widget.heights[i];
    }
    return h;
  }

  /// The number of whole rows from [first] that fit in the room.
  int _fitting(int first) {
    var h = 0.0, n = 0;
    for (var i = first; i < widget.heights.length; i++) {
      h += widget.heights[i];
      if (h > _room + 0.5) break;
      n++;
    }
    return n;
  }

  /// The first row that shows the last rows whole.
  int _lastFirst() {
    var first = widget.heights.length;
    var h = 0.0;
    while (first > 0 && h + widget.heights[first - 1] <= _room + 0.5) {
      h += widget.heights[--first];
    }
    return first;
  }

  void _show(int first) {
    final f = first.clamp(0, _lastFirst());
    if (f == _first) return;
    setState(() => _first = f);
  }

  /// Scrolls row [i] into the rows that show.
  void _reveal(int i) {
    if (i < _first) {
      _show(i);
    } else if (i >= _first + _fitting(_first)) {
      var first = i;
      while (first > 0 && _total(first - 1, i + 1) <= _room + 0.5) {
        first--;
      }
      _show(first);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _room = box.maxHeight;
      final rows = widget.rows;
      final column = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, r) in rows.indexed)
              SizedBox(
                height: widget.heights[i],
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onFocusChange: (f) {
                    if (f) _reveal(i);
                  },
                  child: r,
                ),
              ),
          ],
        ),
      );
      if (_total(0, rows.length) <= _room + 0.5) {
        return SingleChildScrollView(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [column, ?widget.footer],
            ),
          ),
        );
      }
      _first = _first.clamp(0, _lastFirst());
      final offset = _total(0, _first);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients && _scroll.offset != offset) {
          _scroll.jumpTo(offset);
        }
      });
      return Listener(
        onPointerSignal: (e) {
          if (e is PointerScrollEvent && e.scrollDelta.dy != 0) {
            _show(_first + (e.scrollDelta.dy > 0 ? 1 : -1));
          }
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: _total(_first, _first + _fitting(_first)),
              child: ClipRect(
                child: SingleChildScrollView(
                  controller: _scroll,
                  physics: const NeverScrollableScrollPhysics(),
                  child: column,
                ),
              ),
            ),
            ?widget.footer,
          ],
        ),
      );
    },
  );
}
