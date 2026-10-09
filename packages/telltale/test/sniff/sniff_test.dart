import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

Uint8List h(List<int> b) => Uint8List.fromList(b);
Uint8List s(String text) => Uint8List.fromList(text.codeUnits);

void main() {
  test('meta streams by reversed magic', () {
    expect(sniff(s('5VSM....')), 'meta:MSV5');
    expect(sniff(s('6VSM....')), 'meta:MSV6');
    expect(sniff(s('NIBM....')), 'meta:MBIN');
  });
  test('FSB5 with codec', () {
    final b = Uint8List(28)..setAll(0, 'FSB5'.codeUnits);
    b.buffer.asByteData().setUint32(24, 11, Endian.little);
    expect(sniff(b), 'fsb5:mpeg');
    b.buffer.asByteData().setUint32(24, 15, Endian.little);
    expect(sniff(b), 'fsb5:vorbis');
  });
  test('FMOD bank and plain RIFF', () {
    expect(sniff(s('RIFF\x10\x00\x00\x00FEV FMT ')), 'fmod-bank');
    expect(sniff(s('RIFF\x10\x00\x00\x00WAVEfmt ')), 'riff:WAVE');
  });
  test('lua forms', () {
    expect(sniff(h([0x1B, 0x4C, 0x45, 0x6E, 0])), 'lua:LEn');
    expect(sniff(h([0x1B, 0x4C, 0x45, 0x6F, 0])), 'lua:LEo');
    expect(sniff(h([0x1B, 0x4C, 0x75, 0x61, 0x52])), 'lua:bytecode');
  });
  test('nested containers and misc magics', () {
    expect(sniff(s('ZCTT....')), 'ttarch2:ZCTT');
    expect(sniff(h([0xD1, 0x0A, 0xE1, 0x87, 0])), 't3fxpreloadpack');
    expect(sniff(s('SFPK....')), 'sfk');
  });
  test('text, xml, empty, unknown', () {
    expect(sniff(s('<?xml version="1.0"?>')), 'xml');
    expect(sniff(s('hello world\r\n')), 'text');
    expect(sniff(Uint8List(0)), 'empty');
    expect(sniff(h([0, 1, 2, 3, 4, 5])), 'unknown');
  });
}
