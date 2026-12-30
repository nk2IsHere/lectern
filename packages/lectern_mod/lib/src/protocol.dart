import 'dart:convert';

import 'package:prismarine_programs/program.dart' show ProgramArea;

/// The number of the interface. It goes up with a change after which an older
/// mod no longer works. Lectern starts a mod of the same number only.
const modApi = 1;

/// The name of the part [Player] in a mod's program.
const playerPart = 'player';

// The calls of the part. Call 0, the step, is the last pass of a frame.
const optionsCall = 1;
const displayCall = 2;
const rowsCall = 3;
const rowSetCall = 4;
const rendererClosedCall = 5;
const pageCall = 6;
const pageInputCall = 7;

/// Gives the folders of the mod and asks what the part does. It comes first.
const aboutCall = 8;
const toolCall = 9;
const toolInputCall = 10;
const toolClosedCall = 11;
const wokenCall = 12;

// The input of a step, as 64-bit floats.
const frameRenderer = 0;
const frameDisplayValues = 1;
const frameBrightness = 2;
const frameSeconds = 3;
const frameFacts = 4;

/// The largest block of values of a last pass, in bytes.
const lastPassBytes = 4096;

/// Writes [value] into [area] as JSON. Every call but a step carries its
/// facts and its answer in this form.
void writeJson(ProgramArea area, Object? value) {
  final bytes = _json.encode(value);
  area
    ..reserve(bytes.length)
    ..bytes.setAll(0, bytes)
    ..used = bytes.length;
}

/// Reads the value that [writeJson] wrote into [area].
Object? readJson(ProgramArea area) =>
    _json.decode(area.bytes.sublist(0, area.used));

final _json = json.fuse(utf8);
