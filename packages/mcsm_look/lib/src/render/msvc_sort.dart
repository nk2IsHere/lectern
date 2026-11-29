/// `std::sort` as Minecraft2.exe's MSVC STL runs it, so elements that
/// compare equal end in the exe's order: insertion sort up to 32
/// elements, else quicksort around Tukey's ninther (median of three below
/// 41 elements), falling back to heap sort after 1.5 log2 n levels
/// (formats/s2/lighting.md "The frame's light list"). Both seasons' render
/// lists sort with it: S2's by mesh_order.dart's keys, S1's alpha list by
/// its look's (GameApp.exe is an MSVC build too [INF]). [less] is the
/// predicate (`less(a, b)`: a goes before b).
void msvcSort<T>(List<T> list, bool Function(T a, T b) less) =>
    _sort(list, 0, list.length, list.length, less);

void _sort<T>(
  List<T> v,
  int first,
  int last,
  int ideal,
  bool Function(T, T) less,
) {
  for (;;) {
    if (last - first <= 32) {
      _insertion(v, first, last, less);
      return;
    }
    if (ideal <= 0) {
      _makeHeap(v, first, last, less);
      for (; last - first >= 2; last--) {
        final val = v[last - 1];
        v[last - 1] = v[first];
        _popHole(v, first, 0, last - 1 - first, val, less);
      }
      return;
    }
    final (mf, ml) = _partition(v, first, last, less);
    ideal = (ideal >> 1) + (ideal >> 2);
    if (mf - first < last - ml) {
      _sort(v, first, mf, ideal, less);
      first = ml;
    } else {
      _sort(v, ml, last, ideal, less);
      last = mf;
    }
  }
}

void _insertion<T>(List<T> v, int first, int last, bool Function(T, T) less) {
  if (first == last) return;
  for (var next = first + 1; next < last; next++) {
    final val = v[next];
    if (less(val, v[first])) {
      // The run moved up one in place, from its end (perf: a sublist per
      // move; the same order as std::move_backward).
      for (var i = next; i > first; i--) {
        v[i] = v[i - 1];
      }
      v[first] = val;
    } else {
      var hole = next;
      while (less(val, v[hole - 1])) {
        v[hole] = v[hole - 1];
        hole--;
      }
      v[hole] = val;
    }
  }
}

void _swap<T>(List<T> v, int a, int b) {
  final t = v[a];
  v[a] = v[b];
  v[b] = t;
}

void _med3<T>(List<T> v, int a, int m, int b, bool Function(T, T) less) {
  if (less(v[m], v[a])) _swap(v, m, a);
  if (less(v[b], v[m])) {
    _swap(v, b, m);
    if (less(v[m], v[a])) _swap(v, m, a);
  }
}

void _guessMedian<T>(
  List<T> v,
  int first,
  int mid,
  int last,
  bool Function(T, T) less,
) {
  final count = last - first;
  if (count > 40) {
    final step = (count + 1) >> 3;
    final two = step << 1;
    _med3(v, first, first + step, first + two, less);
    _med3(v, mid - step, mid, mid + step, less);
    _med3(v, last - two, last - step, last, less);
    _med3(v, first + step, mid, last - step, less);
  } else {
    _med3(v, first, mid, last, less);
  }
}

(int, int) _partition<T>(
  List<T> v,
  int first,
  int last,
  bool Function(T, T) less,
) {
  final mid = first + ((last - first) >> 1);
  _guessMedian(v, first, mid, last - 1, less);
  var pf = mid, pl = mid + 1;
  while (first < pf && !less(v[pf - 1], v[pf]) && !less(v[pf], v[pf - 1])) {
    pf--;
  }
  while (pl < last && !less(v[pl], v[pf]) && !less(v[pf], v[pl])) {
    pl++;
  }
  var gf = pl, gl = pf;
  for (;;) {
    for (; gf < last; gf++) {
      if (less(v[pf], v[gf])) continue;
      if (less(v[gf], v[pf])) break;
      if (pl != gf) _swap(v, pl, gf);
      pl++;
    }
    for (; first < gl; gl--) {
      if (less(v[gl - 1], v[pf])) continue;
      if (less(v[pf], v[gl - 1])) break;
      if (--pf != gl - 1) _swap(v, pf, gl - 1);
    }
    if (gl == first && gf == last) return (pf, pl);
    if (gl == first) {
      if (pl != gf) _swap(v, pf, pl);
      pl++;
      _swap(v, pf, gf);
      pf++;
      gf++;
    } else if (gf == last) {
      if (--gl != --pf) _swap(v, gl, pf);
      _swap(v, pf, --pl);
    } else {
      _swap(v, gf, --gl);
      gf++;
    }
  }
}

void _makeHeap<T>(List<T> v, int first, int last, bool Function(T, T) less) {
  final bottom = last - first;
  for (var hole = bottom >> 1; hole > 0;) {
    hole--;
    _popHole(v, first, hole, bottom, v[first + hole], less);
  }
}

void _popHole<T>(
  List<T> v,
  int first,
  int hole,
  int bottom,
  T val,
  bool Function(T, T) less,
) {
  final top = hole;
  var idx = hole;
  final maxNonLeaf = (bottom - 1) >> 1;
  while (idx < maxNonLeaf) {
    idx = 2 * idx + 2;
    if (less(v[first + idx], v[first + idx - 1])) idx--;
    v[first + hole] = v[first + idx];
    hole = idx;
  }
  if (idx == maxNonLeaf && bottom % 2 == 0) {
    v[first + hole] = v[first + bottom - 1];
    hole = bottom - 1;
  }
  for (
    var i = (hole - 1) >> 1;
    top < hole && less(v[first + i], val);
    i = (hole - 1) >> 1
  ) {
    v[first + hole] = v[first + i];
    hole = i;
  }
  v[first + hole] = val;
}
