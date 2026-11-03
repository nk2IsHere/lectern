import 'package:telltale/telltale.dart';

/// The S2 mesh material property keys whose names are known: the exe's
/// strings, alone, after `Material - `, or between that and ` Texture`
/// (the other keys stay hex). [LOCAL Minecraft2.exe strings, every
/// S2 mesh's materials]
const materialKeyNamesS2List = [
  '__T3MaterialData__',
  'Material - Alpha',
  'Material - Alpha Ref',
  'Material - Blend Mode',
  'Material - Detail Texture',
  'Material - Diffuse Texture',
  'Material - Double Sided',
  'Material - Emissive Color',
  'Material - Emissive Intensity',
  'Material - Emissive Texture',
  'Material - Enable Glow',
  'Material - Enlighten Albedo Color',
  'Material - Enlighten Emissive Color',
  'Material - Enlighten Emissive Intensity',
  'Material - Enlighten Precompute',
  'Material - Environment Map',
  'Material - Gloss',
  'Material - Glow Intensity',
  'Material - Light Group Key',
  'Material - Light Intensity',
  'Material - Light Model',
  'Material - NORMAL Texture',
  'Material - Normal Map Texture',
  'Material - Opacity',
  'Material - Overlay Texture',
  'Material - Specular Map Texture',
  'Material - Specular Power',
  'Material - Texture',
  'Material - Visible',
];

final materialKeyNamesS2 = MapSymbolNames(materialKeyNamesS2List);
final materialDiffuseTextureKey = crc64OfName('Material - Diffuse Texture');
final materialDoubleSidedKey = crc64OfName('Material - Double Sided');
