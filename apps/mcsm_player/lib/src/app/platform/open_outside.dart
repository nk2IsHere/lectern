// Opens addresses and folders in the system's own programs.
import 'dart:io';

/// Opens [url] in the system's browser.
Future<void> openUrl(String url) => _open(
  Platform.isWindows ? 'rundll32' : null,
  [if (Platform.isWindows) 'url.dll,FileProtocolHandler', url],
);

/// Opens the folder [dir] in the system's file manager.
Future<void> openFolder(String dir) => _open(
  Platform.isWindows ? 'explorer' : null,
  [Platform.isWindows ? dir.replaceAll('/', r'\') : dir],
);

Future<void> _open(String? exe, List<String> args) async {
  try {
    await Process.start(
      exe ?? (Platform.isMacOS ? 'open' : 'xdg-open'),
      args,
      mode: ProcessStartMode.detached,
    );
  } on ProcessException {
    // Without such a program nothing opens.
  }
}
