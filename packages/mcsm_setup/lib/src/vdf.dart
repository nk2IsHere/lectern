/// The library folders that Steam's `steamapps/libraryfolders.vdf` lists,
/// each `"path"` value with forward slashes and the escaped backslashes of
/// Windows paths undone.
List<String> steamLibraryPaths(String vdf) => [
  for (final m in RegExp(r'"path"\s+"((?:[^"\\]|\\.)*)"').allMatches(vdf))
    m[1]!.replaceAll(r'\\', '/').replaceAll(r'\', '/'),
];
