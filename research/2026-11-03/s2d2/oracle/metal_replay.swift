// metal_replay.swift: runs one recorded draw or dispatch of the exe on this Mac's Metal with our
// translation, as the engine compiles it (MSL from impellerc, compiled at run time with or without
// safe math), and times it. metal_plan.py turns rdc_dump.py's dump into plan.json, every resource
// already at its Metal index; this only executes it.
//   swiftc -O metal_replay.swift -o metal_replay && ./metal_replay plan.json
// Writes each target (or written resource) to the plan's `out` paths and the GPU time per call to
// the plan's `timing` path.
import Foundation
import Metal

func fail(_ s: String) -> Never {
  FileHandle.standardError.write((s + "\n").data(using: .utf8)!)
  exit(1)
}

if CommandLine.arguments.count < 2 { fail("usage: metal_replay plan.json") }
let planPath = CommandLine.arguments[1]
let plan = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: planPath))) as! [String: Any]
guard let device = MTLCreateSystemDefaultDevice() else { fail("no Metal device") }
let queue = device.makeCommandQueue()!

func data(_ path: String) -> Data {
  guard let d = FileManager.default.contents(atPath: path) else { fail("missing \(path)") }
  return d
}

// Pixel formats: (format, bytes per pixel or per 4x4 block, block compressed).
let formats: [String: (MTLPixelFormat, Int, Bool)] = [
  "rgba8Unorm": (.rgba8Unorm, 4, false), "rgba8Unorm_srgb": (.rgba8Unorm_srgb, 4, false),
  "bgra8Unorm": (.bgra8Unorm, 4, false), "bgra8Unorm_srgb": (.bgra8Unorm_srgb, 4, false),
  "rgba16Float": (.rgba16Float, 8, false), "rgba16Unorm": (.rgba16Unorm, 8, false),
  "rgba32Float": (.rgba32Float, 16, false), "rgba32Uint": (.rgba32Uint, 16, false),
  "rgba32Sint": (.rgba32Sint, 16, false), "rg32Float": (.rg32Float, 8, false), "rg32Uint": (.rg32Uint, 8, false),
  "rg16Float": (.rg16Float, 4, false), "rg11b10Float": (.rg11b10Float, 4, false),
  "r32Float": (.r32Float, 4, false), "r32Uint": (.r32Uint, 4, false), "r32Sint": (.r32Sint, 4, false),
  "r16Float": (.r16Float, 2, false), "r16Unorm": (.r16Unorm, 2, false), "rg8Unorm": (.rg8Unorm, 2, false),
  "r8Unorm": (.r8Unorm, 1, false), "rgb10a2Unorm": (.rgb10a2Unorm, 4, false),
  "bc1_rgba": (.bc1_rgba, 8, true), "bc1_rgba_srgb": (.bc1_rgba_srgb, 8, true),
  "bc2_rgba": (.bc2_rgba, 16, true), "bc3_rgba": (.bc3_rgba, 16, true), "bc3_rgba_srgb": (.bc3_rgba_srgb, 16, true),
  "bc4_rUnorm": (.bc4_rUnorm, 8, true), "bc5_rgUnorm": (.bc5_rgUnorm, 16, true),
  "bc7_rgbaUnorm": (.bc7_rgbaUnorm, 16, true), "bc7_rgbaUnorm_srgb": (.bc7_rgbaUnorm_srgb, 16, true),
]

func fmt(_ name: String) -> (MTLPixelFormat, Int, Bool) {
  guard let f = formats[name] else { fail("format \(name)") }
  return f
}

func rowBytes(_ name: String, _ width: Int) -> (Int, Int) {
  let (_, bpp, bc) = fmt(name)
  return bc ? (max(1, (width + 3) / 4) * bpp, 4) : (width * bpp, 1)
}

let options = plan["options"] as! [String: Bool]

func library(_ path: String) -> MTLLibrary {
  let src = String(data: data(path), encoding: .utf8)!
  let o = MTLCompileOptions()
  o.languageVersion = .version2_3
  if options["invariance"] == true { o.preserveInvariance = true }
  if options["safe"] == true {
    o.mathMode = .safe
    o.mathFloatingPointFunctions = .precise
  } else {
    o.mathMode = .fast
  }
  do { return try device.makeLibrary(source: src, options: o) } catch { fail("compile \(path): \(error)") }
}

func function(_ stage: String) -> MTLFunction {
  let msl = plan["msl"] as! [String: String]
  let entry = plan["entry"] as! [String: String]
  guard let f = library(msl[stage]!).makeFunction(name: entry[stage]!) else { fail("no \(entry[stage]!)") }
  return f
}

// Resources.
struct Bound { let stage: String; let index: Int }
var buffers: [(Bound, MTLBuffer, String?)] = []
for b in plan["buffers"] as? [[String: Any]] ?? [] {
  let size = b["size"] as! Int
  let buf = device.makeBuffer(length: max(size, 16), options: .storageModeShared)!
  if let f = b["file"] as? String {
    let d = data(f)
    d.withUnsafeBytes { buf.contents().copyMemory(from: $0.baseAddress!, byteCount: min(d.count, size)) }
  }
  buffers.append((Bound(stage: b["stage"] as! String, index: b["index"] as! Int), buf, b["out"] as? String))
}

func makeTexture(_ t: [String: Any]) -> MTLTexture {
  let name = t["format"] as! String
  let (pf, bpp, _) = fmt(name)
  let type = t["type"] as! String
  if type == "buffer" {
    let d = data(t["file"] as! String)
    let buf = device.makeBuffer(length: max(d.count, 16), options: .storageModeShared)!
    d.withUnsafeBytes { buf.contents().copyMemory(from: $0.baseAddress!, byteCount: d.count) }
    let width = d.count / bpp
    let desc = MTLTextureDescriptor.textureBufferDescriptor(
      with: pf, width: width, resourceOptions: .storageModeShared,
      usage: (t["writable"] as? Bool ?? false) ? [.shaderRead, .shaderWrite] : .shaderRead)
    return buf.makeTexture(descriptor: desc, offset: 0, bytesPerRow: d.count)!
  }
  let desc = MTLTextureDescriptor()
  desc.pixelFormat = pf
  desc.width = t["width"] as! Int
  desc.height = t["height"] as! Int
  desc.depth = t["depth"] as? Int ?? 1
  desc.mipmapLevelCount = t["mips"] as? Int ?? 1
  desc.arrayLength = t["layers"] as? Int ?? 1
  desc.textureType = ["2d": .type2D, "2dArray": .type2DArray, "3d": .type3D, "cube": .typeCube,
                      "1d": .type1D][type] ?? .type2D
  desc.storageMode = .shared
  desc.usage = [.shaderRead, .shaderWrite, .renderTarget]
  if t["writable"] as? Bool ?? false { desc.usage.insert(.pixelFormatView) }
  let tex = device.makeTexture(descriptor: desc)!
  for l in t["levels"] as? [[String: Any]] ?? [] {
    let mip = l["mip"] as! Int, slice = l["slice"] as! Int
    let w = max(1, desc.width >> mip), h = max(1, desc.height >> mip), dd = max(1, desc.depth >> mip)
    let (row, block) = rowBytes(name, w)
    let rows = (h + block - 1) / block
    let d = data(l["file"] as! String)
    if d.count < row * rows * dd { fail("\(l["file"]!): \(d.count) bytes, want \(row * rows * dd)") }
    d.withUnsafeBytes {
      tex.replace(region: MTLRegionMake3D(0, 0, 0, w, h, dd), mipmapLevel: mip, slice: slice,
                  withBytes: $0.baseAddress!, bytesPerRow: row, bytesPerImage: row * rows)
    }
  }
  if let v = t["view"] as? [String: Int] {
    let vt: MTLTextureType = [0: .type2D, 1: .type2DArray, 2: .type3D, 3: .typeCube][v["type"] ?? 0] ?? .type2D
    return tex.makeTextureView(pixelFormat: pf, textureType: vt,
                               levels: v["firstMip"]!..<(v["firstMip"]! + v["numMips"]!),
                               slices: v["firstSlice"]!..<(v["firstSlice"]! + v["numSlices"]!))!
  }
  return tex
}

func readTexture(_ tex: MTLTexture, _ name: String, mip: Int, slice: Int, to path: String) {
  let w = max(1, tex.width >> mip), h = max(1, tex.height >> mip), dd = max(1, tex.depth >> mip)
  let (row, _) = rowBytes(name, w)
  var out = Data(count: row * h * dd)
  out.withUnsafeMutableBytes {
    tex.getBytes($0.baseAddress!, bytesPerRow: row, bytesPerImage: row * h,
                 from: MTLRegionMake3D(0, 0, 0, w, h, dd), mipmapLevel: mip, slice: slice)
  }
  try! out.write(to: URL(fileURLWithPath: path))
}

var textures: [(Bound, MTLTexture, [String: Any])] = []
for t in plan["textures"] as? [[String: Any]] ?? [] {
  textures.append((Bound(stage: t["stage"] as! String, index: t["index"] as! Int), makeTexture(t), t))
}

let compares: [String: MTLCompareFunction] = [
  "Never": .never, "AlwaysTrue": .always, "Less": .less, "LessEqual": .lessEqual, "Greater": .greater,
  "GreaterEqual": .greaterEqual, "Equal": .equal, "NotEqual": .notEqual,
]
var samplers: [(Bound, MTLSamplerState)] = []
for s in plan["samplers"] as? [[String: Any]] ?? [] {
  let d = MTLSamplerDescriptor()
  let f = s["filter"] as! [String]
  d.minFilter = f[0] == "Point" ? .nearest : .linear
  d.magFilter = f[1] == "Point" ? .nearest : .linear
  d.mipFilter = f[2] == "Point" ? .nearest : (f[2] == "NoFilter" ? .notMipmapped : .linear)
  if f[0] == "Anisotropic" { d.maxAnisotropy = max(1, s["maxAnisotropy"] as? Int ?? 1) }
  let modes: [String: MTLSamplerAddressMode] = [
    "Wrap": .repeat, "Mirror": .mirrorRepeat, "MirrorOnce": .mirrorClampToEdge, "ClampEdge": .clampToEdge,
    "ClampBorder": .clampToBorderColor,
  ]
  let a = s["address"] as! [String]
  d.sAddressMode = modes[a[0]] ?? .repeat
  d.tAddressMode = modes[a[1]] ?? .repeat
  d.rAddressMode = modes[a[2]] ?? .repeat
  d.borderColor = ["opaqueBlack": .opaqueBlack, "opaqueWhite": .opaqueWhite][s["border"] as? String ?? ""]
    ?? .transparentBlack
  d.lodMinClamp = Float(s["minLOD"] as? Double ?? 0)
  d.lodMaxClamp = Float(s["maxLOD"] as? Double ?? 1000)
  if let c = s["compare"] as? String, f[3] == "Comparison" { d.compareFunction = compares[c] ?? .never }
  samplers.append((Bound(stage: s["stage"] as! String, index: s["index"] as! Int), device.makeSamplerState(descriptor: d)!))
}

let reps = plan["reps"] as? Int ?? 50
var times: [Double] = []

if plan["kind"] as! String == "dispatch" {
  let pso = try! device.makeComputePipelineState(function: function("compute"))
  let dsp = plan["dispatch"] as! [String: [Int]]
  func encode(_ cb: MTLCommandBuffer, _ n: Int) {
    let e = cb.makeComputeCommandEncoder()!
    e.setComputePipelineState(pso)
    for (b, buf, _) in buffers { e.setBuffer(buf, offset: 0, index: b.index) }
    for (b, tex, _) in textures { e.setTexture(tex, index: b.index) }
    for (b, s) in samplers { e.setSamplerState(s, index: b.index) }
    for _ in 0..<n {
      e.dispatchThreadgroups(MTLSizeMake(dsp["groups"]![0], dsp["groups"]![1], dsp["groups"]![2]),
                             threadsPerThreadgroup: MTLSizeMake(dsp["threads"]![0], dsp["threads"]![1], dsp["threads"]![2]))
    }
    e.endEncoding()
  }
  let first = queue.makeCommandBuffer()!
  encode(first, 1)
  first.commit()
  first.waitUntilCompleted()
  for (b, tex, t) in textures where t["out"] != nil {
    _ = b
    readTexture(tex, t["format"] as! String, mip: 0, slice: 0, to: t["out"] as! String)
  }
  for (_, buf, out) in buffers {
    if let out = out { try! Data(bytes: buf.contents(), count: buf.length).write(to: URL(fileURLWithPath: out)) }
  }
  for _ in 0..<7 {
    let cb = queue.makeCommandBuffer()!
    encode(cb, reps)
    cb.commit()
    cb.waitUntilCompleted()
    times.append((cb.gpuEndTime - cb.gpuStartTime) / Double(reps) * 1000)
  }
} else {
  let pd = MTLRenderPipelineDescriptor()
  pd.vertexFunction = function("vertex")
  pd.fragmentFunction = (plan["msl"] as! [String: String])["fragment"] != nil ? function("fragment") : nil
  let vd = MTLVertexDescriptor()
  let vfmts: [String: MTLVertexFormat] = [
    "float": .float, "float2": .float2, "float3": .float3, "float4": .float4, "half2": .half2, "half4": .half4,
    "uchar4": .uchar4, "uchar4Normalized": .uchar4Normalized, "char4Normalized": .char4Normalized,
    "ushort2": .ushort2, "ushort4": .ushort4, "ushort2Normalized": .ushort2Normalized,
    "ushort4Normalized": .ushort4Normalized, "short2Normalized": .short2Normalized,
    "short4Normalized": .short4Normalized, "short2": .short2, "short4": .short4, "uint": .uint, "uint2": .uint2,
    "uint3": .uint3, "uint4": .uint4, "int": .int, "int2": .int2, "int4": .int4,
    "uint1010102Normalized": .uint1010102Normalized, "uchar4Normalized_bgra": .uchar4Normalized_bgra,
  ]
  let vx = plan["vertex"] as! [String: Any]
  for a in vx["attributes"] as! [[String: Any]] {
    let k = a["index"] as! Int
    guard let f = vfmts[a["format"] as! String] else { fail("vertex format \(a["format"]!)") }
    vd.attributes[k].format = f
    vd.attributes[k].offset = a["offset"] as! Int
    vd.attributes[k].bufferIndex = a["buffer"] as! Int
  }
  var vbufs: [(Int, MTLBuffer)] = []
  for l in vx["layouts"] as! [[String: Any]] {
    let i = l["buffer"] as! Int
    vd.layouts[i].stride = max(4, l["stride"] as! Int)
    vd.layouts[i].stepFunction = (l["perInstance"] as! Bool) ? .perInstance : .perVertex
    if l["perInstance"] as! Bool { vd.layouts[i].stepRate = max(1, l["divisor"] as? Int ?? 1) }
    let d = data(l["file"] as! String)
    let buf = device.makeBuffer(length: max(d.count, 16), options: .storageModeShared)!
    d.withUnsafeBytes { buf.contents().copyMemory(from: $0.baseAddress!, byteCount: d.count) }
    vbufs.append((i, buf))
  }
  pd.vertexDescriptor = vd
  let blendFactors: [String: MTLBlendFactor] = [
    "Zero": .zero, "One": .one, "SrcCol": .sourceColor, "InvSrcCol": .oneMinusSourceColor,
    "DstCol": .destinationColor, "InvDstCol": .oneMinusDestinationColor, "SrcAlpha": .sourceAlpha,
    "InvSrcAlpha": .oneMinusSourceAlpha, "DstAlpha": .destinationAlpha, "InvDstAlpha": .oneMinusDestinationAlpha,
    "FactorRGB": .blendColor, "InvFactorRGB": .oneMinusBlendColor, "FactorAlpha": .blendAlpha,
    "InvFactorAlpha": .oneMinusBlendAlpha, "SrcAlphaSat": .sourceAlphaSaturated, "Src1Col": .source1Color,
    "InvSrc1Col": .oneMinusSource1Color, "Src1Alpha": .source1Alpha, "InvSrc1Alpha": .oneMinusSource1Alpha,
  ]
  let blendOps: [String: MTLBlendOperation] = [
    "Add": .add, "Subtract": .subtract, "ReversedSubtract": .reverseSubtract, "Minimum": .min, "Maximum": .max,
  ]
  var targets: [(Int, MTLTexture, [String: Any])] = []
  for t in plan["targets"] as! [[String: Any]] {
    let k = t["slot"] as! Int
    let tex = makeTexture(t)
    targets.append((k, tex, t))
    let c = pd.colorAttachments[k]!
    c.pixelFormat = tex.pixelFormat
    c.writeMask = MTLColorWriteMask(rawValue: UInt(t["writeMask"] as! Int))
    if let b = t["blend"] as? [String: [String]] {
      c.isBlendingEnabled = true
      c.sourceRGBBlendFactor = blendFactors[b["color"]![0]]!
      c.destinationRGBBlendFactor = blendFactors[b["color"]![1]]!
      c.rgbBlendOperation = blendOps[b["color"]![2]]!
      c.sourceAlphaBlendFactor = blendFactors[b["alpha"]![0]]!
      c.destinationAlphaBlendFactor = blendFactors[b["alpha"]![1]]!
      c.alphaBlendOperation = blendOps[b["alpha"]![2]]!
    }
  }
  let dp = plan["depth"] as? [String: Any]
  var depthTex: MTLTexture? = nil
  var depthState: MTLDepthStencilState? = nil
  if let dp = dp {
    pd.depthAttachmentPixelFormat = .depth32Float
    let w = dp["width"] as! Int, h = dp["height"] as! Int
    let ddesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
    ddesc.storageMode = .private
    ddesc.usage = [.renderTarget]
    depthTex = device.makeTexture(descriptor: ddesc)!
    // The depth before the draw, written by a full-screen pass from an r32Float copy (depth
    // textures take no CPU uploads); `nudge` adds ulps for a relaxed equal test.
    let src = """
    #include <metal_stdlib>
    using namespace metal;
    struct V { float4 p [[position]]; };
    vertex V fv(uint i [[vertex_id]]) { V v; float2 u = float2((i << 1) & 2, i & 2); v.p = float4(u * 2 - 1, 0, 1); return v; }
    struct F { float d [[depth(any)]]; };
    fragment F ff(V v [[stage_in]], texture2d<float> t [[texture(0)]], constant uint& n [[buffer(0)]]) {
      F f; f.d = as_type<float>(as_type<uint>(t.read(uint2(v.p.xy)).r) + n); return f; }
    """
    let lib = try! device.makeLibrary(source: src, options: nil)
    let fp = MTLRenderPipelineDescriptor()
    fp.vertexFunction = lib.makeFunction(name: "fv")
    fp.fragmentFunction = lib.makeFunction(name: "ff")
    fp.depthAttachmentPixelFormat = .depth32Float
    let fill = try! device.makeRenderPipelineState(descriptor: fp)
    let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: w, height: h, mipmapped: false)
    let ref = device.makeTexture(descriptor: td)!
    let d = data(dp["before"] as! String)
    d.withUnsafeBytes { ref.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 4) }
    let rp = MTLRenderPassDescriptor()
    rp.depthAttachment.texture = depthTex
    rp.depthAttachment.loadAction = .clear
    rp.depthAttachment.storeAction = .store
    let always = MTLDepthStencilDescriptor()
    always.depthCompareFunction = .always
    always.isDepthWriteEnabled = true
    let cb = queue.makeCommandBuffer()!
    let e = cb.makeRenderCommandEncoder(descriptor: rp)!
    e.setRenderPipelineState(fill)
    e.setDepthStencilState(device.makeDepthStencilState(descriptor: always))
    e.setFragmentTexture(ref, index: 0)
    var n = UInt32(dp["nudge"] as? Int ?? 0)
    e.setFragmentBytes(&n, length: 4, index: 0)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    e.endEncoding()
    cb.commit()
    cb.waitUntilCompleted()
    let dd = MTLDepthStencilDescriptor()
    dd.depthCompareFunction = compares[dp["compare"] as! String]!
    dd.isDepthWriteEnabled = dp["write"] as! Bool
    depthState = device.makeDepthStencilState(descriptor: dd)
  }
  let pso: MTLRenderPipelineState
  do { pso = try device.makeRenderPipelineState(descriptor: pd) } catch { fail("pipeline: \(error)") }
  let draw = plan["draw"] as! [String: Any]
  let raster = plan["raster"] as! [String: Any]
  let vp = plan["viewport"] as! [Double]
  let sc = plan["scissor"] as! [Int]
  let prim: MTLPrimitiveType = ["TriangleList": .triangle, "TriangleStrip": .triangleStrip, "LineList": .line,
                                "PointList": .point, "LineStrip": .lineStrip][draw["primitive"] as! String] ?? .triangle
  var ibuf: MTLBuffer? = nil
  if let f = draw["indexFile"] as? String {
    let d = data(f)
    ibuf = device.makeBuffer(length: max(d.count, 16), options: .storageModeShared)!
    d.withUnsafeBytes { ibuf!.contents().copyMemory(from: $0.baseAddress!, byteCount: d.count) }
  }
  func encode(_ cb: MTLCommandBuffer, _ n: Int, load: Bool) {
    let rp = MTLRenderPassDescriptor()
    for (k, tex, _) in targets {
      rp.colorAttachments[k].texture = tex
      rp.colorAttachments[k].loadAction = .load
      rp.colorAttachments[k].storeAction = .store
    }
    if let d = depthTex {
      rp.depthAttachment.texture = d
      rp.depthAttachment.loadAction = .load
      rp.depthAttachment.storeAction = .store
    }
    let e = cb.makeRenderCommandEncoder(descriptor: rp)!
    e.setRenderPipelineState(pso)
    if let s = depthState { e.setDepthStencilState(s) }
    e.setDepthClipMode((raster["depthClamp"] as? Bool ?? false) ? .clamp : .clip)
    e.setCullMode(["Back": .back, "Front": .front][raster["cull"] as! String] ?? .none)
    e.setFrontFacing((raster["winding"] as! String) == "clockwise" ? .clockwise : .counterClockwise)
    e.setViewport(MTLViewport(originX: vp[0], originY: vp[1], width: vp[2], height: vp[3], znear: vp[4], zfar: vp[5]))
    e.setScissorRect(MTLScissorRect(x: sc[0], y: sc[1], width: sc[2], height: sc[3]))
    if let bf = plan["blendFactor"] as? [Double] {
      e.setBlendColor(red: Float(bf[0]), green: Float(bf[1]), blue: Float(bf[2]), alpha: Float(bf[3]))
    }
    for (i, b) in vbufs { e.setVertexBuffer(b, offset: 0, index: i) }
    for (b, buf, _) in buffers {
      if b.stage == "vertex" { e.setVertexBuffer(buf, offset: 0, index: b.index) } else { e.setFragmentBuffer(buf, offset: 0, index: b.index) }
    }
    for (b, tex, _) in textures {
      if b.stage == "vertex" { e.setVertexTexture(tex, index: b.index) } else { e.setFragmentTexture(tex, index: b.index) }
    }
    for (b, s) in samplers {
      if b.stage == "vertex" { e.setVertexSamplerState(s, index: b.index) } else { e.setFragmentSamplerState(s, index: b.index) }
    }
    for _ in 0..<n {
      let count = draw["count"] as! Int, inst = draw["instances"] as! Int
      if let ib = ibuf {
        e.drawIndexedPrimitives(type: prim, indexCount: count,
                                indexType: (draw["indexType"] as! Int) == 16 ? .uint16 : .uint32,
                                indexBuffer: ib, indexBufferOffset: 0, instanceCount: inst,
                                baseVertex: draw["baseVertex"] as! Int, baseInstance: draw["baseInstance"] as! Int)
      } else {
        e.drawPrimitives(type: prim, vertexStart: draw["vertexStart"] as! Int, vertexCount: count,
                         instanceCount: inst, baseInstance: draw["baseInstance"] as! Int)
      }
    }
    e.endEncoding()
  }
  let first = queue.makeCommandBuffer()!
  encode(first, 1, load: true)
  first.commit()
  first.waitUntilCompleted()
  if let err = first.error { fail("draw: \(err)") }
  for (_, tex, t) in targets {
    readTexture(tex, t["format"] as! String, mip: 0, slice: 0, to: t["out"] as! String)
  }
  for _ in 0..<7 {
    let cb = queue.makeCommandBuffer()!
    encode(cb, reps, load: true)
    cb.commit()
    cb.waitUntilCompleted()
    times.append((cb.gpuEndTime - cb.gpuStartTime) / Double(reps) * 1000)
  }
}
let timing: [String: Any] = ["msPerCall": times.min() ?? 0, "all": times, "reps": reps]
try! JSONSerialization.data(withJSONObject: timing).write(to: URL(fileURLWithPath: plan["timing"] as! String))
print("ms per call \(times.min() ?? 0)")
