/// A stable merge sort (List.sort isn't stable).
void mergeSort(List<int> a, {required int Function(int, int) compare}) {
  if (a.length < 2) return;
  final tmp = List<int>.filled(a.length, 0);
  void sort(int lo, int hi) {
    if (hi - lo < 2) return;
    final mid = (lo + hi) >> 1;
    sort(lo, mid);
    sort(mid, hi);
    var i = lo, j = mid, k = lo;
    while (i < mid && j < hi) {
      tmp[k++] = compare(a[j], a[i]) < 0 ? a[j++] : a[i++];
    }
    while (i < mid) {
      tmp[k++] = a[i++];
    }
    while (j < hi) {
      tmp[k++] = a[j++];
    }
    for (var x = lo; x < hi; x++) {
      a[x] = tmp[x];
    }
  }

  sort(0, a.length);
}
