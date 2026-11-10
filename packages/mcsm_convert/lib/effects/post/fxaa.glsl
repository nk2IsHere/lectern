// FXAA 3.11's quality path on luma in alpha, as the shipped shader runs it:
// edge threshold 0.166 (at least 0.0312), sub-pixel 0.75, and the end-of-edge
// search stepping 1, 1.5, 2, 2, 2, 2, 4 and 12 pixels.
const float SEARCH[7] = float[7](1.5, 2.0, 2.0, 2.0, 2.0, 4.0, 12.0);

float luma(vec2 at) { return SAMPLE_LOD(Sampler_sPostInput0, at).w; }

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec2 rcp = Camera.sBackbufferParams.xy;
  vec4 m = SAMPLE_LOD(Sampler_sPostInput0, uv);
  float s = luma(uv + vec2(0.0, rcp.y)), e = luma(uv + vec2(rcp.x, 0.0));
  float n = luma(uv + vec2(0.0, -rcp.y)), w = luma(uv + vec2(-rcp.x, 0.0));
  float rangeMax = max(max(e, max(m.w, s)), max(w, n));
  float rangeMin = min(min(e, min(m.w, s)), min(w, n));
  float range = rangeMax - rangeMin;
  if (!(range >= max(rangeMax * 0.166, 0.0312))) {
    OUT(o0, m);
    return;
  }
  float nw = luma(uv - rcp), se = luma(uv + rcp);
  float ne = luma(fma(rcp, vec2(1.0, -1.0), uv)), sw = luma(fma(rcp, vec2(-1.0, 1.0), uv));
  float ns = s + n, we = e + w;
  float subpixRcpRange = 1.0 / range;
  float subpixNSWE = we + ns;
  float nese = se + ne, nwne = ne + nw;
  float nwsw = nw + sw, swse = se + sw;
  float edgeHorz = fma(abs(fma(m.w, -2.0, ns)), 2.0, abs(fma(e, -2.0, nese))) + abs(fma(w, -2.0, nwsw));
  float edgeVert = fma(abs(fma(m.w, -2.0, we)), 2.0, abs(fma(n, -2.0, nwne))) + abs(fma(s, -2.0, swse));
  bool horzSpan = edgeHorz >= edgeVert;
  float subpixA = fma(subpixNSWE, 2.0, nese + nwsw);
  float lumaN = horzSpan ? n : w, lumaS = horzSpan ? s : e;
  float lengthSign = horzSpan ? rcp.y : rcp.x;
  float subpixB = fma(subpixA, 0.083333336, -m.w);
  float gradientN = lumaN - m.w, gradientS = lumaS - m.w;
  bool pairN = abs(gradientN) >= abs(gradientS);
  float gradient = max(abs(gradientS), abs(gradientN));
  if (pairN) lengthSign = -lengthSign;
  float subpixC = clamp(abs(subpixB) * subpixRcpRange, 0.0, 1.0);
  vec2 offNP = horzSpan ? vec2(rcp.x, 0.0) : vec2(0.0, rcp.y);
  vec2 posB = fma(vec2(lengthSign), vec2(0.5), uv);
  posB = horzSpan ? vec2(uv.x, posB.y) : vec2(posB.x, uv.y);
  vec2 posN = posB - offNP, posP = posB + offNP;
  float subpixD = fma(subpixC, -2.0, 3.0);
  float subpixE = subpixC * subpixC;
  float lumaNN = pairN ? lumaN + m.w : lumaS + m.w;
  float gradientScaled = gradient * 0.25;
  bool lumaMLTZero = fma(-lumaNN, 0.5, m.w) < 0.0;
  float subpixF = subpixD * subpixE;
  float endN = fma(-lumaNN, 0.5, luma(posN)), endP = fma(-lumaNN, 0.5, luma(posP));
  bool doneN = abs(endN) >= gradientScaled, doneP = abs(endP) >= gradientScaled;
  if (!doneN) posN = fma(-offNP, vec2(SEARCH[0]), posN);
  if (!doneP) posP = fma(offNP, vec2(SEARCH[0]), posP);
  for (int i = 1; i < 7 && !(doneN && doneP); i++) {
    if (!doneN) endN = fma(-lumaNN, 0.5, luma(posN));
    if (!doneP) endP = fma(-lumaNN, 0.5, luma(posP));
    doneN = abs(endN) >= gradientScaled;
    doneP = abs(endP) >= gradientScaled;
    if (!doneN) posN = fma(-offNP, vec2(SEARCH[i]), posN);
    if (!doneP) posP = fma(offNP, vec2(SEARCH[i]), posP);
  }
  float dstN = horzSpan ? uv.x - posN.x : uv.y - posN.y;
  float dstP = horzSpan ? posP.x - uv.x : posP.y - uv.y;
  bool goodSpanN = (endN < 0.0) != lumaMLTZero, goodSpanP = (endP < 0.0) != lumaMLTZero;
  float spanLengthRcp = 1.0 / (dstN + dstP);
  bool directionN = dstN < dstP;
  float dst = min(dstP, dstN);
  bool goodSpan = directionN ? goodSpanN : goodSpanP;
  float pixelOffset = fma(dst, -spanLengthRcp, 0.5);
  float subpixH = subpixF * subpixF * 0.75;
  float offset = max(subpixH, goodSpan ? pixelOffset : 0.0);
  vec2 at = fma(vec2(offset), vec2(lengthSign), uv);
  at = horzSpan ? vec2(uv.x, at.y) : vec2(at.x, uv.y);
  OUT(o0, vec4(SAMPLE_LOD(Sampler_sPostInput0, at).rgb, m.w));
}
