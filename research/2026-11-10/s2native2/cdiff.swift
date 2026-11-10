// cdiff.swift: dispatches two compute kernels with the same interface on
// identical random inputs and compares everything they write. Buffers are
// filled by type and textures by name (diff.swift's rules); written textures
// and device buffers start equal and are compared after.
//   swiftc -O cdiff.swift -o cdiff && ./cdiff a.metal b.metal [seeds]
import Foundation
import Metal

func fail(_ s: String) -> Never {
  FileHandle.standardError.write((s + "\n").data(using: .utf8)!)
  exit(1)
}

struct Slot { let type: String; let name: String; let kind: String; let index: Int }

func parse(_ src: String) -> (slots: [Slot], group: [Int]) {
  guard let k = src.range(of: "\nkernel void ") else { fail("no kernel") }
  let tail = src[src.range(of: "(", range: k.upperBound..<src.endIndex)!.upperBound...]
  let args = String(tail[..<tail.range(of: ")\n{")!.lowerBound])
  let sig = try! NSRegularExpression(
    pattern: #"((?:constant|device)?\s*[\w:<>, ]+?)[&*\s]+(\w+)\s*\[\[(buffer|texture|sampler)\((\d+)\)\]\]"#)
  let a = args as NSString
  var slots: [Slot] = []
  for m in sig.matches(in: args, range: NSRange(location: 0, length: a.length)) {
    slots.append(Slot(type: a.substring(with: m.range(at: 1)).trimmingCharacters(in: CharacterSet(charactersIn: ", ")),
                      name: a.substring(with: m.range(at: 2)), kind: a.substring(with: m.range(at: 3)),
                      index: Int(a.substring(with: m.range(at: 4)))!))
  }
  var group = [1, 1, 1]
  let g = try! NSRegularExpression(pattern: #"gl_WorkGroupSize \[\[maybe_unused\]\] = uint3\((\d+)u, (\d+)u, (\d+)u\)"#)
  let ns = src as NSString
  if let m = g.firstMatch(in: src, range: NSRange(location: 0, length: ns.length)) {
    group = (1...3).map { Int(ns.substring(with: m.range(at: $0)))! }
  }
  return (slots, group)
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
if args.count < 3 { fail("usage: cdiff a.metal b.metal [seeds]") }
let runs = args.count > 3 ? Int(args[3])! : 2
guard let device = MTLCreateSystemDefaultDevice() else { fail("no Metal") }
let queue = device.makeCommandQueue()!
let size = 1024

/// Integer words by block (int_words.py, in INT_WORDS), filled small (1 to 8: a zero viewport reads outside every texture).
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

func writes(_ s: Slot) -> Bool {
  s.type.contains("access::write") || s.type.contains("access::read_write") || s.type.hasPrefix("device")
}

/// A multisampled texture filled per sample by a draw, as compute can't write one.
func multisampled(_ name: String, _ run: Int) -> MTLTexture {
  let d = MTLTextureDescriptor()
  d.textureType = .type2DMultisample
  d.pixelFormat = .rgba32Float
  d.width = size; d.height = size; d.sampleCount = 4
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

func texture(_ s: Slot, _ run: Int) -> MTLTexture {
  if s.type.contains("texture2d_ms") { return multisampled(s.name, run) }
  let integer = s.type.contains("<uint") || s.type.contains("<int")
  var r = seed(s.name, run)
  if s.type.contains("texture_buffer") {
    let n = 65536
    var v = [UInt32](repeating: 0, count: n * 4)
    if !writes(s) { for i in 0..<v.count { v[i] = integer ? r.next() & 1023 : (r.unit() * 2 + 0.25).bitPattern } }
    let b = device.makeBuffer(bytes: v, length: v.count * 4, options: .storageModeShared)!
    let d = MTLTextureDescriptor.textureBufferDescriptor(
      with: s.type.contains("<uint") ? .r32Uint : (integer ? .rgba32Uint : .rgba32Float),
      width: s.type.contains("<uint") ? n * 4 : n, resourceOptions: .storageModeShared,
      usage: [.shaderRead, .shaderWrite])
    return b.makeTexture(descriptor: d, offset: 0, bytesPerRow: n * 16)!
  }
  let d = MTLTextureDescriptor()
  d.pixelFormat = integer ? .rgba32Uint : .rgba32Float
  d.width = size; d.height = size
  d.usage = [.shaderRead, .shaderWrite]
  d.storageMode = .shared
  if s.type.contains("texture2d_array") { d.textureType = .type2DArray; d.arrayLength = 4 }
  let t = device.makeTexture(descriptor: d)!
  var px = [UInt32](repeating: 0, count: size * size * 4)
  for layer in 0..<d.arrayLength {
    if !writes(s) { for i in 0..<px.count { px[i] = integer ? r.next() &* 2654435761 : r.unit().bitPattern } }
    t.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, slice: layer,
              withBytes: px, bytesPerRow: size * 16, bytesPerImage: size * size * 16)
  }
  return t
}

func dispatch(_ src: String, _ run: Int) -> [String: [Float]] {
  let (slots, group) = parse(src)
  if ProcessInfo.processInfo.environment["SHOW"] != nil { print(slots, group) }
  let lib = library(src)
  let f = lib.makeFunction(name: lib.functionNames.first!)!
  let pipeline = try! device.makeComputePipelineState(function: f)
  if pipeline.maxTotalThreadsPerThreadgroup < group[0] * group[1] * group[2] {
    fail("a group of \(group) exceeds the pipeline's \(pipeline.maxTotalThreadsPerThreadgroup) threads")
  }
  let cmd = queue.makeCommandBuffer()!
  let e = cmd.makeComputeCommandEncoder()!
  e.setComputePipelineState(pipeline)
  let sd = MTLSamplerDescriptor()
  sd.minFilter = .linear; sd.magFilter = .linear
  let sampler = device.makeSamplerState(descriptor: sd)!
  var out: [(String, AnyObject)] = []
  for s in slots {
    switch s.kind {
    case "buffer":
      let type = s.type.replacingOccurrences(of: "constant ", with: "")
      var r = seed(type, run)
      var v = [UInt32](repeating: 0, count: 65536)
      if !writes(s) {
        for i in 0..<v.count { v[i] = r.unit().bitPattern }
        for w in intWords[type] ?? [] { v[w] = (r.next() & 7) + 1 }
      }
      let b = device.makeBuffer(bytes: v, length: v.count * 4, options: .storageModeShared)!
      e.setBuffer(b, offset: 0, index: s.index)
      if writes(s) { out.append((s.name, b)) }
    case "texture":
      let t = texture(s, run)
      e.setTexture(t, index: s.index)
      if writes(s) { out.append((s.name, t)) }
    default:
      e.setSamplerState(sampler, index: s.index)
    }
  }
  // A few groups along each axis a group is small in; one along a row or
  // column a group spans, as the shadow blurs dispatch.
  let groups = MTLSize(width: group[0] >= 128 ? 1 : 4, height: group[1] >= 128 ? 1 : 4, depth: 1)
  e.dispatchThreadgroups(groups, threadsPerThreadgroup: MTLSize(width: group[0], height: group[1], depth: group[2]))
  e.endEncoding()
  cmd.commit()
  cmd.waitUntilCompleted()
  if let error = cmd.error { fail("\(error)") }
  var result: [String: [Float]] = [:]
  for (name, o) in out {
    if let b = o as? MTLBuffer {
      let p = b.contents().bindMemory(to: Float.self, capacity: 65536)
      result[name] = Array(UnsafeBufferPointer(start: p, count: 65536))
    } else if let t = o as? MTLTexture {
      if let b = t.buffer {
        let p = b.contents().bindMemory(to: Float.self, capacity: b.length / 4)
        result[name] = Array(UnsafeBufferPointer(start: p, count: b.length / 4))
      } else {
        var px = [Float](repeating: 0, count: size * size * 4 * t.arrayLength)
        for l in 0..<t.arrayLength {
          px.withUnsafeMutableBytes { raw in
            t.getBytes(raw.baseAddress! + l * size * size * 16, bytesPerRow: size * 16, bytesPerImage: size * size * 16,
                       from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, slice: l)
          }
        }
        result[name] = px
      }
    }
  }
  return result
}

let a = try! String(contentsOfFile: args[1], encoding: .utf8)
let b = try! String(contentsOfFile: args[2], encoding: .utf8)
var worst: Float = 0, over = 0, total = 0, nan = 0, sum: Double = 0
for run in 0..<runs {
  let x = dispatch(a, run), y = dispatch(b, run)
  for (name, xs) in x {
    if ProcessInfo.processInfo.environment["SHOW"] != nil {
      let nans = xs.filter { $0.isNaN }.count, nonzero = xs.filter { $0 != 0 && !$0.isNaN }.count
      print("\(name): \(xs.count) values, \(nans) NaN, \(nonzero) non-zero")
    }
    guard let ys = y[name], ys.count == xs.count else { fail("output \(name) missing or resized") }
    for i in 0..<xs.count {
      // Compared as raw bits first: integer outputs equal by bits are equal.
      if xs[i].bitPattern == ys[i].bitPattern { total += 1; sum += xs[i].isNaN ? 0 : Double(abs(xs[i])); continue }
      if xs[i].isNaN != ys[i].isNaN { nan += 1; continue }
      let d = abs(xs[i] - ys[i]) / max(1, abs(xs[i]))
      if d > worst || d.isNaN { worst = d.isNaN ? 1 : d }
      sum += Double(abs(xs[i]))
      if d > 1e-4 {
        over += 1
        if ProcessInfo.processInfo.environment["SHOW_WORST"] != nil, over <= 12 {
          print("\(name)[\(i)]: \(xs[i]) against \(ys[i])")
        }
      }
      total += 1
    }
  }
}
print("values \(total), mean \(sum / Double(max(total, 1))), worst \(worst), over 1e-4: \(over), NaN mismatches \(nan)")
