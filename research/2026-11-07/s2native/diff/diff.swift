// diff.swift: draws two fragment shaders with the same interface on identical
// random inputs and compares every pixel. Buffers are filled by type and the rest
// by name, so a shader that drops an unused one still reads the same values.
//   swiftc -O diff.swift -o diff && ./diff a.metal b.metal [seeds]
import Foundation
import Metal

func fail(_ s: String) -> Never {
  FileHandle.standardError.write((s + "\n").data(using: .utf8)!)
  exit(1)
}

struct Slot { let kind: String; let type: String; let name: String; let index: Int }

func parse(_ src: String) -> (slots: [Slot], locations: [Int]) {
  var slots: [Slot] = []
  let sig = try! NSRegularExpression(
    pattern: #"(?:constant|device)?\s*([\w:<>, ]+?)[&\s]+(\w+)\s*\[\[(buffer|texture|sampler)\((\d+)\)\]\]"#)
  let ns = src as NSString
  guard let f = src.range(of: "\nfragment ") else { fail("no fragment entry") }
  let tail = src[src.range(of: "(", range: f.upperBound..<src.endIndex)!.upperBound...]
  let end = tail.range(of: ")\n{") ?? tail.range(of: "{")!
  let args = String(tail[..<end.lowerBound])
  let a = args as NSString
  for m in sig.matches(in: args, range: NSRange(location: 0, length: a.length)) {
    slots.append(Slot(kind: a.substring(with: m.range(at: 3)),
                      type: a.substring(with: m.range(at: 1)),
                      name: a.substring(with: m.range(at: 2)),
                      index: Int(a.substring(with: m.range(at: 4)))!))
  }
  var locations: [Int] = []
  let loc = try! NSRegularExpression(pattern: #"\[\[user\(locn(\d+)\)\]\]"#)
  for m in loc.matches(in: src, range: NSRange(location: 0, length: ns.length)) {
    let n = Int(ns.substring(with: m.range(at: 1)))!
    if !locations.contains(n) { locations.append(n) }
  }
  return (slots, locations.sorted())
}

struct Rng {
  var s: UInt64
  mutating func next() -> UInt32 {
    s = s &* 6364136223846793005 &+ 1442695040888963407
    return UInt32(truncatingIfNeeded: s >> 33)
  }
  mutating func unit() -> Float { Float(next() & 0xffffff) / Float(0xffffff) }
}

func seed(_ name: String, _ run: Int) -> Rng {
  var h: UInt64 = 0xcbf29ce484222325
  for b in name.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
  return Rng(s: h ^ UInt64(run) &* 0x9e3779b97f4a7c15)
}

let args = CommandLine.arguments
if args.count < 3 { fail("usage: diff a.metal b.metal [seeds]") }
let runs = args.count > 3 ? Int(args[3])! : 4
guard let device = MTLCreateSystemDefaultDevice() else { fail("no Metal") }
let queue = device.makeCommandQueue()!
let size = 256

let intWords: [String: [Int]] = {
  var m: [String: [Int]] = [:]
  for part in (ProcessInfo.processInfo.environment["INT_WORDS"] ?? "").split(separator: ";") {
    let kv = part.split(separator: ":")
    if kv.count == 2 { m[String(kv[0])] = kv[1].split(separator: ",").map { Int($0)! } }
  }
  return m
}()

func library(_ s: String) -> MTLLibrary {
  let o = MTLCompileOptions()
  o.languageVersion = .version2_3
  do { return try device.makeLibrary(source: s, options: o) } catch { fail("\(error)") }
}

func vertexSource(_ locations: [Int], _ run: Int) -> String {
  var r = seed("varyings", run)
  var s = "#include <metal_stdlib>\nusing namespace metal;\nstruct V { float4 p [[position]];\n"
  for l in locations { s += " float4 v\(l) [[user(locn\(l))]];\n" }
  s += "};\nvertex V vmain(uint i [[vertex_id]]) {\n V o;\n"
  s += " float2 q = float2((i << 1) & 2, i & 2);\n o.p = float4(q * 2 - 1, 0.5, 1);\n"
  let unit = Int(ProcessInfo.processInfo.environment["UNIT_LOCATION"] ?? "")
  for l in locations {
    var v = (0..<12).map { _ in r.unit() * 2 - 1 }
    if l == unit {
      // A normal: three corners close to one unit vector, as a real triangle's.
      let n = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).squareRoot()
      let base = [v[0] / n, v[1] / n, v[2] / n]
      for corner in 0..<3 {
        for k in 0..<3 { v[corner * 4 + k] = base[k] + (r.unit() - 0.5) * 0.002 }
        v[corner * 4 + 3] = 0
      }
    }
    let c = v.map { String(format: "%.6f", $0) }
    s += " { float4 t[3] = {float4(\(c[0...3].joined(separator: ","))), "
    s += "float4(\(c[4...7].joined(separator: ","))), float4(\(c[8...11].joined(separator: ",")))};"
    s += " o.v\(l) = t[i]; }\n"
  }
  return s + " return o;\n}\n"
}

func half(_ f: Float) -> UInt32 { UInt32(Float16(f).bitPattern) }

/// BufferLightEnvData_High as the renderer fills it (formats/s2/lighting.md):
/// 128 lights in groups of 128 entries, then two projection entries each.
func lightBuffer(_ run: Int) -> [UInt32] {
  var r = seed("lights", run)
  var w = [UInt32](repeating: 0, count: 768 * 4)
  func f(_ lo: Float, _ hi: Float) -> Float { lo + r.unit() * (hi - lo) }
  for i in 0..<128 {
    let spot = r.unit() < 0.4
    for c in 0..<3 { w[i * 4 + c] = f(-1, 1).bitPattern }
    // LIGHT_REACH scales every light's radius: positions drawn from random
    // matrices lie far from the unit box the lights fill, out of their reach.
    let reach = Float(ProcessInfo.processInfo.environment["LIGHT_REACH"] ?? "") ?? 1
    let inv = f(0.3, 0.8) / reach * (spot ? -1 : 1)
    w[i * 4 + 3] = half(inv) | half(f(0.5, 3)) << 16
    let a = (i + 128) * 4
    for c in 0..<3 { w[a + c] = f(-1, 1).bitPattern }
    w[a + 3] = half(f(-0.5, 0.5)) | half(f(0.5, 4)) << 16
    let b = (i + 256) * 4
    w[b] = r.next() & 0xffffff
    w[b + 2] = half(f(0.5, 3))
    w[b + 3] = half(f(0.5, 1)) | half(f(0, 0.5)) << 16
    let c = (i + 384) * 4
    w[c] = r.next()
    w[c + 1] = r.next()
    let none = r.unit() < 0.2
    let layer: UInt32 = r.unit() < 0.2 ? 255 : r.next() & 3
    let gobo: UInt32 = r.unit() < 0.4 ? 255 : r.next() & 3
    w[c + 2] = none ? 65535 : layer | gobo << 8
    w[c + 3] = (r.next() & 0x100) | (r.unit() < 0.3 ? half(f(0.5, 2)) << 16 : 0)
    for e in 0..<2 {
      let p = (2 * i + e + 512) * 4
      for k in 0..<4 { w[p + k] = half(f(-1, 1)) | half(f(-1, 1)) << 16 }
    }
  }
  return w
}

func textureBuffer(_ slot: Slot, _ run: Int) -> MTLTexture {
  var r = seed(slot.name, run)
  var v = [Float](repeating: 0, count: 1024)
  for i in 0..<v.count { v[i] = r.unit() * 2 + 0.25 }
  let buffer = device.makeBuffer(bytes: v, length: v.count * 4, options: .storageModeShared)!
  let d = MTLTextureDescriptor.textureBufferDescriptor(
    with: .rgba32Float, width: 256, resourceOptions: .storageModeShared, usage: .shaderRead)
  return buffer.makeTexture(descriptor: d, offset: 0, bytesPerRow: 4096)!
}

/// A multisampled texture (four samples, the most this GPU takes in 32-bit
/// float; reads past them are the same for both shaders), each
/// sample filled by a draw with its own hash, as nothing else writes one.
func multisampled(_ name: String, _ run: Int) -> MTLTexture {
  let d = MTLTextureDescriptor()
  d.textureType = .type2DMultisample
  d.pixelFormat = .rgba32Float
  d.width = 64
  d.height = 64
  d.sampleCount = 4
  d.usage = [.renderTarget, .shaderRead]
  d.storageMode = .private
  let t = device.makeTexture(descriptor: d)!
  var r = seed(name, run)
  let k = (0..<4).map { _ in r.unit() * 997 + 13 }
  let src = """
  #include <metal_stdlib>
  using namespace metal;
  struct V { float4 p [[position]]; };
  vertex V v(uint i [[vertex_id]]) { V o; float2 q = float2((i << 1) & 2, i & 2); o.p = float4(q * 2 - 1, 0.5, 1); return o; }
  fragment float4 f(V i [[stage_in]], uint s [[sample_id]]) {
    float2 p = i.p.xy + float(s) * 0.37;
    return fract(sin(float4(dot(p, float2(\(k[0]), \(k[1]))), dot(p, float2(\(k[2]), 3.1)), dot(p, float2(1.7, \(k[3]))), p.x * 0.013 + p.y)) * 43758.5);
  }
  """
  let lib = library(src)
  let pd = MTLRenderPipelineDescriptor()
  pd.vertexFunction = lib.makeFunction(name: "v")
  pd.fragmentFunction = lib.makeFunction(name: "f")
  pd.colorAttachments[0].pixelFormat = .rgba32Float
  pd.rasterSampleCount = 4
  let ps = try! device.makeRenderPipelineState(descriptor: pd)
  let pass = MTLRenderPassDescriptor()
  pass.colorAttachments[0].texture = t
  pass.colorAttachments[0].loadAction = .clear
  pass.colorAttachments[0].storeAction = .store
  let cmd = queue.makeCommandBuffer()!
  let e = cmd.makeRenderCommandEncoder(descriptor: pass)!
  e.setRenderPipelineState(ps)
  e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
  e.endEncoding()
  cmd.commit()
  cmd.waitUntilCompleted()
  return t
}

func texture(_ slot: Slot, _ run: Int) -> MTLTexture {
  if slot.type.contains("texture2d_ms") { return multisampled(slot.name, run) }
  if slot.type.contains("texture_buffer") { return textureBuffer(slot, run) }
  let integer = slot.type.contains("<uint>")
  let d = MTLTextureDescriptor()
  d.pixelFormat = integer ? .rgba32Uint : .rgba32Float
  d.width = 64
  d.height = 64
  d.usage = .shaderRead
  d.storageMode = .shared
  if slot.type.contains("texture2d_array") {
    d.textureType = .type2DArray
    d.arrayLength = 4
  } else if slot.type.contains("texture3d") {
    d.textureType = .type3D
    d.depth = 17
  } else if slot.type.contains("texturecube") {
    d.textureType = .typeCube
  }
  let t = device.makeTexture(descriptor: d)!
  var r = seed(slot.name, run)
  let layers = d.textureType == .typeCube ? 6 : d.arrayLength
  let depth = d.depth
  for layer in 0..<layers {
    for z in 0..<depth {
      var px = [UInt32](repeating: 0, count: 64 * 64 * 4)
      for i in 0..<px.count { px[i] = integer ? r.next() &* 2654435761 : r.unit().bitPattern }
      // The alpha layer's tail runs only where its z is zero, which random
      // floats never are; blocks keep it zero under filtering too.
      if slot.name.contains("AlphaMeshLinearDepth") {
        for y in 0..<64 { for x in 0..<64 where (x / 8 + y / 8) % 2 == 0 { px[(y * 64 + x) * 4 + 2] = 0 } }
      }
      t.replace(region: MTLRegionMake3D(0, 0, z, 64, 64, 1), mipmapLevel: 0, slice: layer,
                withBytes: px, bytesPerRow: 64 * 16, bytesPerImage: 64 * 64 * 16)
    }
  }
  return t
}

func draw(_ src: String, _ run: Int) -> [Float] {
  let (slots, locations) = parse(src)
  let d = MTLRenderPipelineDescriptor()
  d.vertexFunction = library(vertexSource(locations, run)).makeFunction(name: "vmain")
  let lib = library(src)
  d.fragmentFunction = lib.makeFunction(name: lib.functionNames.first!)
  d.colorAttachments[0].pixelFormat = .rgba32Float
  let pipeline: MTLRenderPipelineState
  do { pipeline = try device.makeRenderPipelineState(descriptor: d) } catch { fail("\(error)") }
  let td = MTLTextureDescriptor.texture2DDescriptor(
    pixelFormat: .rgba32Float, width: size, height: size, mipmapped: false)
  td.usage = [.renderTarget]
  td.storageMode = .shared
  let target = device.makeTexture(descriptor: td)!
  let pass = MTLRenderPassDescriptor()
  pass.colorAttachments[0].texture = target
  pass.colorAttachments[0].loadAction = .clear
  pass.colorAttachments[0].storeAction = .store
  let cmd = queue.makeCommandBuffer()!
  let e = cmd.makeRenderCommandEncoder(descriptor: pass)!
  e.setRenderPipelineState(pipeline)
  let sd = MTLSamplerDescriptor()
  sd.minFilter = .linear
  sd.magFilter = .linear
  sd.sAddressMode = .repeat
  sd.tAddressMode = .repeat
  let sampler = device.makeSamplerState(descriptor: sd)!
  for s in slots {
    switch s.kind {
    case "buffer":
      var r = seed(s.type, run)
      var f = [UInt32](repeating: 0, count: 4096)
      for i in 0..<f.count { f[i] = r.unit().bitPattern }
      // INT_WORDS (the s2native2 sweep's int_words.py): integer members held
      // small, as random floats' bits send a viewport size or an index far
      // outside every texture.
      let block = s.type.replacingOccurrences(of: "constant", with: "")
        .trimmingCharacters(in: CharacterSet(charactersIn: ", "))
      for w in intWords[block] ?? [] where w < f.count { f[w] = (r.next() & 7) + 1 }
      if s.type.contains("BufferLightEnv"), !s.type.contains("Data") { for i in 96..<100 { f[i] = 0xffffffff } }
      if s.type.contains("BufferLightCin"), ProcessInfo.processInfo.environment["NO_CIN_SHADOW"] != nil {
        f[12 * 4 + 1] = 0
      }
      // RIG_DIM: the rig's lights follow ambient occlusion fully, so their sum
      // falls under one, which three random lights almost never do.
      if s.type.contains("BufferLightCin"), ProcessInfo.processInfo.environment["RIG_DIM"] != nil {
        for light in [0, 3, 6] {
          f[(light + 1) * 4 + 3] = Float(1).bitPattern
          f[(light + 2) * 4 + 3] = Float(1).bitPattern
        }
      }
      // The texel size: real, or searches run to coordinates no frame has,
      // where one rounding moves a sample.
      if s.type.contains("BufferCamera") {
        f[40] = Float(1.0 / 1280.0).bitPattern
        f[41] = Float(1.0 / 720.0).bitPattern
      }
      let lights = lightBuffer(run)
      if s.type.contains("BufferLightEnvData") { f.replaceSubrange(0..<lights.count, with: lights) }
      let b = device.makeBuffer(bytes: f, length: f.count * 4, options: .storageModeShared)!
      e.setFragmentBuffer(b, offset: 0, index: s.index)
    case "texture":
      e.setFragmentTexture(texture(s, run), index: s.index)
    default:
      e.setFragmentSamplerState(sampler, index: s.index)
    }
  }
  e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
  e.endEncoding()
  cmd.commit()
  cmd.waitUntilCompleted()
  var out = [Float](repeating: 0, count: size * size * 4)
  target.getBytes(&out, bytesPerRow: size * 16, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
  return out
}

let a = try! String(contentsOfFile: args[1], encoding: .utf8)
let b = try! String(contentsOfFile: args[2], encoding: .utf8)
var worst: Float = 0
var over = 0
var total = 0
var nan = 0
var sum: Double = 0
var at = 0
var channels = [0, 0, 0, 0]
var pair: (Float, Float) = (0, 0)
for run in 0..<runs {
  let x = draw(a, run), y = draw(b, run)
  for i in 0..<x.count {
    if x[i].isNaN != y[i].isNaN { nan += 1; continue }
    if x[i].isNaN { continue }
    // Relative above 1: random inputs reach values no frame does, where float
    // rounding alone exceeds any absolute limit.
    let d = abs(x[i] - y[i]) / max(1, abs(x[i]))
    if d > worst { worst = d; at = i; pair = (x[i], y[i]) }
    sum += Double(abs(x[i]))
    if d > 1e-4 { over += 1; channels[i % 4] += 1 }
    total += 1
  }
}
print("values \(total), mean \(sum / Double(max(total, 1))), worst \(worst), over 1e-4: \(over), NaN mismatches \(nan)")
if ProcessInfo.processInfo.environment["SHOW_WORST"] != nil {
  print("worst at pixel \(at / 4), channel \(at % 4): \(pair.0) against \(pair.1); over by channel \(channels)")
}
