// The occlusion buffer's packed linear depth from its two stored bytes
// (shadow/occlusion_filter.frag): x + y/255.

// A value's UNORM8 byte (0..255), as D3D9 stores it.
float K8(float x) { return floor(clamp(x, 0.0, 1.0) * 255.0 + 0.5); }

float TtPackDepth(float kx, float ky) { return kx / 255.0 + ky / 65025.0; }
