// The side of a deinterleaved cell in pixels by DEINTERLEAVE, the
// specialized feature of the HBAO effects that split and join the layers.
// 0 is one pixel (HBAO_DEINTERLEAVED off), 1 two and 2 four.
float cellSide() {
  return DEINTERLEAVE == 2.0 ? 4.0 : DEINTERLEAVE == 1.0 ? 2.0 : 1.0;
}
