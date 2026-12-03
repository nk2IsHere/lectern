import 'dart:io';

/// Reads [file] as UTF-8 text with LF line ends. A checkout, a download or
/// an editor on Windows may give a text source CRLF, which the parsers of
/// our effects and programs do not expect.
String readText(File file) => lf(file.readAsStringSync());

/// [text] with each CRLF as LF.
String lf(String text) =>
    text.contains('\r\n') ? text.replaceAll('\r\n', '\n') : text;
